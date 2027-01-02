# PoulPoints 🐙

Gestionnaire de tâches libre de la gamme PoulApp, développé en Flutter.

## Plateformes

Android et Linux/Bazzite KDE sont testés. Windows, Web et notifications Web restent en attente. Le cloud est facultatif ; les tâches restent utilisables hors ligne. Le serveur PoulApp actuel est privé, pour un petit cercle.

## Fonctionnalités

Tâches et sous-tâches, catégories, priorités, échéances datées et horaires, lieux, notes, étiquettes, recherche, récurrences personnalisées, rappels multiples et report. Widgets Android et KDE : toucher le titre ouvre la tâche ; cocher la case la termine sans ouvrir la fenêtre. Synchronisation en arrière-plan. Résolution manuelle des conflits cloud. Calendrier français, lundi ou dimanche au choix ; thèmes clair et sombre.

La suppression d’une catégorie transfère ses tâches. Les exceptions de récurrence concernent l’occurrence courante. La résolution d’un conflit choisit une version complète de la tâche.

## Version 0.14.1

Sur Android, la petite icône des notifications est le poulpe de PoulPoints, à la place d’une simple coche. Rien d’autre ne change. Application Android : versionCode 40.

## Version 0.14.0

Les jours où une tâche a été faite sont gardés : dans PoulPlan, elle reste dans l’agenda, barrée et transparente, au lieu de disparaître. Créer un compte se fait avec un code d’invitation. Quand le téléphone bloque une installation, l’appli dit pourquoi et quoi faire. Application Android : versionCode 39.

## Version 0.13.2

Sur PC, le logo s’affiche dans la barre des tâches : l’installateur laissait le bureau suivre un vieil index des icônes. Rien d’autre ne change. Application Android : versionCode 38

## Version 0.13.1

Sur PC, « Continuer avec le compte de… » reprend le compte déjà ouvert dans une autre appli de la famille, comme sur Android : l’appli demande l’accord en montrant l’adresse du compte. Rien d’autre ne change. Application Android : versionCode 37.

## Version 0.13.0

Une catégorie peut contenir des sous-catégories, sur un seul niveau : bouton + à côté d’elle, ou « Dans » quand on la modifie. Ouvrir une catégorie montre aussi les tâches de ses sous-catégories. Avec un compte PoulApp, elles sont les mêmes que dans PoulPlan 1.9.0 et PoulPicto 0.2.0. Un nom reste unique dans toute la liste. Supprimer une catégorie principale laisse ses sous-catégories, qui deviennent principales. Un appareil resté en 0.12 les voit à plat et ne les défait pas. La page « La famille Poulp » est maintenant la même dans toutes les applis. Application Android : versionCode 36.

## Version 0.12.1

PoulPicto, l’appli de notes, s’installe depuis « La famille Poulp ». Rien d’autre ne change pour les tâches. Application Android : versionCode 35.

## Version 0.12.0

Les projets s’appellent maintenant des catégories et, avec un compte PoulApp, ce sont les mêmes que dans PoulPlan 1.8.0 : créer, renommer, colorer ou supprimer une catégorie dans une appli le fait dans l’autre, sur tous les appareils. À la première rencontre, deux catégories du même nom n’en font qu’une (majuscules et espaces ne comptent pas) ; une couleur choisie l’emporte sur une couleur d’origine. Ensuite, le dernier changement synchronisé reste, sans rien demander. Une catégorie supprimée dans PoulPlan laisse ses tâches : elles passent dans « Personnel », ou à défaut dans la première. Une catégorie peut se renommer (bouton palette) ; les widgets réglés sur elle suivent. « Automatique » disparaît : la couleur tirée du nom est déjà cochée parmi les autres. Sans compte, tout reste sur l’appareil. Un appareil encore en 0.11.0 continue de fonctionner et ses changements arrivent dans PoulPlan par les autres. Application Android : versionCode 34.

## Version 0.11.0

La couleur de chaque projet se choisit : palette à côté de son nom dans « Projets », ou dès la création. « Automatique » rend la couleur tirée du nom. Les tâches du projet et les widgets Android et KDE la prennent aussi. Avec un compte PoulApp, elle suit sur les autres appareils, chiffrée comme le reste ; si deux appareils la changent, la dernière synchronisée reste, sans rien demander. Un appareil encore en 0.10.0 ne la voit pas et ne la perd pas. Le cloud Supabase ne la transporte pas. Application Android : versionCode 33.

## Version 0.10.0

« La famille Poulp » (toucher le poulpe) installe et met à jour les autres applis PoulApp. Avec un compte PoulApp, les nouvelles versions sont proposées à l’ouverture, au plus toutes les six heures ; « Plus tard » les met de côté une semaine. Le fichier vient de GitHub ; son empreinte et sa signature sont contrôlées, puis Android demande une confirmation. Sans compte, rien n’est demandé à GitHub tant que cet écran n’est pas ouvert. Application Android : versionCode 32.

## Version 0.9.1

