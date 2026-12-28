# Plan : nettoyage Windows

**But** : l'écran « Nettoyer ». **Conception** : `docs/superpowers/specs/2026-12-28-nettoyage-windows-design.md`.
**Contraintes** : .NET 10, aucune dépendance, tests sur de faux dossiers et une fausse corbeille.

- [x] 1. Moteur : `Epure.Core/Cleaner.cs` (`Cleaner.Scan`, `Cleaner.Clean`, `Allowed`), `Epure.Core/Bin.cs` (`IBin`, corbeille de Windows), tests `Epure.Tests/Cleaning.cs`.
- [x] 2. Interface : `Epure.App/CleanPage.xaml(.cs)`, carte d'accueil, `Env.Cleaner` et `Env.OpenStorage`, parcours dans `Epure.Rendus/Program.cs`.
- [x] 3. Textes : README, `windows/README.md`, `ESSAI.md`, message d'erreur imprévue (« Aucun fichier n'a été supprimé » n'est plus toujours vrai).

**Cas à couvrir** : app ouverte ; lien vers un dossier personnel ; vieux dossier avec un fichier récent ; archive extraite aujourd'hui avec de vieilles dates ; corbeille et caches cochés ensemble ; fichier en lecture seule.
