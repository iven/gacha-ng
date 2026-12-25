$ErrorActionPreference = 'Stop'

$output = & flutter --version --machine
if ($LASTEXITCODE -ne 0) {
  Write-Error "flutter --version --machine exited with code $LASTEXITCODE"
  exit 1
}
$info = ($output -join "`n") | ConvertFrom-Json
$flutterVersion = [string]$info.flutterVersion
$engineRevision = [string]$info.engineRevision
if ([string]::IsNullOrWhiteSpace($flutterVersion) -or [string]::IsNullOrWhiteSpace($engineRevision)) {
  Write-Error 'flutter --version --machine is missing flutterVersion or engineRevision'
  exit 1
}
if ($flutterVersion -match '[\x00-\x1F\x7F]' -or $engineRevision -match '[\x00-\x1F\x7F]') {
  Write-Error 'flutter --version --machine returned control characters'
  exit 1
}
$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..\..\..\..')).Path
$versionFile = Join-Path $repoRoot 'apps\client\build\windows\x64\runner\Debug\flutter-version.txt'
$content = "flutterVersion=$flutterVersion`nengineRevision=$engineRevision`n"
[System.IO.File]::WriteAllText($versionFile, $content, [System.Text.UTF8Encoding]::new($false))
