[CmdletBinding()]
param(
    [Parameter(Mandatory)] [string] $RocmRoot,
    [Parameter(Mandatory)] [string] $VcVars64,
    [string] $Source = (Join-Path $PSScriptRoot 'upstream'),
    [string] $Cmake = 'cmake.exe',
    [string] $Ninja = 'ninja.exe'
)

$ErrorActionPreference = 'Stop'
$RocmRoot = (Resolve-Path -LiteralPath $RocmRoot).Path.Replace('\', '/')
$Source = (Resolve-Path -LiteralPath $Source).Path
$VcVars64 = (Resolve-Path -LiteralPath $VcVars64).Path
$devEnv = cmd.exe /d /c ('call "' + $VcVars64 + '" >nul && set')
if ($LASTEXITCODE -ne 0) { throw 'Visual C++ environment initialization failed.' }
foreach ($line in $devEnv) {
    if ($line -match '^(Path|INCLUDE|LIB|LIBPATH|VCToolsInstallDir|WindowsSdkDir|WindowsSDKVersion|UniversalCRTSdkDir|UCRTVersion)=(.*)$') {
        [Environment]::SetEnvironmentVariable($Matches[1], $Matches[2], 'Process')
    }
}
$env:Path = "$RocmRoot/bin;$RocmRoot/lib/llvm/bin;$env:Path"
$build = Join-Path $PSScriptRoot 'build'
$bin = Join-Path $PSScriptRoot 'bin'
$ninjaPath = (Get-Command $Ninja -CommandType Application -ErrorAction Stop).Source
& $Cmake -S "$Source/engine/src/q4lite" -B $build -G Ninja -DCMAKE_BUILD_TYPE=Release `
    -DQ4LITE_HIP=ON -DQ4LITE_HIP_ARCH=gfx1011 -DQ4LITE_VENDORED_ZSTD=ON `
    "-DCMAKE_MAKE_PROGRAM=$ninjaPath" "-DCMAKE_C_COMPILER=$RocmRoot/lib/llvm/bin/clang.exe" `
    "-DCMAKE_CXX_COMPILER=$RocmRoot/lib/llvm/bin/clang++.exe" "-DCMAKE_HIP_COMPILER=$RocmRoot/lib/llvm/bin/clang++.exe" `
    "-DCMAKE_HIP_COMPILER_ROCM_ROOT=$RocmRoot" "-DCMAKE_PREFIX_PATH=$RocmRoot" `
    "-DCMAKE_HIP_FLAGS=--rocm-path=$RocmRoot --rocm-device-lib-path=$RocmRoot/lib/llvm/amdgcn/bitcode"
if ($LASTEXITCODE -ne 0) { throw 'CMake configuration failed.' }
& $Cmake --build $build --target strata-q4-lite --parallel 6
if ($LASTEXITCODE -ne 0) { throw 'Strata build failed.' }
New-Item -ItemType Directory -Force -Path $bin | Out-Null
Copy-Item -LiteralPath (Join-Path $build 'strata-q4-lite.exe') -Destination $bin
