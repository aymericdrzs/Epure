# Nettoyage, version Windows (étape 3)

**But** : libérer de la place sans risque, comme sur Mac.

## Comportement
- Accueil : une carte « Nettoyer ».
- Liste par catégorie avec tailles : corbeille, fichiers temporaires, caches des navigateurs et des apps, cache graphique, rapports d'erreur. Rien n'est coché d'avance.
- Confirmation : corbeille ou suppression définitive. Vider la corbeille est toujours définitif.
- Fichiers temporaires de moins de 7 jours et fichiers en cours d'utilisation : laissés en place.
- Mots de passe, cookies, historiques et favoris : jamais touchés.
- Un contrôle indépendant du classement refuse tout chemin hors des emplacements prévus, et tout lien.
- Fichiers de Windows demandant les droits administrateur : affichés seulement, avec un bouton vers les réglages de stockage.

## Hors de cette étape
Gros fichiers, jeux Steam, sauvegardes d'iPhone, restes d'apps désinstallées.

## Approches
1. **Liste d'emplacements connus dans le moteur (retenue)** : rapide, prévisible, testable sur de faux dossiers.
2. Parcours de tout le disque, comme sur Mac : plus lent, plus d'erreurs de classement.
3. Nettoyeur intégré de Windows : ignore la plupart des caches d'apps.

## Contraintes
Aucune dépendance. Tests uniquement sur de faux fichiers : ni la vraie corbeille ni les vrais caches n'y sont touchés.

## Précisions décidées à l'écriture
- `CacheStorage` (données hors ligne des sites, comme Notion) n'est pas proposé : ce n'est pas toujours du cache. Le Mac le propose.
- Tout ou rien par dossier de cache : si un seul de ses fichiers est ouvert, le dossier entier reste, avec le conseil de fermer l'app.
- La corbeille est vidée avant d'y envoyer le reste, pour ne pas supprimer ce qu'on vient d'y mettre.
