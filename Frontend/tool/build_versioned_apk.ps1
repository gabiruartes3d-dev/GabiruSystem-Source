param(
    [switch]$SkipBuild,
    [string]$DestinationDirectory
)

$ErrorActionPreference = 'Stop'
$frontendDirectory = Split-Path -Parent $PSScriptRoot
$repositoryDirectory = Split-Path -Parent $frontendDirectory

if ([string]::IsNullOrWhiteSpace($DestinationDirectory)) {
    $DestinationDirectory = Split-Path -Parent $repositoryDirectory
}

$pubspecPath = Join-Path $frontendDirectory 'pubspec.yaml'
$versionLine = Select-String -LiteralPath $pubspecPath -Pattern '^version:\s*([0-9]+\.[0-9]+\.[0-9]+)\+[0-9]+\s*$' | Select-Object -First 1
if ($null -eq $versionLine) {
    throw 'Não foi possível localizar a versão no pubspec.yaml.'
}

$version = $versionLine.Matches[0].Groups[1].Value
if (-not $SkipBuild) {
    Push-Location $frontendDirectory
    try {
        & flutter build apk --release
        if ($LASTEXITCODE -ne 0) {
            throw "A compilação do APK falhou com o código $LASTEXITCODE."
        }
    }
    finally {
        Pop-Location
    }
}

$sourceApk = Join-Path $frontendDirectory 'build\app\outputs\flutter-apk\app-release.apk'
if (-not (Test-Path -LiteralPath $sourceApk)) {
    throw "APK não encontrado em $sourceApk."
}

$destinationApk = Join-Path $DestinationDirectory "GabiruSystem-v$version.apk"
Copy-Item -LiteralPath $sourceApk -Destination $destinationApk -Force
Write-Output $destinationApk
