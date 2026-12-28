<img src="docs/icon.png" width="96" alt="Icône d'Épure">

# Épure

Application gratuite pour **macOS** et **Windows** qui range vos fichiers, montre ce qui occupe inutilement le disque et désinstalle les logiciels avec leurs restes.

- Rien n'est supprimé ni déplacé sans votre accord
- Aucune connexion à Internet : vos fichiers restent sur votre ordinateur
- Aucun processus en arrière-plan : fermer la fenêtre quitte l'app
- Entièrement en français

![L'accueil d'Épure sur Windows](docs/windows/accueil-clair.png)

## Installation

| | macOS | Windows |
|---|---|---|
| **Il faut** | macOS 13 ou plus récent, Apple Silicon ou Intel | Windows 10 (1809) ou 11, 64 bits |
| **Télécharger** | [Epure.dmg](https://github.com/aymericdrzs/Epure/raw/main/dist/Epure.dmg) | [Epure-installation.exe](https://github.com/aymericdrzs/Epure/releases/latest/download/Epure-installation.exe) |
| **Version** | version 1.0 | version 0.9 |
| **Guide complet** | [Épure pour macOS](docs/macos.md) | [Épure pour Windows](windows/README.md) |

### macOS

Le plus simple est de coller cette ligne dans le Terminal. Elle installe Épure dans Applications et l'ouvre ; la même ligne sert à la mettre à jour :

```bash
curl -fsSL https://raw.githubusercontent.com/aymericdrzs/Epure/main/install.command | zsh
```

Avec `Epure.dmg`, glissez Épure dans Applications. macOS bloque la première ouverture : allez dans Réglages Système > Confidentialité et sécurité, puis « Ouvrir quand même ».

### Windows

Ouvrez `Epure-installation.exe`, puis Épure depuis le menu Démarrer. Aucun mot de passe administrateur n'est demandé, et un nouvel installateur met l'app à jour en gardant vos profils. Pour essayer sans installer, prenez [Epure-portable.exe](https://github.com/aymericdrzs/Epure/releases/latest/download/Epure-portable.exe).

Si Windows affiche « Windows a protégé votre ordinateur », cliquez sur « Informations complémentaires », puis « Exécuter quand même ».

Ces avertissements viennent de ce que l'app n'est signée ni auprès d'Apple ni auprès de Microsoft. Pour la contrôler vous-même, voir [Vérifier l'app](#vérifier-lapp).

## Ce qu'elle fait

| | macOS | Windows |
|---|:-:|:-:|
| Ranger Téléchargements ou un autre dossier, avec aperçu et annulation | ✓ | ✓ |
| Profils de rangement modifiables | ✓ | ✓ |
| Analyser un disque et mettre ses doublons de côté | ✓ | ✓ |
| Nettoyer la corbeille et les caches | ✓ | ✓ |
| Désinstaller un logiciel et retirer ses restes | ✓ | ✓ |
| Épurer Téléchargements : archives déjà décompressées, installateurs en double… | ✓ | |
| Résidus de logiciels déjà désinstallés, sauvegardes d'iPhone, jeux Steam | ✓ | |
| Applications qui n'ont pas servi depuis 3 mois | ✓ | |

**Ranger.** Chaque fichier va dans un dossier selon son type, son nom et sa date. Vous voyez tout avant de valider, vous décochez ce qui doit rester, et le dernier rangement s'annule. Les deux versions suivent les mêmes règles.

**Analyser un disque.** Épure montre ce qu'il contient. Les doublons sont confirmés en comparant tout leur contenu, puis mis de côté sur le même disque, sans rien supprimer.

**Nettoyer et désinstaller.** C'est vous qui cochez. Mots de passe, documents et sauvegardes de jeu possibles sont laissés en place ou seulement signalés.

| Rangement | Doublons |
|---|---|
| ![Rangement, thème sombre](docs/windows/ranger-etudes-sombre.png) | ![Doublons](docs/windows/doublons-clair.png) |
| **Nettoyage** | **Désinstallation** |
| ![Nettoyage](docs/windows/nettoyer-clair.png) | ![Désinstallation](docs/windows/desinstaller-clair.png) |

*Images de la version Windows, avec des fichiers d'exemple.*

## Vérifier l'app

Tout le code est dans ce dépôt, en texte lisible. Les fichiers Windows sont fabriqués par GitHub à partir de ce code, et chaque version est publiée avec son code source et ses empreintes (`SHA256.txt`). Sur Mac, `./build.sh` recompile l'app depuis le code.

## Développement

| Dossier | Contenu |
|---|---|
| `src/`, `tests/` | version macOS : Swift, AppKit et C |
| `windows/` | version Windows : C#, .NET 10 et WPF |
| `partage/` | règles de rangement et exemples communs, vérifiés par les tests des deux versions |
| `docs/` | guides, images et notes de conception |

```bash
./build.sh test                            # macOS : teste sur de faux fichiers
dotnet run --project windows/Epure.Tests   # Windows : même chose
```

Le détail est dans le guide de chaque version : [macOS](docs/macos.md#développement), [Windows](windows/README.md#développement).
