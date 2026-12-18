; Inno Setup script for the Windows installer. Built by
; .github/workflows/release.yml:  iscc /DAppVersion=1.0.42 installer\kellerkind.iss
;
; Installs per user (no admin prompt) into %LOCALAPPDATA%\Programs\Kellerkind.
; The in-app updater runs this installer with /SILENT; it then closes the
; running app, replaces the files and starts Kellerkind again.

#ifndef AppVersion
  #define AppVersion "0.0.0"
#endif

[Setup]
; Never change the AppId, otherwise updates install side by side.
AppId={{C51CE011-6C75-4733-B340-4F34F66AF40B}
AppName=Kellerkind
AppVersion={#AppVersion}
AppVerName=Kellerkind {#AppVersion}
AppPublisher=Kellerkind
AppPublisherURL=https://github.com/wunderimdunkeln/kellerkind
DefaultDirName={localappdata}\Programs\Kellerkind
DisableDirPage=yes
DisableProgramGroupPage=yes
DisableReadyPage=yes
PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
OutputDir=..\build\installer
OutputBaseFilename=kellerkind-setup-{#AppVersion}
SetupIconFile=..\windows\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\kellerkind.exe
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
CloseApplications=force
RestartApplications=no

[Languages]
Name: "german"; MessagesFile: "compiler:Languages\German.isl"

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"

[InstallDelete]
; Drop assets of the previous version so nothing stale survives an update.
Type: filesandordirs; Name: "{app}\data"

[Files]
Source: "..\build\windows\x64\runner\Release\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{autoprograms}\Kellerkind"; Filename: "{app}\kellerkind.exe"
Name: "{autodesktop}\Kellerkind"; Filename: "{app}\kellerkind.exe"; Tasks: desktopicon

[Run]
; Without skipifsilent this also runs after a silent update, so the app
; comes back by itself.
Filename: "{app}\kellerkind.exe"; Description: "{cm:LaunchProgram,Kellerkind}"; Flags: nowait postinstall
