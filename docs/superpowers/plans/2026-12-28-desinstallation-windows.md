# Plan : désinstallation Windows

**Conception** : `docs/superpowers/specs/2026-12-28-desinstallation-windows-design.md`. .NET 10, aucune dépendance.

- [x] 1. Moteur : `Epure.Core/Programs.cs` (lecture, classement, commande), `Epure.Core/Leftovers.cs` (`Find`, `Remove`, `Allowed`), tests `Epure.Tests/Uninstalling.cs`.
- [x] 2. Interface : `Epure.App/RemovePage.xaml(.cs)`, bouton par ligne, carte d'accueil, parcours dans `Epure.Rendus`.
- [x] 3. README, `ESSAI.md`.

**Cas à couvrir** : désinstallation annulée ; éditeur partagé ; nom trop vague ; lien ; app encore ouverte ; logiciel réinstallé avant le retrait des restes ; chemin sans guillemets ; MSI en mode « modifier ».
