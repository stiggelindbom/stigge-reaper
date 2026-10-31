; Installer för Stigge-verktyg för REAPER (Inno Setup 6)
; Byggs automatiskt av GitHub Actions: iscc /DVersion=0.1.0 installer\stigge.iss

#ifndef Version
  #define Version "0.0.0"
#endif
#define Namn "Stigge-verktyg för REAPER"

[Setup]
AppId={{6C1E2B7A-4E0B-4F5C-9C1D-5D7A1B2C3E4F}
AppName={#Namn}
AppVersion={#Version}
AppPublisher=Stig Lindbom
DefaultDirName={userappdata}\REAPER\Scripts\Stigge
DisableDirPage=yes
DisableProgramGroupPage=yes
PrivilegesRequired=lowest
OutputDir=..\dist
OutputBaseFilename=Stigge-verktyg-for-REAPER-{#Version}
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
UninstallDisplayName={#Namn}

[Languages]
#define SprakMapp AddBackslash(CompilerPath) + "Languages\"
#if FileExists(SprakMapp + "Swedish.isl")
Name: "sv"; MessagesFile: "compiler:Languages\Swedish.isl"
#else
Name: "en"; MessagesFile: "compiler:Default.isl"
#endif

[Files]
Source: "..\scripts\*.lua"; DestDir: "{app}"; Flags: ignoreversion
Source: "..\www\telepromter.html"; DestDir: "{userappdata}\REAPER\reaper_www_root"; Flags: ignoreversion

[InstallDelete]
Type: files; Name: "{app}\Stigge_Nytt_syntspar_Vital.lua"

[UninstallDelete]
Type: files; Name: "{userappdata}\REAPER\reaper_www_root\telepromter.html"

[Messages]
FinishedLabel=Klart! Starta om REAPER. Verktygen hittar du i Actions-listan (tryck ? i REAPER) – sök på "Stigge".

[Code]
const
  StartRad = 'local f = reaper.GetResourcePath() .. "/Scripts/Stigge/stigge_registrera.lua"; if reaper.file_exists(f) then dofile(f) end -- Stigge-verktyg';

function InitializeSetup(): Boolean;
begin
  Result := True;
  if not DirExists(ExpandConstant('{userappdata}\REAPER')) then
    Result := MsgBox('Hittade ingen REAPER-mapp (%APPDATA%\REAPER).' + #13#10 +
      'Har du startat REAPER minst en gång på den här datorn?' + #13#10#13#10 +
      'Installera ändå?', mbConfirmation, MB_YESNO) = IDYES;
end;

procedure CurStepChanged(CurStep: TSetupStep);
var
  Fil: String;
  Innehall: AnsiString;
begin
  if CurStep = ssPostInstall then
  begin
    Fil := ExpandConstant('{userappdata}\REAPER\Scripts\__startup.lua');
    Innehall := '';
    if FileExists(Fil) then LoadStringFromFile(Fil, Innehall);
    if Pos('stigge_registrera.lua', String(Innehall)) = 0 then
      SaveStringToFile(Fil, #13#10 + StartRad + #13#10, True);
  end;
end;
