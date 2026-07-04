; Instalador Windows do Mugetsu (Inno Setup). Compilado pelo build.ps1:
;   iscc /DAppVersion=x.y.z installer.iss
; Empacota a pasta dist\Mugetsu-win (Mugetsu.exe + DLLs) e, se existir,
; a dist\game-assets (para instalador offline completo).

#ifndef AppVersion
  #define AppVersion "0.0.0"
#endif

[Setup]
AppName=Mugetsu
AppVersion={#AppVersion}
AppPublisher=Mugetsu
DefaultDirName={autopf}\Mugetsu
DefaultGroupName=Mugetsu
DisableProgramGroupPage=yes
OutputDir=..\..\dist
OutputBaseFilename=Mugetsu-Setup-{#AppVersion}
Compression=lzma2/max
SolidCompression=yes
ArchitecturesInstallIn64BitMode=x64compatible

[Files]
Source: "..\..\dist\Mugetsu-win\*"; DestDir: "{app}"; Flags: recursesubdirs
; assets offline (opcional — comente se for distribuir via launcher/CDN)
Source: "..\..\dist\game-assets\*"; DestDir: "{app}\game-assets"; Flags: recursesubdirs skipifsourcedoesntexist

[Icons]
Name: "{group}\Mugetsu"; Filename: "{app}\Mugetsu.exe"
Name: "{autodesktop}\Mugetsu"; Filename: "{app}\Mugetsu.exe"

[Run]
Filename: "{app}\Mugetsu.exe"; Description: "Jogar Mugetsu"; Flags: nowait postinstall skipifsilent
