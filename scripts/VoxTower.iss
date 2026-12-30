[Setup]
AppId=VoxTower.Desktop.x64
AppName=VoxTower
AppVersion={#AppVersion}
AppVerName=VoxTower {#AppVersion}
VersionInfoVersion={#AppVersion}.0
AppPublisher=wsryhc
AppPublisherURL=https://github.com/wsryhc/VoxTower-Releases
DefaultDirName={localappdata}\Programs\VoxTower
DisableDirPage=no
UsePreviousAppDir=yes
PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
DisableProgramGroupPage=yes
WizardStyle=modern
SetupIconFile={#AppIcon}
UninstallDisplayIcon={app}\client\voxtower.exe
LicenseFile={#Bundle}\LICENSE
OutputDir={#Destination}
OutputBaseFilename=VoxTower-Setup-x64
Compression=lzma2/normal
SolidCompression=yes
CloseApplications=yes
RestartApplications=no

[Languages]
Name: "zhcn"; MessagesFile: "compiler:Languages\ChineseSimplified.isl"

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"

[Files]
Source: "{#Bundle}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{userprograms}\VoxTower"; Filename: "{app}\client\voxtower.exe"; Parameters: "--local-core"; WorkingDir: "{app}\client"
Name: "{userdesktop}\VoxTower"; Filename: "{app}\client\voxtower.exe"; Parameters: "--local-core"; WorkingDir: "{app}\client"; Tasks: desktopicon

[Run]
Filename: "{app}\client\voxtower.exe"; Parameters: "--local-core"; WorkingDir: "{app}\client"; Description: "{cm:LaunchProgram,VoxTower}"; Flags: nowait postinstall skipifsilent

[Code]
procedure CurUninstallStepChanged(CurUninstallStep: TUninstallStep);
var
  Value, Key: String;
begin
  if CurUninstallStep = usUninstall then begin
    Key := 'Software\Microsoft\Windows\CurrentVersion\Run';
    if RegQueryStringValue(HKCU, Key, 'VoxTower', Value) and
       (CompareText(Value, ExpandConstant('"{app}\client\voxtower.exe" --local-core')) = 0) then
      RegDeleteValue(HKCU, Key, 'VoxTower');
  end;
end;
