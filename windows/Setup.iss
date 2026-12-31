; Optional Windows x64 preview. ISCC windows\Setup.iss after flutter build windows.
; Installs side-by-side with Sakinah.Daily (1.5.x). No remote binaries.
#define Release "..\build\windows\x64\runner\Release"
[Setup]
AppId=Sakinah.Flutter.Desktop
AppName=سَكِينة Flutter
AppVersion=1.7.1
VersionInfoVersion=1.7.1.16
DefaultDirName={localappdata}\Sakinah.Flutter\App
PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
OutputBaseFilename=Sakinah-Flutter-x64-preview
SetupIconFile=native\Sakinah.ico
UninstallDisplayIcon={app}\sakinah.exe
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
CloseApplications=yes
RestartApplications=no
[Files]
Source: "{#Release}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs
[Tasks]
Name: "desktopicon"; Description: "إنشاء اختصار سَكِينة على سطح المكتب"
[Icons]
Name: "{userprograms}\سَكِينة Flutter"; Filename: "{app}\sakinah.exe"; WorkingDir: "{app}"; AppUserModelID: "Sakinah.Flutter.Desktop"
Name: "{userdesktop}\سَكِينة Flutter"; Filename: "{app}\sakinah.exe"; WorkingDir: "{app}"; AppUserModelID: "Sakinah.Flutter.Desktop"; Tasks: desktopicon
[Run]
Filename: "{app}\sakinah.exe"; WorkingDir: "{app}"; Description: "تشغيل سَكِينة"; Flags: nowait postinstall skipifsilent
[UninstallRun]
Filename: "{app}\Sakinah.Reminders.exe"; Parameters: "--unregister"; Flags: runhidden waituntilterminated; RunOnceId: "SakinahReminders"

[Code]
function PrepareToInstall(var NeedsRestart: Boolean): String;
var
  A, B, C, D: Cardinal;
  Target: String;
begin
  Result := '';
  Target := ExpandConstant('{app}\sakinah.exe');
  if FileExists(Target) then begin
    if not GetVersionNumbers(Target, A, B) or
       not GetVersionNumbers(ExpandConstant('{srcexe}'), C, D) then
      Result := 'تعذر التحقق من الإصدار الحالي.'
    else if (A > C) or ((A = C) and (B > D)) then
      Result := 'يوجد إصدار أحدث من سَكِينة في هذا المجلد.';
  end;
end;
