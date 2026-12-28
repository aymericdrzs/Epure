<img src="docs/icon.png" width="96" alt="Icône d'Épure">

# Épure

Application macOS légère qui montre ce qui occupe inutilement le disque, aide à le supprimer et range Téléchargements.

- Vous lancez l'analyse, vous cochez, vous supprimez : rien n'est coché ni supprimé sans vous
- Native (AppKit et un scanner en C) : quelques dizaines de Mo de RAM fenêtre ouverte, 0 % CPU au repos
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

## Ranger Téléchargements

Le menu Rangement trie Téléchargements, ou un autre dossier, par type et par date d'ajout : typographies, films, fonds d'écran, memes, documents importants, etc.

- Des profils au choix, un pour Téléchargements et un pour les disques :
  - **Épure** : dossiers par type et mots-clés
  - **Études et création** : un disque complet et numéroté, de l'école aux loisirs en passant par le portfolio, les papiers, les photos et les ressources
  - **Bureautique : année, mois** et **année, mois, semaine** : les documents de bureau classés selon la date écrite dans leur nom, sinon leur dernière modification
  - **Copie d'un disque** : reprend l'arborescence d'un ou plusieurs disques sur trois niveaux, y range par nom et par type, et laisse en place ce qui n'y a pas sa place
- Un bouton pour créer d'avance tous les dossiers d'un profil sur un disque neuf
- Les profils restent sur votre Mac, dans `~/Library/Application Support/Épure/profils.json`
- Les cartes photo (DCIM, « Fournée »…) ne sont jamais déplacées
- Une arborescence modifiable : dossiers, sous-dossiers, types de fichiers et mots-clés, cherchés dans le nom et le site d'origine
- Un aperçu avant tout déplacement, où l'on décoche ce qui doit rester en place
- Rien n'est supprimé ni remplacé, et le dernier rangement peut être annulé
- Les dossiers sont déplacés entiers ; seul le premier niveau est trié
- En option, Téléchargements est rangé à chaque ouverture d'Épure, sans processus en arrière-plan

## Épurer Téléchargements

Le menu Rangement > Épurer Téléchargements repère ce qui n'a plus de raison d'y rester :

| Catégorie | Preuve | Coché d'avance |
|---|---|---|
| Déjà présents ailleurs sur le Mac | contenu comparé en entier | oui |
| Archives déjà décompressées | somme de contrôle de chaque fichier | oui |
| Installateurs et applications en double | nom ou identifiant de l'app | non |
| Téléchargements interrompus, fichiers et dossiers vides | extension et date | non |
| Fichiers venus du web, pas rouverts depuis 6 mois | dates de macOS | non |

Tout passe par la corbeille. Juste avant, Épure revérifie que l'autre exemplaire est toujours là. Les fichiers contenus dans un dossier ne sont jamais retirés un par un, pour ne pas casser un projet.

## Applications

Le menu Rangement > Toutes les applications liste chaque app installée, de la plus lourde à la plus légère, avec sa dernière ouverture et la taille de ses données. Celles qui n'ont pas servi depuis 3 mois sont en tête.

- Rien n'est coché d'avance, et tout passe par la corbeille
- Les apps Adobe, celles qui ont leur propre désinstalleur, qui demandent un mot de passe ou qui sont ouvertes n'ont pas de case à cocher : la marche à suivre est indiquée
- Les suites à désinstalleur (DaVinci Resolve…) comptent pour une seule ligne
- Les apps intégrées à macOS ne sont pas listées
- Les fichiers résiduels de l'app (réglages, caches, données, conteneurs, lancements automatiques) sont listés dans la confirmation et partent avec elle. Épure refait ensuite la recherche et dit ce qui reste
- Ce qu'une autre app utilise encore n'est jamais retiré ; ce qui demande un mot de passe et les dossiers personnels sont seulement signalés

## Analyser un disque dur

Le menu Rangement > Analyser un disque dur montre ce que contient un disque externe ou un dossier : types de fichiers, dossiers et fichiers les plus gros, noms de fichiers sensibles (mots de passe, codes de secours).

- Les doublons de plus de 1 Mo sont confirmés en comparant tout leur contenu, sur votre Mac
- Les copies sont mises de côté dans « _À vérifier/Doublons », sur le même disque ; rien n'est supprimé et tout peut être remis en place
- Les projets (Premiere, InDesign, After Effects…), les applications et les cartes photo (DCIM, « Fournée »…) ne sont jamais touchés

## Version Windows

En cours d'écriture : le rangement, les doublons, le nettoyage et la désinstallation fonctionnent. Un [fichier d'essai](https://github.com/aymericdrzs/Epure/releases) est disponible, avec ou sans installation ([mode d'emploi](windows/ESSAI.md)). Voir [windows](windows/README.md).

## Développement

```bash
./build.sh        # compile build.noindex/Epure.app et dist/Epure.dmg
./build.sh test   # teste sur de faux fichiers
```

- `src/scanner.c` : parcours du disque
- `src/Engine.swift` : classement et suppression
- `src/Sorter.swift` : tri et annulation
- `src/Profiles.swift` : profils de rangement
- `src/DiskScan.swift` : analyse de disque et doublons
- `src/Purge.swift` : épuration de Téléchargements
- `src/Apps.swift`, `src/Residues.swift` : inventaire des applications et de leurs résidus
- `src/App.swift`, `src/SorterWindow.swift`, `src/DiskWindow.swift`, `src/PurgeWindow.swift` : interface
- `icon.swift` : dessin de l'icône
