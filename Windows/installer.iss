#ifdef LabBuild
#define ProductName "Triki Dial Lab"
#define ProductId "Kivdra.TrikiDial.Lab"
#define SetupName "Triki-Dial-Lab-Windows-x64-Setup"
#else
#define ProductName "Triki Dial"
#define ProductId "Kivdra.TrikiDial"
#define SetupName "Triki-Dial-Windows-x64-Setup"
#endif

[Setup]
AppId={#ProductId}
AppName={#ProductName}
AppVersion={#DialVersion}
AppPublisher=Kivdra
AppPublisherURL=https://triki.kivdra.com/
DefaultDirName={localappdata}\Programs\{#ProductName}
DisableProgramGroupPage=yes
PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
OutputDir=..\dist
OutputBaseFilename={#SetupName}
SetupIconFile=Triki.ico
UninstallDisplayIcon={app}\TrikiDial.exe
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
CloseApplications=yes

[Files]
Source: "..\.build\portable\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

#ifdef LabBuild
Source: "..\VERSION"; DestDir: "{app}"; DestName: "Triki.Lab"; Flags: ignoreversion
#endif

[Icons]
Name: "{userprograms}\{#ProductName}"; Filename: "{app}\TrikiDial.exe"

[Registry]
Root: HKCU; Subkey: "Software\Microsoft\Windows\CurrentVersion\Run"; ValueName: "{#ProductName}"; Flags: uninsdeletevalue dontcreatekey

[Run]
Filename: "{app}\TrikiDial.exe"; Description: "Launch {#ProductName}"; Flags: nowait postinstall skipifsilent
