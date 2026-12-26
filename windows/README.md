# Épure pour Windows (en cours)

Pas encore d'application à installer : ce dossier contient le moteur, sans interface.

| Étape | État |
|---|---|
| 1. Rangement, profils, doublons | fait, testé sur les machines Windows de GitHub |
| 2. Interface | à faire |
| 3. Nettoyage des caches et fichiers temporaires | à faire |
| 4. Désinstallation des logiciels et de leurs restes | à faire |
| 5. Installateur | à faire |

- `Epure.Core` : le moteur (C#, .NET 10), sans dépendance
- `Epure.Tests` : les tests, sur des dossiers factices

```
dotnet run --project windows/Epure.Tests
```

## Même rangement que sur Mac

`partage/regles.json` contient les profils et les règles, tirés de la version Mac ; `partage/exemples.json`, 123 noms de fichiers et leur destination. Les tests des deux versions échouent si l'une s'en écarte. Après un changement de règles côté Mac :

```bash
EPURE_PARTAGE=1 ./build.sh test
```

Les profils enregistrés et le journal des doublons ont le même format sur les deux systèmes.
