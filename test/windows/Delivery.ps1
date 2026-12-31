# Run from PowerShell on the target Windows 10 or 11 test machine.
# Uses the helper packaged with the new Flutter app. Does not start Flutter.
param([Parameter(Mandatory=$true)][string]$Folder,
      [ValidateSet('system','silent','voice','adhan')][string]$Sound='system')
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
$request=@{pair=$true;sound=$Sound;rules=@(@{type='rules';city='Jubail';zone='Asia/Riyadh';lat=26.99921;lon=49.67047;method='UmmAlQura';hourCycle='24';beforeSound='system'})}
$result=Invoke-Reminder 'test' $request
Write-Host ($result | ConvertTo-Json -Compress)
if ((!$result.allowed -and !$result.permissionUnknown) -or !$result.testAt){throw 'Windows did not confirm test scheduling.'}
Write-Output 'Log both toasts manually. The second is due 60 seconds after the first. Do not dismiss until history is read.'
Start-Sleep -Seconds 132
$status=Invoke-Reminder 'status' @{}
Write-Host ($status | ConvertTo-Json -Compress)
if(!$status.testLeadInHistory){throw "First reminder absent from history."}
if(!$status.testMainInHistory){throw "Second reminder absent from history."}
if ($Sound -in 'voice','adhan') {Write-Output 'Recheck audio manually. Playback may still be in progress.'}
