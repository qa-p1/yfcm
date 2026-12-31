; Makes the Windows installer. No admin rights are needed.
#ifndef Version
  #define Version "0.0.0"
#endif
[Setup]
AppId={{B7D0A3F4-52C1-4E0B-8C6E-0F3C9A41D2E7}
AppName=yfcm
AppVersion={#Version}
AppPublisher=yfcm
AppPublisherURL=https://github.com/qa-p1/yfcm
DefaultDirName={localappdata}\Programs\yfcm
DefaultGroupName=yfcm
DisableProgramGroupPage=yes
DisableDirPage=auto
PrivilegesRequired=lowest
MinVersion=10.0.17763
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
LicenseFile=..\LICENSE
SetupIconFile=runner\resources\app_icon.ico
UninstallDisplayIcon={app}\yfcm.exe
Compression=lzma2/max
SolidCompression=yes
WizardStyle=modern
ChangesAssociations=yes
ChangesEnvironment=yes
CloseApplications=yes

[Tasks]
Name: desktop; Description: "{cm:CreateDesktopIcon}"; Flags: unchecked
Name: path; Description: "Let terminals find the command yfcm"; Flags: unchecked

[Files]
Source: "..\build\windows\x64\runner\Release\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs

[Icons]
Name: "{group}\yfcm"; Filename: "{app}\yfcm.exe"
Name: "{autodesktop}\yfcm"; Filename: "{app}\yfcm.exe"; Tasks: desktop

[Registry]
; yfcm stands under "Open with" and never takes a kind of file from another program.
Root: HKCU; Subkey: "Software\Classes\.jpg\OpenWithProgids"; ValueType: string; ValueName: "yfcm.photo"; ValueData: ""; Flags: uninsdeletevalue
Root: HKCU; Subkey: "Software\Classes\.jpeg\OpenWithProgids"; ValueType: string; ValueName: "yfcm.photo"; ValueData: ""; Flags: uninsdeletevalue
Root: HKCU; Subkey: "Software\Classes\.png\OpenWithProgids"; ValueType: string; ValueName: "yfcm.photo"; ValueData: ""; Flags: uninsdeletevalue
Root: HKCU; Subkey: "Software\Classes\.webp\OpenWithProgids"; ValueType: string; ValueName: "yfcm.photo"; ValueData: ""; Flags: uninsdeletevalue
Root: HKCU; Subkey: "Software\Classes\.tif\OpenWithProgids"; ValueType: string; ValueName: "yfcm.photo"; ValueData: ""; Flags: uninsdeletevalue
Root: HKCU; Subkey: "Software\Classes\.tiff\OpenWithProgids"; ValueType: string; ValueName: "yfcm.photo"; ValueData: ""; Flags: uninsdeletevalue
Root: HKCU; Subkey: "Software\Classes\.heic\OpenWithProgids"; ValueType: string; ValueName: "yfcm.photo"; ValueData: ""; Flags: uninsdeletevalue
Root: HKCU; Subkey: "Software\Classes\.heif\OpenWithProgids"; ValueType: string; ValueName: "yfcm.photo"; ValueData: ""; Flags: uninsdeletevalue
Root: HKCU; Subkey: "Software\Classes\.avif\OpenWithProgids"; ValueType: string; ValueName: "yfcm.photo"; ValueData: ""; Flags: uninsdeletevalue
Root: HKCU; Subkey: "Software\Classes\.dng\OpenWithProgids"; ValueType: string; ValueName: "yfcm.photo"; ValueData: ""; Flags: uninsdeletevalue
Root: HKCU; Subkey: "Software\Classes\.cr2\OpenWithProgids"; ValueType: string; ValueName: "yfcm.photo"; ValueData: ""; Flags: uninsdeletevalue
Root: HKCU; Subkey: "Software\Classes\.cr3\OpenWithProgids"; ValueType: string; ValueName: "yfcm.photo"; ValueData: ""; Flags: uninsdeletevalue
Root: HKCU; Subkey: "Software\Classes\.nef\OpenWithProgids"; ValueType: string; ValueName: "yfcm.photo"; ValueData: ""; Flags: uninsdeletevalue
Root: HKCU; Subkey: "Software\Classes\.arw\OpenWithProgids"; ValueType: string; ValueName: "yfcm.photo"; ValueData: ""; Flags: uninsdeletevalue
Root: HKCU; Subkey: "Software\Classes\.raf\OpenWithProgids"; ValueType: string; ValueName: "yfcm.photo"; ValueData: ""; Flags: uninsdeletevalue
Root: HKCU; Subkey: "Software\Classes\.orf\OpenWithProgids"; ValueType: string; ValueName: "yfcm.photo"; ValueData: ""; Flags: uninsdeletevalue
Root: HKCU; Subkey: "Software\Classes\.rw2\OpenWithProgids"; ValueType: string; ValueName: "yfcm.photo"; ValueData: ""; Flags: uninsdeletevalue
Root: HKCU; Subkey: "Software\Classes\.pef\OpenWithProgids"; ValueType: string; ValueName: "yfcm.photo"; ValueData: ""; Flags: uninsdeletevalue
Root: HKCU; Subkey: "Software\Classes\.srw\OpenWithProgids"; ValueType: string; ValueName: "yfcm.photo"; ValueData: ""; Flags: uninsdeletevalue
Root: HKCU; Subkey: "Software\Classes\yfcm.photo"; ValueType: string; ValueData: "Photo"; Flags: uninsdeletekey
Root: HKCU; Subkey: "Software\Classes\yfcm.photo\DefaultIcon"; ValueType: string; ValueData: "{app}\yfcm.exe,0"
Root: HKCU; Subkey: "Software\Classes\yfcm.photo\shell\open\command"; ValueType: string; ValueData: """{app}\yfcm.exe"" ""%1"""
Root: HKCU; Subkey: "Software\Classes\Applications\yfcm.exe\shell\open\command"; ValueType: string; ValueData: """{app}\yfcm.exe"" ""%1"""; Flags: uninsdeletekey
; Links like yfcm://camera/ruby. around.cpp writes the same for a yfcm that was only unpacked.
Root: HKCU; Subkey: "Software\Classes\yfcm"; ValueType: string; ValueData: "URL:yfcm"; Flags: uninsdeletekey
Root: HKCU; Subkey: "Software\Classes\yfcm"; ValueType: string; ValueName: "URL Protocol"; ValueData: ""
Root: HKCU; Subkey: "Software\Classes\yfcm\DefaultIcon"; ValueType: string; ValueData: "{app}\yfcm.exe,0"
Root: HKCU; Subkey: "Software\Classes\yfcm\shell\open\command"; ValueType: string; ValueData: """{app}\yfcm.exe"" ""%1"""
Root: HKCU; Subkey: "Software\Classes\Directory\shell\yfcm"; ValueType: string; ValueData: "Open with yfcm"; Flags: uninsdeletekey
Root: HKCU; Subkey: "Software\Classes\Directory\shell\yfcm"; ValueType: string; ValueName: "Icon"; ValueData: "{app}\yfcm.exe,0"
Root: HKCU; Subkey: "Software\Classes\Directory\shell\yfcm\command"; ValueType: string; ValueData: """{app}\yfcm.exe"" ""%1"""
Root: HKCU; Subkey: "Environment"; ValueType: expandsz; ValueName: "Path"; ValueData: "{olddata};{app}"; Tasks: path; Check: NotOnPath
; Where the window stood.
Root: HKCU; Subkey: "Software\yfcm"; Flags: dontcreatekey uninsdeletekey

[Run]
Filename: "{app}\yfcm.exe"; Description: "{cm:LaunchProgram,yfcm}"; Flags: nowait postinstall skipifsilent

[Code]
function PathNow(): String;
begin
  if not RegQueryStringValue(HKCU, 'Environment', 'Path', Result) then Result := '';
end;

function NotOnPath(): Boolean;
begin
  Result := Pos(';' + Uppercase(ExpandConstant('{app}')) + ';', ';' + Uppercase(PathNow()) + ';') = 0;
end;

// Takes only our own folder out of the path again.
procedure CurUninstallStepChanged(Step: TUninstallStep);
var
  Path: String;
  At: Integer;
begin
  if Step <> usPostUninstall then Exit;
  Path := ';' + PathNow() + ';';
  At := Pos(';' + Uppercase(ExpandConstant('{app}')) + ';', Uppercase(Path));
  if At = 0 then Exit;
  Delete(Path, At, Length(ExpandConstant('{app}')) + 1);
  Path := Copy(Path, 2, Length(Path) - 2);
  RegWriteExpandStringValue(HKCU, 'Environment', 'Path', Path);
end;
