[CmdletBinding()]
param([switch] $Mtp, [switch] $SkipModel, [string] $RuntimeWheel)

$ErrorActionPreference = 'Stop'
$models = Join-Path $PSScriptRoot 'models'
$bin = Join-Path $PSScriptRoot 'bin'
New-Item -ItemType Directory -Force -Path $models, $bin | Out-Null

function Get-VerifiedFile($Url, $Path, $Hash) {
    if (Test-Path -LiteralPath $Path) {
        if ((Get-FileHash -LiteralPath $Path).Hash -ne $Hash) { throw "Wrong SHA-256: $Path" }
        return
    }
    $partial = "$Path.partial"
    & curl.exe --fail --location --retry 2 --continue-at - --output $partial $Url
    if ($LASTEXITCODE -ne 0) { throw "Download failed: $Url" }
    if ((Get-FileHash -LiteralPath $partial).Hash -ne $Hash) { throw "Wrong SHA-256: $partial" }
    Move-Item -LiteralPath $partial -Destination $Path
}

$runtimeFiles = [ordered]@{
    'amdhip64_7.dll' = '344386DD39B2BBA7060D62720054B9375401F23F2BCD29D730DD8D43019683CD'
    'amd_comgr.dll'  = '0DD4E51FF6C32354B859CE8D91BD056EEB6CF4B42BC42FA6E7728AB5637CC954'
    'rocm_kpack.dll' = '2E9734FFE6F6EEFE1FF660A55DC85FFFBCD2D66F794FCE4878C6D95A55787B48'
}
$wheelHash = '409c53559d34d217407b80c3982391aa2497be9d3c20d2881176179f57f836fa'
if ($runtimeFiles.Keys | Where-Object { !(Test-Path -LiteralPath (Join-Path $bin $_)) }) {
    if (!$RuntimeWheel) {
        $wheelName = 'rocm_sdk_core-10.2.0a20260930-py3-none-win_amd64.whl'
        $RuntimeWheel = Join-Path $bin $wheelName
        Get-VerifiedFile "https://nightly.repo.amd.com/rocm/core/whl-next/rocm-sdk-core/$wheelName" $RuntimeWheel $wheelHash
    }
    if ((Get-FileHash -LiteralPath $RuntimeWheel).Hash -ne $wheelHash) { throw 'Wrong ROCm wheel SHA-256.' }
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $zip = [IO.Compression.ZipFile]::OpenRead((Resolve-Path -LiteralPath $RuntimeWheel).Path)
    try {
        foreach ($dll in $runtimeFiles.Keys) {
            $dst = Join-Path $bin $dll
            if (Test-Path -LiteralPath $dst) { continue }
            $entry = $zip.GetEntry("_rocm_sdk_core/bin/$dll")
            if (!$entry) { throw "Missing ROCm wheel entry: $dll" }
            [IO.Compression.ZipFileExtensions]::ExtractToFile($entry, $dst)
        }
    } finally { $zip.Dispose() }
}
foreach ($dll in $runtimeFiles.Keys) {
    if ((Get-FileHash -LiteralPath (Join-Path $bin $dll)).Hash -ne $runtimeFiles[$dll]) { throw "Wrong ROCm DLL SHA-256: $dll" }
}

if (!$SkipModel) {
    New-Item -ItemType Directory -Force -Path (Join-Path $models 'tokenizer') | Out-Null
    $files = [ordered]@{
        'Qwen4-35B-A3B-Compact.strata' = '57bd0ebba1813cbbc0677803fe63ea35a09bb6131273da765a8a2dde979a4829'
        'Qwen4-35B-A3B-PLE-Q4.gguf' = '2d98fe1c307fa80497dfc5e10ac47afddee0154a210f420431fe51831cda2c60'
        'tokenizer/tokenizer.json' = 'acfb8b5f1aefe5b6705cb33f4bd82e0525efcd6c26658f26a15397696983262e'
        'tokenizer/chat_template.jinja' = '33d8fe1cbc49b3320af4afe54b00b9cb14dbf26745e2284fa601bbf46eb958e0'
    }
    if ($Mtp) {
        $files['Qwen4-35B-A3B-MTP.strata'] = 'a88c15d27b271bb379ff03755c49bea761d5c17ec55ddb0b3ef36e1a3eebcbc2'
    }
    foreach ($file in $files.Keys) {
        Get-VerifiedFile "https://huggingface.co/strata-engine/Qwen4-35B-A3B-Strata/resolve/main/${file}?download=true" (Join-Path $models $file) $files[$file]
    }
}
