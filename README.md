# Poulpoints 🐙

Gestionnaire de tâches libre de la gamme Poulapp, développé en Flutter.

## Plateformes

Android et Linux/Bazzite KDE sont testés. Windows, Web et notifications Web restent en attente. Le cloud est facultatif ; les tâches restent utilisables hors ligne. Le serveur Poulapp actuel est privé et sur invitation : la publication du code n’ouvre pas automatiquement les inscriptions.

## Fonctionnalités

Tâches et sous-tâches, projets, priorités, échéances datées et horaires, lieux, notes, étiquettes, recherche, récurrences personnalisées, rappels multiples et report. Widgets Android et KDE : toucher le titre ouvre la tâche ; cocher la case la termine sans ouvrir la fenêtre. Synchronisation en arrière-plan. Résolution manuelle des conflits cloud. Calendrier français, lundi ou dimanche au choix ; thèmes clair et sombre.

La suppression d’un projet transfère ses tâches. Les exceptions de récurrence concernent l’occurrence courante. La résolution d’un conflit choisit une version complète de la tâche.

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

Code Poulpoints sous MIT, voir LICENSE. Les dépendances conservent leurs licences propres. Le logo officiel est conservé. Poulpoints n’est pas encore distribué par F-Droid ; les fichiers présents préparent sa candidature.
