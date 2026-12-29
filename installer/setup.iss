#define MyAppName "WSL2 Distro Manager"
#ifndef AppVersion
  #define AppVersion "0.0.0"
#endif
; Which build sits in payload\. The x64 installer stays "x64compatible" so it
; keeps installing on Arm64 machines under emulation exactly as before; the
; Arm64 installer is offered alongside it and is the one WinGet hands an Arm64
; PC. Both carry the same AppId, so either upgrades the other in place.
#ifndef TargetArch
  #define TargetArch "x64"
#endif
#if TargetArch == "arm64"
  #define ArchitectureIdentifiers "arm64"
  #define OutputName "wsl2-distro-manager-setup-arm64"
#elif TargetArch == "x64"
  #define ArchitectureIdentifiers "x64compatible"
  #define OutputName "wsl2-distro-manager-setup"
#else
  #error TargetArch must be "x64" or "arm64"
#endif

#include "CodeDependencies.iss"

[Setup]
AppId={{E4CB01D9-BD26-4D65-A2A7-7EAFD519B2A5}
AppName={#MyAppName}
AppVersion={#AppVersion}
AppPublisher=Bostrot
DefaultDirName={autopf}\WSL2 Distro Manager
DefaultGroupName={#MyAppName}
DisableProgramGroupPage=yes
LicenseFile=..\LICENSE
OutputDir=.
OutputBaseFilename={#OutputName}
Compression=lzma
SolidCompression=yes
ArchitecturesAllowed={#ArchitectureIdentifiers}
ArchitecturesInstallIn64BitMode={#ArchitectureIdentifiers}
PrivilegesRequired=admin
; Setup does not put replaced files back, so stopping halfway would leave a mix
; of two versions that no longer starts.
AllowCancelDuringInstall=no
WizardStyle=modern
UninstallDisplayIcon={app}\wsl2distromanager.exe

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "Create a desktop icon"; GroupDescription: "Additional icons:"; Flags: unchecked

[Files]
Source: "payload\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs
Source: "..\LICENSE"; DestDir: "{app}"; DestName: "LICENSE.txt"; Flags: ignoreversion

[Icons]
Name: "{autoprograms}\{#MyAppName}"; Filename: "{app}\wsl2distromanager.exe"
Name: "{autodesktop}\{#MyAppName}"; Filename: "{app}\wsl2distromanager.exe"; Tasks: desktopicon

[Registry]
; Written by the app itself when "Start WSL Manager with Windows" is on
; (lib/api/background/autostart.dart); only removed here, so an uninstall
; does not leave a login entry pointing at a deleted exe.
Root: HKCU; Subkey: "Software\Microsoft\Windows\CurrentVersion\Run"; ValueType: none; ValueName: "WSL Manager"; Flags: uninsdeletevalue dontcreatekey

[Run]
Filename: "{app}\wsl2distromanager.exe"; Description: "Launch {#MyAppName}"; Flags: nowait postinstall skipifsilent
; The app updates itself by starting this setup silently and quitting, so
; nothing is left running that could be restarted. runasoriginaluser: setup is
; elevated, the app must not be. See CanStartApp.
Filename: "{app}\wsl2distromanager.exe"; Flags: nowait runasoriginaluser skipifnotsilent; Check: CanStartApp

[Code]
var
  FilesInstalled: Boolean;
  UsualDir: String;

function HasParam(const Name: String): Boolean;
var
  I: Integer;
begin
  Result := False;
  for I := 1 to ParamCount do
    if CompareText(ParamStr(I), Name) = 0 then
      Result := True;
end;

{ Whether the app's own updater started this setup, as opposed to WinGet or an
  administrator installing silently, who did not ask for a window. Told by what
  every released updater does (lib/api/updater.dart, 2.8.3 included): it runs
  the setup from the wsl-manager-update folder it downloads to, with
  /SILENT /RESTARTAPPLICATIONS. }
function StartedByAppUpdate: Boolean;
begin
  Result := HasParam('/SILENT') and HasParam('/RESTARTAPPLICATIONS') and
    (Pos('\wsl-manager-update\', Lowercase(ExpandConstant('{srcexe}'))) > 0);
end;

function HasParamStarting(const Prefix: String): Boolean;
var
  I: Integer;
begin
  Result := False;
  for I := 1 to ParamCount do
    if CompareText(Copy(ParamStr(I), 1, Length(Prefix)), Prefix) = 0 then
      Result := True;
end;

{ Whether setup's command line has a parameter starting with Prefix, also one
  that ParamStr leaves out. }
function TailHasParamStarting(const Prefix: String): Boolean;
var
  I: Integer;
  Tail: String;
  Quoted, AtStart: Boolean;
begin
  Result := False;
  Tail := GetCmdTail;
  Quoted := False;
  AtStart := True;
  for I := 1 to Length(Tail) do begin
    if AtStart and
      (CompareText(Copy(Tail, I, Length(Prefix)), Prefix) = 0) then
      Result := True;
    if Tail[I] = '"' then
      Quoted := not Quoted;
    AtStart := (Tail[I] = ' ') and not Quoted;
  end;
end;

{ Whether Name is a parameter setup handed to itself: it is on the command
  line, but Inno Setup keeps its own ones out of ParamStr. }
function IsOwnParam(const Name: String): Boolean;
begin
  Result := TailHasParamStarting(Name) and not HasParamStarting(Name);
end;

{ Whether to start the app after an update: only as the person who started
  setup, and only where the app was, or goes by default. A setup that already
  had administrator rights when it was started cannot tell who that is, and
  runasoriginaluser would pass its rights on. One that had to ask for them
  hands itself the way back: /SPAWNWND, or /SPAWNSM in a coming Inno Setup. }
function CanStartApp: Boolean;
begin
  Result := StartedByAppUpdate and
    (IsOwnParam('/SPAWNWND=') or IsOwnParam('/SPAWNSM=')) and
    (CompareText(RemoveBackslashUnlessRoot(ExpandConstant('{app}')),
      RemoveBackslashUnlessRoot(UsualDir)) = 0);
end;

function InitializeSetup: Boolean;
begin
  { Read now: once installed, it is the folder of this run. }
  if not RegQueryStringValue(HKA,
    'Software\Microsoft\Windows\CurrentVersion\Uninstall\{E4CB01D9-BD26-4D65-A2A7-7EAFD519B2A5}_is1',
    'Inno Setup: App Path', UsualDir) then
    UsualDir := ExpandConstant('{autopf}\WSL2 Distro Manager');
  Dependency_AddVC2015To2022;
  Result := True;
end;

procedure CurStepChanged(CurStep: TSetupStep);
begin
  if CurStep = ssPostInstall then
    FilesInstalled := True;
end;

{ An update that failed before copying leaves the previous version in place.
  Bring that back; it says at its start that the update did not go through. }
procedure DeinitializeSetup;
var
  AppExe: String;
  ResultCode: Integer;
begin
  if FilesInstalled or not StartedByAppUpdate then
    Exit;
  try
    if not CanStartApp then
      Exit;
    AppExe := ExpandConstant('{app}\wsl2distromanager.exe');
    if FileExists(AppExe) then
      ExecAsOriginalUser(AppExe, '', '', SW_SHOWNORMAL, ewNoWait, ResultCode);
  except
    Log('The app could not be started again: ' + GetExceptionMessage);
  end;
end;
