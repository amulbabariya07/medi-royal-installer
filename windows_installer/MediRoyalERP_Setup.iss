; Medi Royal ERP - Fast One-Shot Windows Installer (Inno Setup 6)
#define MyAppName "Medi Royal ERP"
#define MyAppVersion "19.0.1.0"
#define MyAppPublisher "Medi Royal"
#define MyAppExeName "MediRoyalERP.exe"

[Setup]
AppId={{8F2E4D91-6C3B-4E12-9D1F-4A28E1C8B901}
AppName={#MyAppName}
AppVersion={#MyAppVersion}
AppPublisher={#MyAppPublisher}
DefaultDirName=C:\MediRoyalERP
DisableDirPage=no
DefaultGroupName={#MyAppName}
OutputDir=Output
OutputBaseFilename=MediRoyalERP_Setup
Compression=zip/1
SolidCompression=no
WizardStyle=modern
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
PrivilegesRequired=admin
DisableProgramGroupPage=yes
UninstallDisplayName={#MyAppName}
UninstallDisplayIcon={app}\desktop_app\{#MyAppExeName}

[Types]
Name: "server"; Description: "Main Server + Desktop App (Primary PC - Clean Fresh Setup via Git + Portable Python/PostgreSQL)"
Name: "client"; Description: "Client Workstation Only (Office PC-2 / PC-3 connecting to Main Server over LAN)"

[Components]
Name: "desktop"; Description: "Medi Royal ERP Desktop Application"; Types: server client; Flags: fixed
Name: "server"; Description: "Fresh Odoo 19 Server, Portable Python 3.12, Libraries, PostgreSQL 16 & Auto-DB Setup"; Types: server

[Files]
; Tiny lightweight bundle (~15 MB total -> builds in 3 seconds!)
Source: "bundle\desktop_app\*"; DestDir: "{app}\desktop_app"; Components: desktop; Flags: ignoreversion recursesubdirs createallsubdirs
Source: "scripts\*"; DestDir: "{app}\scripts"; Components: desktop; Flags: ignoreversion recursesubdirs
Source: "requirements_win.txt"; DestDir: "{app}\scripts"; Components: server; Flags: ignoreversion
Source: "bundle\initial_db\*"; DestDir: "{app}\initial_db"; Components: server; Flags: ignoreversion recursesubdirs createallsubdirs skipifsourcedoesntexist

[Icons]
Name: "{autodesktop}\{#MyAppName}"; Filename: "{app}\desktop_app\{#MyAppExeName}"; WorkingDir: "{app}\desktop_app"
Name: "{group}\{#MyAppName}"; Filename: "{app}\desktop_app\{#MyAppExeName}"; WorkingDir: "{app}\desktop_app"
Name: "{group}\Re-run Server Fresh Setup"; Filename: "powershell.exe"; Parameters: "-NoProfile -ExecutionPolicy Bypass -File ""{app}\scripts\setup_one_shot.ps1"" -AppDir ""{app}"""; Components: server
Name: "{group}\Uninstall {#MyAppName}"; Filename: "{uninstallexe}"

[Run]
; Visible live console window showing every step & timing!
Filename: "powershell.exe"; Parameters: "-NoProfile -ExecutionPolicy Bypass -File ""{app}\scripts\setup_one_shot.ps1"" -AppDir ""{app}"" -LanMode ""{code:GetServerLanMode}"" -RepoToken ""{code:GetRepoToken}"""; Components: server; StatusMsg: "Running Medi Royal ERP Fresh Server Setup (watch progress window)..."; Flags: waituntilterminated
Filename: "powershell.exe"; Parameters: "-NoProfile -ExecutionPolicy Bypass -File ""{app}\scripts\install_client.ps1"" -AppDir ""{app}"" -ServerIp ""{code:GetServerIp}"" -ClientStaticIp ""{code:GetClientStaticIp}"""; Components: not server; StatusMsg: "Configuring Client LAN & Server connection..."; Flags: runhidden waituntilterminated
Filename: "{app}\desktop_app\{#MyAppExeName}"; Description: "{cm:LaunchProgram,{#StringChange(MyAppName, '&', '&&')}}"; Flags: nowait postinstall skipifsilent

[UninstallRun]
Filename: "powershell.exe"; Parameters: "-NoProfile -ExecutionPolicy Bypass -File ""{app}\scripts\uninstall_cleanup.ps1"" -AppDir ""{app}"""; RunOnceId: "MediRoyalUninstall"; Flags: waituntilterminated

[UninstallDelete]
Type: filesandordirs; Name: "{app}"
Type: dirifempty; Name: "{app}"

[Code]
var
  ServerLanPage: TInputOptionWizardPage;
  RepoTokenPage: TInputQueryWizardPage;
  ClientLanPage: TInputOptionWizardPage;
  ServerIpPage: TInputQueryWizardPage;

procedure InitializeWizard;
begin
  ServerLanPage := CreateInputOptionPage(
    wpSelectComponents,
    'Main Server Network Mode (LAN Setup)',
    'Select how Main PC connects with Child PCs (PC-2 / PC-3)',
    'Choose Dedicated LAN Mode if PCs are connected with LAN cable / switch (no manual IP setup needed).',
    True,
    False
  );
  ServerLanPage.Add('Dedicated Office LAN Mode (Recommended - Auto-set Fixed IP: 192.168.10.1)');
  ServerLanPage.Add('Existing Office Router / Wi-Fi Mode (Keep automatic IP)');
  ServerLanPage.SelectedValueIndex := 0;

  RepoTokenPage := CreateInputQueryPage(
    ServerLanPage.ID,
    'Medi Royal ERP Repository Access Token',
    'Enter your GitHub Read-Only Token for medi-royal-erp',
    'Generate a Fine-Grained Token on GitHub (medi-royal-erp -> Contents: Read-only). Token is used only once for cloning and is never saved on this PC.'
  );
  RepoTokenPage.Add('GitHub Access Token (github_pat_...):', True);
  RepoTokenPage.Values[0] := '';

  ClientLanPage := CreateInputOptionPage(
    wpSelectComponents,
    'Child PC Network Mode (LAN Setup)',
    'Select which PC this is (no manual IP settings needed)',
    'Choose Child PC 2 or Child PC 3 for Dedicated LAN cable, or choose Custom Router/Wi-Fi IP.',
    True,
    False
  );
  ClientLanPage.Add('Dedicated LAN - Child PC 2 (Auto IP: 192.168.10.2 -> Connects to 192.168.10.1)');
  ClientLanPage.Add('Dedicated LAN - Child PC 3 (Auto IP: 192.168.10.3 -> Connects to 192.168.10.1)');
  ClientLanPage.Add('Dedicated LAN - Child PC 4 (Auto IP: 192.168.10.4 -> Connects to 192.168.10.1)');
  ClientLanPage.Add('Office Router / Wi-Fi Mode (Enter Main Server IP manually)');
  ClientLanPage.SelectedValueIndex := 0;

  ServerIpPage := CreateInputQueryPage(
    ClientLanPage.ID,
    'Main Server Connection (Wi-Fi / Router)',
    'Enter the IP Address of the Main Server PC (PC-1)',
    'Example shown in Main PC "Child PC IP Info": 192.168.1.100'
  );
  ServerIpPage.Add('Main Server IP Address:', False);
  ServerIpPage.Values[0] := '192.168.1.100';
end;

function ShouldSkipPage(PageID: Integer): Boolean;
begin
  Result := False;
  if PageID = ServerLanPage.ID then
  begin
    Result := not WizardIsComponentSelected('server');
  end
  else if PageID = RepoTokenPage.ID then
  begin
    Result := not WizardIsComponentSelected('server');
  end
  else if PageID = ClientLanPage.ID then
  begin
    Result := WizardIsComponentSelected('server');
  end
  else if PageID = ServerIpPage.ID then
  begin
    Result := WizardIsComponentSelected('server') or (ClientLanPage.SelectedValueIndex <> 3);
  end;
end;

function NextButtonClick(CurPageID: Integer): Boolean;
begin
  Result := True;
  if (CurPageID = RepoTokenPage.ID) and (Trim(RepoTokenPage.Values[0]) = '') then
  begin
    if MsgBox('No GitHub Token entered. Private repo clone will fail unless medi-royal-erp is Public.' #13#10#13#10 'Continue without token?', mbConfirmation, MB_YESNO) = IDNO then
      Result := False;
  end;
end;

function GetServerLanMode(Param: String): String;
begin
  if ServerLanPage.SelectedValueIndex = 0 then
    Result := 'static'
  else
    Result := 'dhcp';
end;

function GetRepoToken(Param: String): String;
begin
  Result := Trim(RepoTokenPage.Values[0]);
end;

function GetClientStaticIp(Param: String): String;
begin
  case ClientLanPage.SelectedValueIndex of
    0: Result := '192.168.10.2';
    1: Result := '192.168.10.3';
    2: Result := '192.168.10.4';
  else
    Result := '';
  end;
end;

function GetServerIp(Param: String): String;
begin
  if ClientLanPage.SelectedValueIndex <> 3 then
    Result := '192.168.10.1'
  else
    Result := ServerIpPage.Values[0];
end;
