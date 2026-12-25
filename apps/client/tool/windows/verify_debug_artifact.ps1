$ErrorActionPreference = 'Stop'

$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..\..\..\..')).Path
$debugDir = Join-Path $repoRoot 'apps\client\build\windows\x64\runner\Debug'
$required = @(
  'gacha.exe',
  'data\flutter_assets\kernel_blob.bin',
  'flutter-version.txt',
  'vcruntime140d.dll',
  'msvcp140d.dll',
  'ucrtbased.dll'
)
$missing = @()
foreach ($item in $required) {
  $path = Join-Path $debugDir $item
  if (-not (Test-Path $path)) {
    $missing += $path
  }
}
if ($missing.Count -gt 0) {
  Write-Error ("Missing debug artifact files:`n" + ($missing -join "`n"))
  exit 1
}
