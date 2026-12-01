# Validation Poulpoints 0.8.8 (build 29)

Fuseaux horaires et voyages, à partir de la 0.8.7.

## Problème

Les échéances sont enregistrées sans fuseau (« 2026-11-25T09:00:00.000 ») : ce sont des heures « murales », 09:00 où que l’on soit. Mais en mémoire, Dart les gardait en `DateTime` local, c’est-à-dire en instant. Quand le téléphone changeait de fuseau pendant que l’application tournait (en arrière-plan aussi), ces instants s’affichaient décalés (09:00 → 03:00 à New York) et la prochaine sauvegarde les réenregistrait décalés ; la synchronisation, qui compare le JSON des tâches, les envoyait alors au cloud et aux autres appareils. Les rappels Android et le widget utilisaient des instants calculés au moment de la publication : ils restaient à l’heure de Paris.

## Correction

- `lib/wall_time.dart` : en mémoire, les dates des tâches sont des heures murales (DateTime marqué UTC dont les champs sont l’heure affichée), jamais converties. `Task` les normalise à la construction ; l’éditeur travaille toujours en DateTime local.
- Format enregistré et synchronisé inchangé (pas de « Z ») : signature de synchronisation identique, compatible 0.8.7. Une ancienne date avec fuseau est ramenée à l’heure locale.
- Récurrences : calcul dans le même type que la date (plus de mélange local/mural).
- Android : la projection ajoute `dueLocal` et `remindLocals` ; `Integration.kt` recalcule les instants dans le fuseau actuel à chaque planification (déclenchée par `TIMEZONE_CHANGED`), et identifie un rappel par son heure murale : il ne sonne pas deux fois après un aller-retour. Les champs `due`/`remindAts` restent pour le compagnon KDE (projection `version: 1`).

## Validation automatique

- `flutter analyze` : aucun problème.
- `flutter test` : 117 tests réussis (110 existants et 7 nouveaux dans `test/time_zone_travel_test.dart`), sous `TZ=Europe/Paris`, `America/New_York`, `America/Los_Angeles` et `Pacific/Kiritimati`.
- `./gradlew :app:testDebugUnitTest` : 21 tests Robolectric réussis, dont `wallClockTimeIsReadInTheCurrentZone` et `remindersFollowTheTravellerAndAreNotRepeated`.

## Tests manuels

- [ ] Créer une tâche à 09:00 avec rappel. Réglages Android > Date et heure : fuseau New York. L’application, le widget et le rappel indiquent 09:00 (heure de New York).
- [ ] Revenir au fuseau automatique : toujours 09:00, pas de second rappel pour un rappel déjà affiché.
- [ ] Après le changement de fuseau, synchroniser : l’heure reste 09:00 sur Linux.

Les tâches déjà décalées pendant le voyage de novembre 2026 ne peuvent pas être détectées automatiquement : les corriger à la main si besoin.
