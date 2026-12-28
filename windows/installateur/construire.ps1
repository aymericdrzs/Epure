# Fabrique Epure-installation.exe. Nécessite le SDK .NET 10 et Inno Setup 6.
#   windows\installateur\construire.ps1 [-Sortie dossier] [-Version 1.2.3] [-Rapide]
param([string]$Sortie = "$PSScriptRoot\..\bin\installateur", [string]$Version, [switch]$Rapide, [switch]$SansCompiler)
$ErrorActionPreference = 'Stop'
$projet = "$PSScriptRoot\..\Epure.App"; $source = "$PSScriptRoot\..\bin\installe"
if (-not $Version) { $Version = ([xml](Get-Content "$projet\Epure.App.csproj" -Raw -Encoding UTF8)).SelectSingleNode('//Version').InnerText }
$iscc = @("$env:LOCALAPPDATA\Programs\Inno Setup 6\ISCC.exe", "${env:ProgramFiles(x86)}\Inno Setup 6\ISCC.exe", "$env:ProgramFiles\Inno Setup 6\ISCC.exe") | Where-Object { Test-Path $_ } | Select-Object -First 1
if (-not $iscc) { throw 'Inno Setup 6 est introuvable : winget install JRSoftware.InnoSetup' }
if (-not $SansCompiler) {
    if (Test-Path $source) { Remove-Item -Recurse -Force $source }      # rien de l'ancienne version ne doit rester
    dotnet publish $projet -c Release -r win-x64 --self-contained -p:DebugType=none -o $source -v q --nologo
    if ($LASTEXITCODE) { throw 'La compilation a échoué' }
}
New-Item -ItemType Directory -Force $Sortie | Out-Null
$compression = if ($Rapide) { 'lzma2/fast' } else { 'lzma2/max' }
& $iscc /Qp "/DVersion=$Version" "/DSource=$((Resolve-Path $source).Path)" "/DSortie=$((Resolve-Path $Sortie).Path)" "/DCompression=$compression" "$PSScriptRoot\Epure.iss"
if ($LASTEXITCODE) { throw "La fabrication de l'installateur a échoué" }
