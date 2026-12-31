# Run from PowerShell on the target Windows 10 or 11 test machine.
# Uses the helper packaged with the new Flutter app. Does not start Flutter.
param([Parameter(Mandatory=$true)][string]$Folder)
if($env:GITHUB_ACTIONS -ne 'true' -or $env:RUNNER_ENVIRONMENT -ne 'github-hosted'){throw 'Disposable hosted runner required'}
$ErrorActionPreference='Stop'
$path=(Resolve-Path (Join-Path $Folder 'Sakinah.Reminders.exe')).Path
if(Get-Process -Name sakinah -ErrorAction SilentlyContinue){throw 'Close Sakinah first.'}
function Invoke-Reminder([string]$Method,[object]$Request) {
    $info=New-Object System.Diagnostics.ProcessStartInfo
    $info.FileName=$path
    $info.UseShellExecute=$false
    $info.RedirectStandardInput=$true
    $info.RedirectStandardOutput=$true
    $info.StandardOutputEncoding=[Text.Encoding]::UTF8
    $info.Arguments="--ipc $Method"
    $p=[Diagnostics.Process]::Start($info)
    $payload=[Text.Encoding]::UTF8.GetBytes(($Request|ConvertTo-Json -Depth 8 -Compress))
    $p.StandardInput.BaseStream.Write($payload,0,$payload.Length)
    $p.StandardInput.Close()
    $text=$p.StandardOutput.ReadToEnd()
    $p.WaitForExit()
    if ($p.ExitCode -ne 0){throw "Helper failed $($p.ExitCode)"}
    return ($text|ConvertFrom-Json)
}
$asm=[Reflection.Assembly]::LoadFrom($path)
$calc=$asm.GetType('Sakinah.PrayerPlan').GetMethod('Times',[Reflection.BindingFlags]'NonPublic,Static')
$city=$asm.CreateInstance('Sakinah.Entry')
$city.lat=0
$city.method='UmmAlQura'
$now=[DateTimeOffset]::UtcNow
$found=$false
:search foreach($offset in @(0,-1,1)){
for($i=-900;$i -le 900;$i++){
  $city.lon=$i/5.0
  $times=$calc.Invoke($null,@($city,$now.UtcDateTime.Date.AddDays($offset)))
  $at=$times[3]
  $delta=$at-$now.ToUnixTimeMilliseconds()
  if($delta -gt 125000 -and $delta -lt 195000){$found=$true;break search}
}
}
if(!$found){throw 'Unable to find test longitude'}
$inputData=@{rules=@(@{type='rules';zone='UTC';method='UmmAlQura';city='QA';lat=0;lon=$city.lon;hourCycle='24';selected=@('asr');sound='system';beforeSound='system';minutes=@{asr=1};options=@{iqama=$true;adhan=$true;beforePrayer=$true;lead=1}})}
$inputData.rules+=@{id='morning';title='أذكار الصباح';time=[DateTimeOffset]::FromUnixTimeMilliseconds($at+120000).ToLocalTime().ToString('HH:mm')}
$first=Invoke-Reminder 'schedule' $inputData
Write-Host ($first|ConvertTo-Json -Compress)
if(!$first.saved){throw 'First save failed'}
$r=Invoke-Reminder 'schedule' $inputData
Write-Host ($r|ConvertTo-Json -Compress)
if(!$r.saved -or $r.next -ne ($at-60000)){throw 'Scheduled time mismatch'}
if(Get-Process -Name sakinah -ErrorAction SilentlyContinue){throw 'UI unexpectedly running'}
$links=@(Get-ChildItem ([Environment]::GetFolderPath('Programs')) -Filter '*Flutter*.lnk')
$links | Select-Object Name | Out-Host

while ([DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds() -lt $at+134000) {
  if(Get-Process -Name sakinah -ErrorAction SilentlyContinue){throw 'UI unexpectedly running'}
  Start-Sleep 2
}
$manager=[Windows.UI.Notifications.ToastNotificationManager,Windows.UI.Notifications,ContentType=WindowsRuntime]
$history=$manager::History.GetHistory('Sakinah.Flutter.Desktop')
foreach($time in @(($at-60000),$at,($at+60000),($at+120000))){
  $tag=$time.ToString("x")
  $rows=@($history|Where-Object {$_.Group -eq 'Sakinah14' -and $_.Tag -eq $tag})
  Write-Host "Expected: $time tag: $tag found:" $rows.Count
  if($rows.Count -ne 1){throw 'Missing toast'}
  $xml=$rows[0].Content.GetXml()
  Write-Host $xml
  $expected=if($time -eq $at+120000){'أذكار الصباح'}elseif($time -eq $at+60000){'إقامة'}elseif($time -eq $at){'حان الآن وقت صلاة العصر'}else{'باقي دقيقة على صلاة العصر'}
  if(!$xml.Contains($expected)){throw 'Wrong reminder content'}
}
$events=@(Get-WinEvent -ListLog '*Notification*' -ErrorAction SilentlyContinue | Where-Object IsEnabled | ForEach-Object {
  Get-WinEvent -FilterHashtable @{LogName=$_.LogName;Id=3153;StartTime=(Get-Date).AddMinutes(-8)} -ErrorAction SilentlyContinue | Where-Object { $_.Message -match 'is delivered to Sakinah' }
})
$events | Select-Object TimeCreated,Id,Message | Format-List | Out-Host
foreach($time in @(($at-60000),$at,($at+60000),($at+120000))){
  $matchesAtTime=@($events|Where-Object {$_.Id -eq 3153 -and [Math]::Abs(([DateTimeOffset]$_.TimeCreated).ToUnixTimeMilliseconds()-$time) -lt 10000})
  if($matchesAtTime.Count -ne 1){throw "Missing, late or duplicate OS receipt at $time"}
  Write-Host 'Delivery delta ms:' (([DateTimeOffset]$matchesAtTime[0].TimeCreated).ToUnixTimeMilliseconds()-$time)
}
if($links.Count -ne 1){throw 'Start link count mismatch'}
if(!$r.renewal -or !$r.allowed){throw 'Renewal or permission not confirmed'}
