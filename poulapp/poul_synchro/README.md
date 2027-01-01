# Synchro commune des applis Poulp

Un seul moteur pour toutes les applis. `lib/account.dart` : le compte PoulApp.

## Le principe

- **Des espaces.** « Perso » relie tes appareils. « Famille » relie ceux des membres invités. Chaque espace a sa propre clé.
- **Tout est chiffré sur l'appareil** (AES-256-GCM). Le cloud ne garde que des fichiers illisibles.
- **Chaque appareil n'écrit que ses propres fichiers**, numérotés et jamais modifiés. Deux appareils ne peuvent donc pas s'écraser, quel que soit le cloud.
- **On entre dans la famille par une invitation**, à montrer en QR code. Elle contient la clé : elle est aussi secrète qu'un mot de passe.
- **La phrase secrète** protège la clé de l'espace perso pour un nouvel appareil.

## Quand deux personnes changent la même chose

| Situation | Résultat |
|---|---|
| L'un coche, l'autre change la quantité | Les deux sont gardés |
| Deux noms différents pour le même article | Le dernier écrit gagne partout |
| Deux ajouts au stock en même temps | Ils s'additionnent |
| L'un supprime, l'autre modifie ensuite | L'article revient |
| Supprimé puis recréé | Il repart sans ancienne coche ni ancien stock |

## Où ranger les fichiers

- `FolderStore` : un dossier, par exemple celui de kDrive sur l'ordinateur.
- `WebDavStore` : Koofr, Nextcloud ou un serveur à la maison. Essayé seulement avec un mini-serveur de test.
- `EurobaseStore` (`lib/eurobase.dart`) : le serveur commun, à Paris, avec comptes et mise à jour en direct.

## Le serveur commun Eurobase

1. Dans la console Eurobase, Database > SQL : coller `eurobase/1-tables.sql` et l'exécuter. Tout passe, ou rien n'est créé.
2. Lancer `dart run bin/essai_eurobase.dart` et coller la clé **publique** (`eb_pk_…`), qui se trouve dans Settings > API Keys. La clé secrète ne sert jamais ici, et le programme la refuse.

L'essai crée trois comptes en `@example.com`, un espace « Essai » avec de fausses courses, puis efface l'espace. La clé publique et les mots de passe de ces comptes de test restent dans `eurobase/.essai.json`.

- **Qui voit quoi** : les règles sont dans la base elle-même. Un membre lit les fichiers de ses espaces et n'écrit qu'en son nom. Seule la personne qui a créé l'espace invite ou retire.
- **Invitation** : valable un jour. Le serveur n'en connaît que l'empreinte.
- **En direct** : Eurobase ne prévient que le propriétaire d'une ligne. Chaque membre a donc une « sonnette » que les autres font sonner.
- **Ce que le serveur sait quand même** : les adresses des comptes, qui partage avec qui, les dates et la taille des fichiers.
- `eurobase/2-tout-enlever.sql` efface les tables de la synchro, sans retour possible.

## Inviter quelqu'un

Les inscriptions d'Eurobase restent coupées (Auth > Settings > « Allow new signups »). Un code d'invitation ouvre un seul compte, une seule fois, pendant sept jours. Seule la personne inscrite dans `poul_gardiens` en crée, depuis « Mon compte ».

À coller une fois dans la console, dans cet ordre :

1. Database > SQL : tout `eurobase/4-invitations.sql`, en remplaçant `TON-ADRESSE`, tout en haut, par l'adresse du compte PoulApp qui invitera. Sans compte à cette adresse, rien ne change. Recollé avec une autre adresse, il change qui invite.
2. Functions > New Function, nom `inscription` : remplacer le contenu par `eurobase/inscription.js`, **décocher « Require JWT »**, puis « Save & Deploy ».

- **Ce qui se passe** : l'appli envoie le code, l'adresse et le mot de passe déjà dérivé à la fonction `inscription`, qui appelle `poul_inscrire`. Le code est pris et la ligne du compte créée ensemble, ou rien. L'appli se connecte ensuite normalement.
- **Le serveur ne garde que l'empreinte des codes.** Le texte d'un code en attente est dans l'espace perso chiffré de celui qui l'a créé.
- **Réponse perdue en route** : recommencer avec le même code et le même mot de passe termine l'inscription.
- **Point fragile** : `poul_inscrire` écrit dans la table `users` d'Eurobase, avec un mot de passe haché comme lui (bcrypt, 12 tours). Si Eurobase change cette table, les invitations s'arrêtent ; les comptes existants n'y perdent rien.
- **Revenir en arrière** : supprimer la fonction `inscription` suffit, plus personne ne peut s'inscrire.
- **Essais** : `node outils/essai-sql.mjs` joue les vrais textes sur un PostgreSQL embarqué, avec les rôles et les droits d'Eurobase recopiés de son code public.

## La copie quotidienne vers kDrive

`dart run bin/installer_sauvegarde.dart` crée le compte de sauvegarde, fait coller son accès dans Eurobase, essaie une perte totale suivie d'une restauration (fausses données), puis installe la copie de chaque jour. Peut être relancé.

- **Où** : `kDrive/Backups/PoulApp`. Son `LISEZ-MOI.txt` donne la date de la dernière copie réussie.
- **Quoi** : les fichiers chiffrés de tous les espaces. Le compte utilisé peut les lire, mais ni les ouvrir, ni les changer, ni les effacer.
- **Seul le nouveau est téléchargé.** Une relecture complète a lieu chaque semaine et répare un fichier abîmé.
- **Retour en arrière** : chaque jour du dernier mois, puis chaque mois de la dernière année.
- **Alertes sur l'ordinateur** : trois jours sans copie, un espace disparu, ou un fichier changé sur le serveur.
- **Sans la clé de l'espace, la copie est illisible.** Les applis devront faire noter une clé de secours.
- **Restaurer** : `BackupFolder.recover` rend le contenu sous une nouvelle clé, à remettre en ligne avec `EurobaseSpaces.create`. Aucun écran pour l'instant.
- **Installé** : `~/.local/bin/poul-sauvegarde`, `~/.config/poul-sauvegarde/compte.json` et `poul-sauvegarde.timer`. Journal : `journalctl --user -u poul-sauvegarde`.

## Limites connues

- En direct avec Eurobase ; par passages réguliers avec un dossier ou WebDAV.
- Les tests d'ici utilisent une imitation d'Eurobase. L'essai sur le vrai projet a réussi le 30 décembre 2026 (un ajout arrive chez les autres en 1,1 à 1,2 s) : le relancer après tout changement des règles.
- La sauvegarde et la restauration ont réussi sur le vrai projet le 30 décembre 2026.
- Pas encore essayé sur Android.
- Sans phrase secrète ni invitation gardée, les données en ligne sont perdues.
- Quand un membre part, il faut créer une nouvelle clé (`renewed`) et réinviter les autres. Il garde ce qu'il avait déjà reçu.
- Après la restauration d'une vieille sauvegarde, un ajout au stock pas encore envoyé peut compter deux fois.
- Les pièces jointes et les photos ne sont pas encore prévues.
- Le chiffrement s'appuie sur une bibliothèque connue (pointycastle), mais l'ensemble n'a pas été relu par un spécialiste.

## Commandes

Les tests : `dart test`. La démo : `./demo/construire.sh`, qui fabrique `demo/essai-synchro.html`.
La version web des tests : `NODE_OPTIONS="--require $PWD/test/node_random.cjs" dart test -p node test/replica_test.dart`.
