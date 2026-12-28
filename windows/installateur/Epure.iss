; Installateur d'Épure pour Windows. Fabriqué par construire.ps1, qui fournit Version, Source et Sortie.
#define Id "{8D2B6E0C-3B0F-4C57-9E43-6A1F0C5D7E21}"

[Setup]
; L'identifiant ne change jamais : c'est lui qui fait d'une nouvelle version une mise à jour.
AppId={{#Id}
AppName=Épure
AppVersion={#Version}
AppVerName=Épure {#Version}
AppPublisher=aymericdrzs
AppPublisherURL=https://github.com/aymericdrzs/Epure
VersionInfoVersion={#Version}
; Pour ce compte seulement : aucun mot de passe administrateur.
PrivilegesRequired=lowest
DefaultDirName={localappdata}\Programs\Epure
DisableDirPage=yes
DisableProgramGroupPage=yes
DisableWelcomePage=no
MinVersion=10.0.17763
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
; Ferme Épure si elle est ouverte pendant une mise à jour.
CloseApplications=yes
RestartApplications=no
WizardStyle=modern
WizardImageFile=anneau-100.bmp,anneau-150.bmp,anneau-200.bmp
WizardSmallImageFile=petit-100.bmp,petit-150.bmp,petit-200.bmp
SetupIconFile=..\Epure.App\Epure.ico
UninstallDisplayIcon={app}\Epure.exe
UninstallDisplayName=Épure
Compression={#Compression}
SolidCompression=yes
LZMANumBlockThreads=4
OutputDir={#Sortie}
OutputBaseFilename=Epure-installation

[Languages]
Name: "fr"; MessagesFile: "compiler:Languages\French.isl"

[Messages]
fr.WelcomeLabel2=Épure range vos fichiers, libère de la place et désinstalle les logiciels.%n%nElle s’installe pour votre compte seulement. Vos profils et réglages sont gardés lors d’une mise à jour.

[Tasks]
Name: "bureau"; Description: "Ajouter un raccourci sur le Bureau"; Flags: unchecked

[Files]
Source: "{#Source}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs

[Icons]
Name: "{autoprograms}\Épure"; Filename: "{app}\Epure.exe"
Name: "{autodesktop}\Épure"; Filename: "{app}\Epure.exe"; Tasks: bureau

[Run]
Filename: "{app}\Epure.exe"; Description: "Ouvrir Épure"; Flags: nowait postinstall skipifsilent

[Code]
// Retrait : les profils restent, sauf demande. Seuls les fichiers d'Épure sont effacés, jamais un dossier entier.
procedure CurUninstallStepChanged(Step: TUninstallStep);
var
  Data: String;
  Erase: Boolean;
begin
  if Step <> usPostUninstall then exit;
  Data := ExpandConstant('{userappdata}\Épure');
  if not DirExists(Data) then exit;
  if UninstallSilent then
    Erase := ExpandConstant('{param:DONNEES|garder}') = 'effacer'
  else
    Erase := MsgBox('Effacer aussi vos profils de rangement et vos réglages ?' + #13#10#13#10 + 'Sans eux, le dernier rangement ne pourra plus être annulé.', mbConfirmation, MB_YESNO or MB_DEFBUTTON2) = IDYES;
  if not Erase then exit;
  DeleteFile(Data + '\profils.json');
  DeleteFile(Data + '\dernier-rangement.json');
  DeleteFile(Data + '\reglages.json');
  RemoveDir(Data);
end;
