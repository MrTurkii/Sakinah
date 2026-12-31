# Run only in a throwaway Windows profile with Flutter closed. No changes to clock or desktop settings.
param([Parameter(Mandatory=$true)][string]$Folder)
$ErrorActionPreference = 'Stop'
if ($env:GITHUB_ACTIONS -ne 'true' -and $env:SAKINAH_DISPOSABLE_WIDGET_TEST -ne '1') {
    throw 'A disposable runner or explicitly designated disposable profile is required.'
}
$exe = (Resolve-Path (Join-Path $Folder 'Sakinah.Reminders.exe')).Path
$base = Join-Path $env:LOCALAPPDATA 'Sakinah.Flutter'
$config = Join-Path $base 'Widget.json'
$position = Join-Path $base 'Position.txt'
$run = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'
$id = 'Sakinah.Flutter.Desktop'
function Get-WidgetStartup { [Microsoft.Win32.Registry]::GetValue("HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\Run",$id,$null) }
if ((Get-Process -Name sakinah -ErrorAction SilentlyContinue) -or (Get-WidgetStartup) -or
    (Test-Path $position) -or (Test-Path $config)) {
    throw 'Expected a fresh test profile with no preexisting widget state and no running Flutter window.'
}
function Set-WidgetOptions([hashtable]$options) {
    $info = [Diagnostics.ProcessStartInfo]::new($exe,'--ipc widget')
    $info.UseShellExecute = $false
    $info.RedirectStandardInput = $true
    $info.RedirectStandardOutput = $true
    $info.StandardOutputEncoding = [Text.Encoding]::UTF8
    $child = [Diagnostics.Process]::Start($info)
    try {
        $read = $child.StandardOutput.ReadToEndAsync()
        $bytes = [Text.Encoding]::UTF8.GetBytes(($options | ConvertTo-Json -Depth 8 -Compress))
        $child.StandardInput.BaseStream.Write($bytes,0,$bytes.Length)
        $child.StandardInput.Close()
        if (!$child.WaitForExit(25000) -or !$read.Wait(5000)) { throw 'Widget IPC stalled' }
        $reply = $read.Result | ConvertFrom-Json
        if ($child.ExitCode -ne 0 -or !$reply.saved) { throw "Widget IPC failed: $($read.Result)" }
    } finally { $child.Dispose() }
}

# Inspect actual HWNDs of the installed binary. Do not use process existence as a
# substitute for visibility. Synthetic mouse messages are confined to this window.
Add-Type -TypeDefinition @'
using System;
using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Text;
using System.Text.RegularExpressions;
public static class WidgetCheck {
    public struct Rect { public int Left,Top,Right,Bottom; }
    delegate bool EnumProc(IntPtr hwnd,IntPtr data);
    [DllImport("user32.dll")] static extern bool EnumChildWindows(IntPtr parent,EnumProc proc,IntPtr data);
    [DllImport("user32.dll",CharSet=CharSet.Unicode)] static extern IntPtr FindWindow(string classname,string title);
    [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr hwnd,out int pid);
    [DllImport("user32.dll")] static extern int GetWindowLong(IntPtr hwnd,int index);
    [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr hwnd);
    [DllImport("user32.dll")] static extern bool IsIconic(IntPtr hwnd);
    [DllImport("user32.dll")] static extern bool GetWindowRect(IntPtr hwnd,out Rect rect);
    [DllImport("user32.dll")] static extern IntPtr MonitorFromWindow(IntPtr hwnd,int flags);
    [DllImport("user32.dll")] static extern bool GetLayeredWindowAttributes(IntPtr hwnd,out uint color,out byte alpha,out uint flags);
    [DllImport("user32.dll",CharSet=CharSet.Unicode)] static extern IntPtr SendMessageTimeout(IntPtr hwnd,int msg,IntPtr wp,IntPtr lp,int flags,int timeout,out IntPtr result);
    [DllImport("user32.dll",CharSet=CharSet.Unicode)] static extern IntPtr SendMessageTimeout(IntPtr hwnd,int msg,IntPtr wp,StringBuilder lp,int flags,int timeout,out IntPtr result);
    [DllImport("user32.dll")] static extern bool ShowWindowAsync(IntPtr hwnd,int cmd);
    static IntPtr window;
    public static int Check(string exe,double expected,bool topmost) {
        window=FindWindow(null,"Sakinah.Desktop.Widget");
        int pid;
        if(window==IntPtr.Zero||GetWindowThreadProcessId(window,out pid)==0)throw new Exception("Widget HWND not found");
        using(var p=Process.GetProcessById(pid))
            if(!string.Equals(p.MainModule.FileName,exe,StringComparison.OrdinalIgnoreCase))throw new Exception("Unexpected widget owner");
        if(!IsWindowVisible(window)||IsIconic(window)||MonitorFromWindow(window,0)==IntPtr.Zero)
            throw new Exception("Widget hidden, minimized or off screen");
        int style=GetWindowLong(window,-20);
        if((style&0x80)==0||((style&8)!=0)!=topmost)throw new Exception("Wrong tool window or topmost state");
        byte alpha;uint color,flags;
        if(!GetLayeredWindowAttributes(window,out color,out alpha,out flags)||(flags&2)==0||Math.Abs(alpha-expected*255)>1)
            throw new Exception("Unexpected window alpha "+alpha);
        return pid;
    }
    public static string Labels(){
        var text=new StringBuilder();
        EnumChildWindows(window,delegate(IntPtr h,IntPtr unused){
            var label=new StringBuilder(512);
            IntPtr result;
            if(SendMessageTimeout(h,13,(IntPtr)512,label,2,1500,out result)!=IntPtr.Zero)text.AppendLine(label.ToString());
            return true;
        },IntPtr.Zero);
        return text.ToString();
    }
    public static string Position(){
        Rect rect;
        if(!GetWindowRect(window,out rect)||rect.Right<=rect.Left||rect.Bottom<=rect.Top)
            throw new Exception("No drawable bounds");
        return rect.Left+","+rect.Top;
    }
    static void Message(int msg,int wp,int lp){
        IntPtr result;
        if(SendMessageTimeout(window,msg,(IntPtr)wp,(IntPtr)lp,2,3000,out result)==IntPtr.Zero)
            throw new Exception("Unresponsive widget: "+msg);
    }
    public static void Drag(){
        Message(0x201,1,2+(2<<16));
        Message(0x200,1,(-30&65535)+(36<<16));
        Message(0x202,0,2+(2<<16));
    }
    public static void Minimize(){ShowWindowAsync(window,6);}
    public static void Close(){Message(0x10,0,0);}
}
'@

