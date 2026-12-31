# Run locally on Windows x64 from the extracted source tree.
$ErrorActionPreference = 'Stop'
Set-Location (Split-Path $PSScriptRoot -Parent)
function Invoke-Checked {
    param([string]$Command,[string[]]$Arguments)
    & $Command @Arguments
    if ($LASTEXITCODE -ne 0) {throw "$Command failed ($LASTEXITCODE)"}
}
if ($env:OS -ne 'Windows_NT' -or ![Environment]::Is64BitOperatingSystem) {throw 'Windows x64 required'}
foreach ($name in 'flutter','dotnet') {Get-Command $name -ErrorAction Stop | Out-Null}
Invoke-Checked flutter @('pub','get','--enforce-lockfile')
Invoke-Checked flutter @('test')
Invoke-Checked dotnet @('run','--project','test/windows/Verify.csproj','--','.','.')
Invoke-Checked dotnet @('run','--project','test/windows/Verify.csproj','-p:State=true','--','.','.')
Invoke-Checked flutter @('build','windows','--release')
$release = 'build/windows/x64/runner/Release'
foreach ($file in 'sakinah.exe','Sakinah.Reminders.exe','Sakinah.png','Sakinah.ico','flutter_windows.dll','data/app.so','data/flutter_assets/assets/fonts/thuluth.ttf','audio/regular.wav','audio/fajr.wav') {
    if (!(Test-Path -LiteralPath (Join-Path $release $file))) {throw "Missing $file"}
}
$zip = "build/Sakinah-Windows-x64-$(Get-Date -Format yyyyMMdd-HHmmss).zip"
Compress-Archive -Path "$release/*" -DestinationPath $zip
Get-FileHash $zip
Write-Host 'Build only. Test delivery separately using test/windows/Delivery.ps1.'