Nouvel habillage PoulApp, commun à toute la famille : en-tête avec une ligne où ce qui défile s’envole et atterrit, poulpe à la coche, quatre onglets en bas de l’écran (Aujourd’hui, À venir, Projets, Bilan) à la place du menu, lignes à la couleur du projet, icône et widget Android refaits, thème sombre assorti. Sur grand écran, ces onglets passent à gauche. « Aujourd’hui » montre ce qui est en retard, la journée, demain, puis ce qui a été terminé dans la journée ; une tâche créée depuis cet écran est prévue pour aujourd’hui. Une tâche sans heure n’est plus « en retard » le jour même, seulement le lendemain.

Avec `--dart-define=POUL_URL=… --dart-define=POUL_KEY=eb_pk_…`, l’application propose le compte PoulApp, le même dans toute la famille : les tâches sont chiffrées sur l’appareil avant de partir. Deux changements différents d’une même tâche s’ajoutent, une tâche modifiée ici et supprimée ailleurs est gardée, et si la même chose a changé des deux côtés, l’application demande. Les tâches datées apparaissent aussi dans PoulPlan (titre, date et « fait » seulement), qui les affiche sans les modifier. Les pièces jointes n’existent pas encore avec ce compte. Sans ces réglages, rien ne change : le cloud Supabase fonctionne comme avant.

`ORG_GRADLE_PROJECT_essai=1` construit « PoulPoints essai », qui s’installe à côté de l’application avec ses propres données. Le code partagé vit dans `poulapp/` et ne se modifie que dans le dossier commun PoulApp. Application Android : versionCode 31, APK dans les [versions publiées](https://github.com/LouisLePoulpe/Poulpoints/releases).

## Version 0.8.8

Voyages et changements de fuseau horaire : une échéance à 09:00 reste à 09:00 dans le fuseau où se trouve l’appareil. Auparavant, après un changement de fuseau, l’application ouverte décalait les heures (par exemple 09:00 devenait 03:00 à New York), les réenregistrait ainsi et la synchronisation propageait le décalage aux autres appareils. Les rappels Android et le widget recalculent aussi leurs heures à chaque changement de fuseau, sans rappel en double. Le format enregistré et synchronisé ne change pas : compatible avec les appareils en 0.8.7. Application Android : versionCode 29.

## Version 0.8.7

Sous-tâches : renommage et suppression par le menu ⋮, réorganisation par appui long puis glisser (vibration au moment de la prise) ou avec Monter / Descendre. L’ordre choisi est celui de la liste déjà enregistrée dans chaque tâche : il est conservé, exporté et synchronisé, y compris avec les appareils encore en 0.8.6. Application Android : versionCode 28.

## Version 0.8.6

Correction de la synchronisation bloquée sur les tâches supprimées : une absence locale et une suppression distante convergent automatiquement. Le choix explicite de conserver une tâche absente de cet appareil est désormais enregistré comme une suppression. Les véritables modifications concurrentes restent soumises à un choix, sans écrasement automatique.

Pièces jointes cloud privées, suppression automatique après complétion et affichage sous les notes. Navigation directe depuis les widgets. Application Android : versionCode 27.

- [Installation](distribution/INSTALL_PUBLIC.md)
- [Compilation et signature](distribution/RELEASE.md)
- [Données personnelles](PRIVACY.md)
- [Licences](distribution/LICENSE_AUDIT.md)
- [Préparation F-Droid](fdroid/README.md)

## Compilation

Pour récupérer aussi le SDK fixé : `git clone --recurse-submodules https://github.com/LouisLePoulpe/Poulpoints.git`. Pour vérifier la reproductibilité Android : `tool/build_reproducible.sh DOSSIER_SORTIE` dans un clone Git complet.

Utiliser Flutter 3.47.7 (révision dans distribution/BUILD_ENVIRONMENT.json), Java 17 et le SDK Android, ou les bibliothèques de compilation Linux. Puis :

```sh
flutter pub get --enforce-lockfile
flutter analyze
flutter test
flutter build linux --release
bash tool/build_android.sh unsigned
```

Les builds Android sont non signés par défaut. La signature de production est fournie dans un fichier privé externe. Ne jamais publier de clé ni de mot de passe. Les APK d’essai et de production ont des certificats différents : une mise à jour directe entre eux n’est pas possible.

## Cloud

Correctif Linux 0.8.5 : activation du service sécurisé KDE et nouvelle tentative de conservation/restauration après indisponibilité temporaire du coffre-fort. Voir [Connexion persistante sous Linux](distribution/LINUX_SESSION.md).

Un serveur compatible Supabase peut être configuré dans l’application. Les migrations SQL sont dans supabase/migrations. Désactiver l’inscription publique et gérer explicitement les invitations et autorisations. Les migrations ne constituent pas une procédure complète d’exploitation du serveur.

## Licence

Code PoulPoints sous MIT, voir LICENSE. Les dépendances conservent leurs licences propres. Le logo officiel est conservé. PoulPoints n’est pas encore distribué par F-Droid ; les fichiers présents préparent sa candidature.
