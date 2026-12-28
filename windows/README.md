# Épure pour Windows (en cours)

L'app s'ouvre et range déjà, mais elle n'a pas encore été essayée sur un vrai PC. Un [fichier d'essai](https://github.com/aymericdrzs/Epure/releases) est disponible, avec son [mode d'emploi](ESSAI.md).

| Accueil | Rangement | Doublons | Nettoyage |
|---|---|---|---|
| ![Accueil](../docs/windows/accueil-clair.png) | ![Rangement](../docs/windows/ranger-etudes-sombre.png) | ![Doublons](../docs/windows/doublons-clair.png) | ![Nettoyage](../docs/windows/nettoyer-clair.png) |

| Étape | État |
|---|---|
| 1. Rangement, profils, doublons | fait, testé sur les machines Windows de GitHub |
| 2. Interface : accueil, rangement, disque et doublons | fait, testée par clics sur GitHub |
| 3. Nettoyage : corbeille, caches et fichiers temporaires | fait, testé sur de faux fichiers |
| 4. Désinstallation des logiciels et de leurs restes | fait, testé avec de faux logiciels |
| 5. Installateur | fait, installé, mis à jour et retiré à chaque envoi |

- `Epure.Core` : le moteur (C#, .NET 10), sans dépendance
- `Epure.App` : l'app (WPF), une seule fenêtre, clair et sombre
- `Epure.Tests` : les tests du moteur, sur des dossiers factices
- `Epure.Rendus` : ouvre l'app, clique partout sur de faux fichiers, vérifie le disque et photographie chaque écran

```
dotnet run --project windows/Epure.App
dotnet run --project windows/Epure.Tests
dotnet run --project windows/Epure.Rendus -- rendus
dotnet publish windows/Epure.App -c Release -p:Essai=true -o essai   # le fichier unique
windows\installateur\construire.ps1                                   # Epure-installation.exe, avec Inno Setup 6
```

À chaque envoi, GitHub range les images de tous les écrans dans la branche `rendus-windows`, et essaie le fichier unique depuis une fausse clé USB. Un nom `essai-windows-2` posé sur un envoi (`git tag`) publie ce fichier, seulement si tout passe.

Google Drive, qui se présente comme un disque, n'est jamais proposé : y déplacer des fichiers changerait aussi le Drive en ligne.

## Nettoyage

`Cleaner.cs` ne regarde que des emplacements connus. Rien n’est coché d’avance, et chaque suppression passe par un contrôle séparé (`Allowed`).

- Fichiers temporaires : seulement ceux qui n’ont pas changé depuis 7 jours
- Un dossier de cache part en entier, ou reste en entier si l’app est ouverte
- Mots de passe, cookies, historique, favoris et données hors ligne des sites (`CacheStorage`) : jamais touchés
- Ce qui demande les droits administrateur est montré, avec un bouton vers les réglages de Windows

## Désinstallation

Épure ouvre le désinstalleur du logiciel (`Programs.cs`), attend qu’il disparaisse de la liste de Windows, puis cherche ses restes (`Leftovers.cs`).

- Les restes sont reconnus par leur nom exact ; ce qu’un autre logiciel installé peut utiliser n’est jamais proposé
- Rien n’est coché d’avance, et tout va à la corbeille
- Sauvegardes de jeu possibles, documents et dossiers hors du profil : seulement signalés
- Visual C++, .NET et les pilotes sont listés sans bouton
- Pas de date de dernière ouverture : Windows ne la tient pas toujours à jour

## Installateur

`installateur/Epure.iss` installe Épure pour le compte en cours, sans mot de passe administrateur. Son `AppId` ne doit jamais changer : une nouvelle version remplace alors l’ancienne. Au retrait, les profils restent, sauf si on demande de les effacer. `essai.ps1` vérifie tout cela.

## Même rangement que sur Mac

`partage/regles.json` contient les profils et les règles, tirés de la version Mac ; `partage/exemples.json`, 123 noms de fichiers et leur destination. Les tests des deux versions échouent si l'une s'en écarte. Après un changement de règles côté Mac :

```bash
EPURE_PARTAGE=1 ./build.sh test
```

Les profils enregistrés et le journal des doublons ont le même format sur les deux systèmes.
