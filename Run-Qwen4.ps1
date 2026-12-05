[CmdletBinding()]
param(
    [Parameter(Position = 0)]
    [string] $Prompt,

    [ValidateRange(2, 1024)]
    [int] $Tokens = 128,

    [ValidateSet('off', 'low', 'high', 'xhigh')]
    [string] $Effort = 'off',

    [switch] $Mtp,

    [ValidateRange(1, 3)]
    [int] $Spec = 1,

    [switch] $Sample,

    [ValidateRange(0.5, 4.5)]
    [double] $VramBudget,

    [switch] $Interactive,

    [string] $Source = (Join-Path $PSScriptRoot 'upstream'),
    [string] $Engine = (Join-Path $PSScriptRoot 'bin\strata-q4-lite.exe'),
    [string] $Models = (Join-Path $PSScriptRoot 'models'),
    [string] $Python = 'python.exe'
)

$ErrorActionPreference = 'Stop'
$Engine = (Resolve-Path -LiteralPath $Engine).Path
$Source = (Resolve-Path -LiteralPath $Source).Path
$Models = (Resolve-Path -LiteralPath $Models).Path
$build = Split-Path -Parent $Engine
$temp = Join-Path $PSScriptRoot 'runtime-tmp'
New-Item -ItemType Directory -Force -Path $temp | Out-Null
$test = Join-Path $PSScriptRoot 'smoke_test.py'
if (!$PSBoundParameters.ContainsKey('VramBudget')) {
    $VramBudget = if ($Mtp) { 3.5 } else { 4.0 }
}

$engineArgs = @(
    '-B', $test,
    '--source', $Source,
    '--engine', $Engine,
    '--models', $Models,
    '--hip-bin', $build,
    '--hip-temp', $temp,
    '--effort', $Effort,
    '--spec', $Spec,
    '--vram-budget', $VramBudget.ToString([Globalization.CultureInfo]::InvariantCulture)
)
if ($Mtp) { $engineArgs += '--mtp' }
if ($Sample) { $engineArgs += '--sample' }
if ($Interactive) { $engineArgs += '--interactive' }
if ($Prompt -or $Effort -ne 'off' -or $Mtp -or $Sample -or $Interactive) {
    $engineArgs += @('--tokens', $Tokens)
}
if ($Prompt) {
    $engineArgs += @('--prompt', $Prompt)
}

$previousEncoding = $env:PYTHONIOENCODING
try {
    $env:PYTHONIOENCODING = 'utf-8'
    & $Python @engineArgs
    exit $LASTEXITCODE
} finally {
    $env:PYTHONIOENCODING = $previousEncoding
}
