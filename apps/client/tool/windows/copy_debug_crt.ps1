$ErrorActionPreference = 'Stop'

$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..\..\..\..')).Path
$debugDir = Join-Path $repoRoot 'apps\client\build\windows\x64\runner\Debug'
if (-not (Test-Path $debugDir)) {
  Write-Error "Debug output directory not found: $debugDir"
  exit 1
}

$vswhere = "${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer\vswhere.exe"
if (-not (Test-Path $vswhere)) {
  Write-Error "vswhere not found: $vswhere"
  exit 1
}
$vsPath = & $vswhere -latest -products * -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath
if ($LASTEXITCODE -ne 0 -or [string]::IsNullOrWhiteSpace($vsPath)) {
  Write-Error 'Visual Studio installation not found via vswhere'
  exit 1
}

$redistRoot = Join-Path $vsPath 'VC\Redist\MSVC'
$searchedCrt = @($redistRoot)
$debugCrtDir = $null
if (Test-Path $redistRoot) {
  $versions = Get-ChildItem -Path $redistRoot -Directory |
    Where-Object { $_.Name -match '^\d+(\.\d+)+$' } |
    Sort-Object { [version]$_.Name } -Descending
  foreach ($versionDir in $versions) {
    $candidate = Join-Path $versionDir.FullName 'debug_nonredist\x64\Microsoft.VC143.DebugCRT'
    $searchedCrt += $candidate
    if (Test-Path $candidate) {
      $debugCrtDir = $candidate
      break
    }
  }
}
if (-not $debugCrtDir) {
  Write-Error ("Debug CRT directory not found. Searched:`n" + ($searchedCrt -join "`n"))
  exit 1
}
foreach ($dllName in @('vcruntime140d.dll', 'vcruntime140_1d.dll', 'msvcp140d.dll')) {
  $dllPath = Join-Path $debugCrtDir $dllName
  if (-not (Test-Path $dllPath)) {
    Write-Error "Required debug CRT DLL not found: $dllPath"
    exit 1
  }
}
Copy-Item -Path (Join-Path $debugCrtDir '*.dll') -Destination $debugDir -Force

$kitBinRoot = "${env:ProgramFiles(x86)}\Windows Kits\10\bin"
$searchedUcrt = @($kitBinRoot)
$ucrtDll = $null
if (Test-Path $kitBinRoot) {
  $kitVersions = Get-ChildItem -Path $kitBinRoot -Directory |
    Where-Object { $_.Name -match '^\d+(\.\d+)+$' } |
    Sort-Object { [version]$_.Name } -Descending
  foreach ($kitDir in $kitVersions) {
    $candidate = Join-Path $kitDir.FullName 'x64\ucrt\ucrtbased.dll'
    $searchedUcrt += $candidate
    if (Test-Path $candidate) {
      $ucrtDll = $candidate
      break
    }
  }
}
if (-not $ucrtDll) {
  Write-Error ("ucrtbased.dll not found. Searched:`n" + ($searchedUcrt -join "`n"))
  exit 1
}
Copy-Item -Path $ucrtDll -Destination $debugDir -Force
