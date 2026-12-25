<img src="docs/icon.png" width="96" alt="Icône d'Épure">

# Épure

Application macOS légère qui montre ce qui occupe inutilement le disque et aide à le supprimer.

- Vous lancez l'analyse, vous cochez, vous supprimez : rien n'est coché ni supprimé sans vous
- Native (AppKit et un scanner en C) : environ 45 Mo de RAM fenêtre ouverte, 0 % CPU au repos
- Aucun processus en arrière-plan : fermer la fenêtre quitte l'app
- Aucune connexion à Internet
- Apple Silicon et Intel, macOS 13 ou plus récent

## Installation

Collez cette ligne dans le Terminal. Elle télécharge Épure, l'installe dans Applications et l'ouvre :

```bash
curl -fsSL https://raw.githubusercontent.com/aymericdrzs/Epure/main/install.command | zsh
```

La même ligne sert à mettre à jour l'app.

Sans Terminal : téléchargez [Epure.dmg](https://github.com/aymericdrzs/Epure/raw/main/dist/Epure.dmg), ouvrez-le et glissez Épure dans Applications. L'app n'étant pas signée par un compte développeur Apple, macOS bloque alors la première ouverture : allez dans Réglages Système > Confidentialité et sécurité, puis « Ouvrir quand même ».

### Accès complet au disque

macOS masque la corbeille, les sauvegardes d'iPhone et d'autres dossiers. Pour les mesurer, activez Épure dans Réglages Système > Confidentialité et sécurité > Accès complet au disque, puis rouvrez l'app. Après une mise à jour, retirez Épure de cette liste et ajoutez-la à nouveau.

## Ce qu'elle trouve

| Catégorie | Suppression |
|---|---|
| Corbeille, caches, journaux | Sans risque, recréés au besoin |
| Résidus d'applications désinstallées | À vérifier |
| Sauvegardes d'iPhone et d'iPad | À vérifier |
| Jeux Steam, gros fichiers et dossiers | À vérifier |
| Données système et des apps installées | Affichées seulement |

Chaque suppression propose la corbeille ou la suppression définitive. Les résidus sont une estimation : ceux qui peuvent contenir des sauvegardes de jeu ne sont jamais cochés en masse.

## Développement

```bash
./build.sh        # compile build/Epure.app et dist/Epure.dmg
./build.sh test   # teste sur de faux fichiers
```

- `src/scanner.c` : parcours du disque
- `src/Engine.swift` : classement et suppression
- `src/App.swift` : interface
- `icon.swift` : dessin de l'icône
