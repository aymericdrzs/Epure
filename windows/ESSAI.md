Version d'essai d'Épure pour Windows 10 et 11 (64 bits). Deux fichiers au choix : `Epure-installation.exe` l’installe dans le menu Démarrer, `Epure-essai.exe` s’ouvre sans installation. Elle est testée sur les machines Windows de GitHub, et a été ouverte sur un seul vrai PC.

**Elle fait** : ranger Téléchargements ou un autre dossier, analyser un disque dur, mettre ses doublons de côté, nettoyer la corbeille, les caches et les fichiers temporaires, désinstaller un logiciel et retirer ses restes.
**Elle ne fait pas** : désinstaller les apps du Microsoft Store. Seuls « Nettoyer » et « Désinstaller » suppriment des fichiers, et seulement ce que vous choisissez.

## Lancer l'app

1. Pour l’installer : ouvrez `Epure-installation.exe`, puis Épure depuis le menu Démarrer. Aucun mot de passe administrateur n’est demandé. Pour une mise à jour, ouvrez simplement le nouvel installateur.
   Sans installation : copiez `Epure-essai.exe` sur le Bureau, au besoin avec une clé USB.
2. La première ouverture prend quelques secondes.
3. L'app n'est pas signée. Si Windows affiche « Windows a protégé votre ordinateur », cliquez sur « Informations complémentaires », puis « Exécuter quand même ». S'il ne propose pas ce choix, arrêtez-vous là : ne désactivez aucune protection.

## Essayer sans risque

1. Créez un dossier « Essai » sur le Bureau et copiez-y une vingtaine de fichiers variés.
2. Dans Épure : « Ranger un autre dossier », choisissez « Essai », regardez l'aperçu, puis rangez.
3. « Annuler le dernier rangement » : tout doit revenir comme avant.
4. Branchez un disque externe : « Disque dur », puis « Analyser ». L'analyse ne fait que lire.
5. « Nettoyer » : cochez une seule app, fermez-la, puis choisissez « Corbeille » pour pouvoir revenir en arrière.
6. « Désinstaller » : commencez par un logiciel dont vous n’avez plus besoin.
7. Passez à Téléchargements seulement si tout s’est bien passé.

L'annulation ne concerne que le dernier rangement, et seulement sur le PC où il a été fait.

## Vérifier l'app

- **Le code** : il est public en entier. `Epure-code-source.zip` contient exactement celui de cette version, en texte lisible.
- **Dans l'app** : rien n'est masqué ni brouillé. Le code d'Épure est aussi inclus dans l'app : un outil comme ILSpy l'ouvre et le compare.
- **La fabrication** : les deux fichiers sont fabriqués par GitHub à partir de ce code, avec `.github/workflows/windows.yml`. Le journal est public, dans l'onglet « Actions ».
- **L'empreinte** : `Get-FileHash Epure-installation.exe` dans PowerShell doit donner la valeur écrite dans `SHA256.txt`.
- **Un antivirus** analyse le fichier `.exe`, pas le code. Vous pouvez l'envoyer sur virustotal.com. Comme l'app n'est pas signée, une fausse alerte reste possible.

## Ce qu'il faut regarder

- Les textes et les boutons sont-ils nets et entiers, surtout si l'affichage est agrandi (125 %, 150 %) ?
- Le disque externe apparaît-il, et son analyse va-t-elle au bout ?
- Un message d'erreur s'affiche-t-il ? Prenez-le en photo.

## Effacer l'app du PC

Si vous l’avez installée : Paramètres de Windows > Applications > Épure > Désinstaller. Épure demande alors s’il faut aussi effacer vos profils.

Sans installation : supprimez `Epure-essai.exe`, puis ces deux dossiers (touches Windows + R pour coller l'adresse) :

- `%APPDATA%\Épure` : vos profils et le journal d'annulation
- `%TEMP%\.net\Epure-essai` : fichiers de travail
