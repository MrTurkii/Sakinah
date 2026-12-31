param([Parameter(Mandatory)][string]$Suite)
$ErrorActionPreference='Stop'
if($env:GITHUB_ACTIONS -ne 'true' -or $env:RUNNER_ENVIRONMENT -ne 'github-hosted'){throw 'Disposable hosted runner required'}
$folder="$env:LOCALAPPDATA/Sakinah.Flutter/App"
function Install-Preview($file){
  $log=Join-Path $env:RUNNER_TEMP ("setup-"+[Guid]::NewGuid()+".log")
  $p=Start-Process (Resolve-Path $file).Path -ArgumentList "/VERYSILENT /SUPPRESSMSGBOXES /NORESTART /LOG=""$log""" -Wait -PassThru
  if($p.ExitCode){
    if(Test-Path $log){Get-Content $log -Tail 42 | Write-Host}
    throw "Install failed $($p.ExitCode)"
  }
  Get-FileHash "$folder/sakinah.exe"
}
function Open-Shortcut($location){
  $links=@(Get-ChildItem ([Environment]::GetFolderPath($location)) -Filter '*Flutter*.lnk')
  if($links.Count -ne 1){throw "$location shortcut count $($links.Count)"}
  Start-Process $links[0].FullName
  Start-Sleep 9
  $instances=@(Get-Process sakinah)
  $p=$instances[0]
  if($instances.Count -ne 1 -or !$p.MainWindowHandle -or !$p.Responding){throw 'Expected one responsive window'}
  Write-Host "$location pid=$($p.Id) bytes=$($p.WorkingSet64) version=$($p.MainModule.FileVersionInfo.ProductVersion)"
  return $p
}
function Close-Preview($p){
  if(!$p.CloseMainWindow() -or !$p.WaitForExit(20000)){throw 'Failed to close UI'}
}
$upgrade=$Suite -eq 'Upgrade and desktop widget'
if($upgrade){
  curl.exe -fsSL --retry 2 https://sakinah-windows-beta.hospitablelime4.chatgpt.site/Sakinah-Windows-1.6.5-x64.exe -o previous.exe
  if($LASTEXITCODE -or (Get-FileHash previous.exe).Hash -ne 'A94E8B18503490DF490A9D601079DA5AB625DA9024014C53C66E0805669729AC'){throw 'Incorrect baseline installer'}
  Install-Preview previous.exe
  Close-Preview (Open-Shortcut Programs)
  $dir=Get-ChildItem $env:APPDATA -Recurse -Directory -Filter sakinah | Where-Object FullName -like '*\sakinah\sakinah' | Select-Object -First 1
  if(!$dir){throw 'Missing prior app support directory'}
  $file=Join-Path $dir.FullName 'profile.json'
  $data=@{schema=1;data=@{hourCycle='24';theme='dark';qaMarker='retained'};stamps=@{}}
  $data | ConvertTo-Json -Depth 5 | Set-Content $file -Encoding utf8NoBOM
  Close-Preview (Open-Shortcut Programs)
  # Allow the outgoing helper to finish its last write before replacing files.
  $deadline=(Get-Date).AddSeconds(30)
  while(Get-Process -Name Sakinah.Reminders -ErrorAction SilentlyContinue){
    if((Get-Date) -gt $deadline){throw 'Prior helper still active'}
    Start-Sleep -Milliseconds 300
  }
  Start-Sleep -Seconds 2
}
Install-Preview artifacts/Sakinah-Flutter-x64-preview.exe
if($upgrade){
  $first=Open-Shortcut DesktopDirectory
  $second=Open-Shortcut Programs
  if($first.Id -ne $second.Id){throw 'Duplicate launch'}
  Close-Preview $first
  Close-Preview (Open-Shortcut Programs)
  $saved=(Get-Content $file -Raw|ConvertFrom-Json).data
  if($saved.qaMarker -ne 'retained' -or $saved.theme -ne 'dark' -or $saved.hourCycle -ne '24'){throw 'Profile not retained'}
  Write-Host 'Upgrade profile sentinel, theme and clock retained'
  & "$PSScriptRoot/WidgetInstalled.ps1" -Folder $folder
}elseif($Suite -eq "Scheduled test pair"){
  powershell.exe -NoProfile -File "$PSScriptRoot/Delivery.ps1" -Folder $folder
  if($LASTEXITCODE){throw "Scheduled test pair failed"}
}else{
  powershell.exe -NoProfile -File "$PSScriptRoot/Receipt.ps1" -Folder $folder
  if($LASTEXITCODE){throw 'Missing notification receipts'}
}

if ($upgrade) {
  $scratch = Join-Path $env:RUNNER_TEMP 'future-build'
  New-Item -ItemType Directory $scratch | Out-Null
  $future = Join-Path $scratch 'sakinah.exe'
  Copy-Item "$env:windir\System32\cmd.exe" $future
  if ((Get-Item $future).VersionInfo.FileMajorPart -lt 2) { throw 'Invalid future fixture' }
  $digest = (Get-FileHash $future).Hash
  $setup = (Resolve-Path artifacts/Sakinah-Flutter-x64-preview.exe).Path
  $process = Start-Process $setup -ArgumentList "/DIR=""$scratch"" /VERYSILENT /SUPPRESSMSGBOXES /NORESTART" -Wait -PassThru
  if ($process.ExitCode -ne 7 -or (Get-FileHash $future).Hash -ne $digest) { throw "Downgrade guard failed $($process.ExitCode)" }
  Write-Host 'Newer file retained, downgrade refused'
}