$options = @{
    showWidget=$true; alwaysOnTop=$true; opacity=0.68; showWird=$true; wird='DailyPortion'
    rules=@(
        @{type='rules'; city='Jubail'; zone='Asia/Riyadh'; lat=26.99921; lon=49.67047; method='UmmAlQura'; hourCycle='24'; minutes=@{asr=7}},
        @{title='NotForTheWidget'; time='18:00'}
    )
}
function Assert-OnlyWidget([int]$expected) {
    $items = @(Get-CimInstance Win32_Process -Filter "Name='Sakinah.Reminders.exe'" |
        Where-Object { $_.ExecutablePath -eq $exe -and $_.CommandLine -match '--widget\s*$' })
    if ($items.Count -ne 1 -or $items[0].ProcessId -ne $expected) { throw 'Expected one installed widget' }
}
try {
    Set-WidgetOptions $options
    $owner = [WidgetCheck]::Check($exe,0.68,$true)
    Assert-OnlyWidget $owner
    if ((Get-WidgetStartup) -ne ('"'+$exe+'" --widget')) { throw 'Wrong startup command' }
    if ((Get-Content $config -Raw) -match 'NotForTheWidget') { throw 'Unrelated alarm data leaked to widget' }
    $initial = [WidgetCheck]::Labels()
    if ($initial -notmatch 'Jubail' -or $initial -match 'DailyPortion' -or $initial -notmatch 'هـ' -or $initial -notmatch 'كم باقي على' -or $initial -notmatch '\d\d:\d\d:\d\d') {
        throw "City, Hijri date or phase or countdown missing: $initial"
    }
    $before = $Matches[0]
    Start-Sleep -Milliseconds 2300
    if ([WidgetCheck]::Labels() -notmatch '\d\d:\d\d:\d\d' -or $Matches[0] -eq $before) { throw 'Countdown did not advance' }
    Write-Host 'Installed helper visible on monitor, layered alpha and timer checked with Flutter closed.'
    $start = [WidgetCheck]::Position()
    [WidgetCheck]::Drag()
    $saved = [WidgetCheck]::Position()
    if ($saved -eq $start -or (Get-Content $position -Raw) -ne $saved) { throw "Drag or position save failed ($start -> $saved)" }
    [WidgetCheck]::Minimize()
    Start-Sleep -Milliseconds 2300
    if ([WidgetCheck]::Check($exe,0.68,$true) -ne $owner) { throw 'Window did not recover' }
    $options.opacity=0.44
    $options.alwaysOnTop=$false
    $options.showWird=$false
    Set-WidgetOptions $options
    if ([WidgetCheck]::Check($exe,0.44,$false) -ne $owner -or [WidgetCheck]::Labels() -match 'DailyPortion') {
        throw 'Live settings did not update on existing window'
    }
    $second = Start-Process $exe -ArgumentList '--widget' -PassThru
    if (!$second.WaitForExit(5000) -or $second.ExitCode -ne 0) { throw 'Duplicate widget did not exit cleanly' }
    Assert-OnlyWidget $owner
    Write-Host 'Synthetic drag, position file, minimize recovery, live preferences and singleton checked.'
    $old = Get-Process -Id $owner
    [WidgetCheck]::Close()
    if (!$old.WaitForExit(5000)) { throw 'Widget did not close' }
    # Same command as Run at sign-in. This does not simulate a real reboot.
    $new = Start-Process $exe -ArgumentList '--widget' -PassThru
    $limit = [DateTime]::UtcNow.AddSeconds(12)
    do {
        if ($new.HasExited) { throw "Startup process exited $($new.ExitCode)" }
        try { $reloaded = [WidgetCheck]::Check($exe,0.44,$false); break }
        catch { if ([DateTime]::UtcNow -gt $limit) { throw }; Start-Sleep -Milliseconds 250 }
    } while ($true)
    if ($reloaded -ne $new.Id -or [WidgetCheck]::Position() -ne $saved) { throw 'Position or startup restore failed' }
    Set-WidgetOptions @{showWidget=$false}
    if (!$new.WaitForExit(4000) -or (Get-WidgetStartup)) { throw 'Disable did not remove startup entry and stop widget' }
    Write-Host 'Startup command and restoration after process restart passed. Actual reboot and human interaction unverified.'
} finally {
    if (Get-WidgetStartup) { Set-WidgetOptions @{showWidget=$false} }
}
