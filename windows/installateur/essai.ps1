# Installe, met à jour et retire Épure pour de vrai, puis vérifie qu'il ne reste rien et que les profils sont intacts.
#   essai.ps1 -Ancien ancienne-version.exe -Nouveau Epure-installation.exe
param([Parameter(Mandatory)][string]$Ancien, [Parameter(Mandatory)][string]$Nouveau)
$ErrorActionPreference = 'Stop'; $script:ratés = 0
function Test-That([bool]$ok, [string]$quoi) {
    Write-Output ($(if ($ok) { 'ok    ' } else { 'ÉCHEC ' }) + $quoi)
    if (-not $ok) { $script:ratés++; if ($env:GITHUB_ACTIONS) { Write-Output "::error title=Installateur::$quoi" } }
}
$cle = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\{8D2B6E0C-3B0F-4C57-9E43-6A1F0C5D7E21}_is1'
$dossier = "$env:LOCALAPPDATA\Programs\Epure"; $app = "$dossier\Epure.exe"; $donnees = "$env:APPDATA\Épure"
$menu = "$([Environment]::GetFolderPath('Programs'))\Épure.lnk"; $bureau = "$([Environment]::GetFolderPath('Desktop'))\Épure.lnk"
if ((Test-Path $cle) -or (Test-Path $dossier)) { throw "Épure est déjà installée ici : l'essai la retirerait." }
if ($env:GITHUB_ACTIONS) { New-Item -ItemType Directory -Force $donnees | Out-Null; Set-Content "$donnees\profils.json" '{}' }
function Get-Data { if (Test-Path $donnees) { (Get-ChildItem $donnees -File | Sort-Object Name | ForEach-Object { "$($_.Name) $((Get-FileHash $_.FullName).Hash)" }) -join '|' } else { '' } }
function Invoke-Setup([string]$exe, [string[]]$options) { (Start-Process $exe (@('/VERYSILENT', '/SUPPRESSMSGBOXES', '/NORESTART') + $options) -Wait -PassThru).ExitCode }
$avant = Get-Data

Test-That ((Invoke-Setup $Ancien @()) -eq 0) 'installation sans mot de passe administrateur'
Test-That ((Test-Path $app) -and (Test-Path $menu) -and -not (Test-Path $bureau)) 'app et menu Démarrer, pas de raccourci sur le Bureau sans demande'
$v1 = (Get-ItemProperty $cle).DisplayVersion

$p = Start-Process $app -PassThru
for ($i = 0; $i -lt 60 -and $p.MainWindowHandle -eq 0 -and -not $p.HasExited; $i++) { Start-Sleep -Milliseconds 250; $p.Refresh() }
Test-That ($p.MainWindowHandle -ne 0) "l'app installée s'ouvre"
Test-That ((Invoke-Setup $Nouveau @('/TASKS=bureau')) -eq 0) "mise à jour pendant que l'app est ouverte"
Test-That ($p.WaitForExit(5000)) "l'app ouverte a été fermée"
$e = Get-ItemProperty $cle
Test-That ($e.DisplayVersion -ne $v1 -and $e.DisplayName -eq 'Épure' -and (Test-Path $bureau)) "une seule Épure, passée de $v1 à $($e.DisplayVersion)"
Test-That ((Get-Data) -eq $avant) 'profils et réglages gardés après la mise à jour'

$unins = $e.UninstallString.Trim('"')
function Wait-Gone { for ($i = 0; $i -lt 60 -and ((Test-Path $dossier) -or (Test-Path $cle)); $i++) { Start-Sleep -Milliseconds 250 } }
[void](Invoke-Setup $unins @()); Wait-Gone
Test-That (-not (Test-Path $dossier) -and -not (Test-Path $cle) -and -not (Test-Path $menu) -and -not (Test-Path $bureau)) 'retrait : plus aucun fichier, raccourci ni déclaration'
Test-That ((Get-Data) -eq $avant) 'profils gardés après le retrait'

# Effacement des données : seulement sur les machines jetables
if ($env:GITHUB_ACTIONS) {
    Set-Content "$donnees\à moi.txt" 'x'; [void](Invoke-Setup $Nouveau @()); [void](Invoke-Setup $unins @('/DONNEES=effacer')); Wait-Gone; Start-Sleep 1
    Test-That (-not (Test-Path "$donnees\profils.json") -and (Test-Path "$donnees\à moi.txt")) "données effacées sur demande, le reste gardé"
}
if ($script:ratés) { Write-Output "$($script:ratés) échec(s)"; exit 1 }
Write-Output "TOUT PASSE, installateur de $([math]::Round((Get-Item $Nouveau).Length / 1MB)) Mo"
