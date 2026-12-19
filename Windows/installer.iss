[Setup]
AppId=Kivdra.TrikiDial
AppName=Triki Dial
AppVersion={#DialVersion}
AppPublisher=Kivdra
AppPublisherURL=https://triki.kivdra.com/
DefaultDirName={localappdata}\Programs\Triki Dial
DisableProgramGroupPage=yes
PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
OutputDir=..\dist
OutputBaseFilename=Triki-Dial-Windows-x64-Setup
SetupIconFile=Triki.ico
UninstallDisplayIcon={app}\TrikiDial.exe
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
CloseApplications=yes

[Languages]
Name: "polish"; MessagesFile: "compiler:Languages\Polish.isl"

[Files]
Source: "..\.build\portable\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{userprograms}\Triki Dial"; Filename: "{app}\TrikiDial.exe"

[Registry]
Root: HKCU; Subkey: "Software\Microsoft\Windows\CurrentVersion\Run"; ValueName: "Triki Dial"; Flags: uninsdeletevalue dontcreatekey

[Run]
Filename: "{app}\TrikiDial.exe"; Description: "Uruchom Triki Dial"; Flags: nowait postinstall skipifsilent
