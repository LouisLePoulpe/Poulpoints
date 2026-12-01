# Distribution Poulpoints 0.7.1

Les sources sont sous licence MIT. Le logo officiel est inclus sans modification. Les dépendances Dart sont verrouillées dans pubspec.lock ; la version de compilation est consignée dans BUILD_ENVIRONMENT.json.

## APK d’essai compatible avec les installations actuelles

```sh
flutter pub get --enforce-lockfile
flutter analyze
flutter test
POULPOINTS_TEST_SIGNING=1 flutter build apk --release --target-platform android-arm64
python3 tool/check_android_release.py build/app/outputs/flutter-apk/app-release.apk
```

La signature de développement ne doit pas devenir la signature publique de production. La livraison d’essai reste compatible avec les APK précédents, sans désinstallation.

## Production

Conserver la clé et ses sauvegardes chiffrées hors du dépôt et des archives. Copier signing.properties.example dans un dossier privé, renseigner les quatre champs puis :

```sh
POULPOINTS_SIGNING_PROPERTIES=/chemin/prive/signing.properties flutter build apk --release --target-platform android-arm64
```

Sans ces variables, la release est non signée, notamment pour la compilation par F-Droid. Ne jamais publier le fichier d’exemple comme une configuration utilisable. Une clé de production a été créée hors du dépôt. Son empreinte publique est dans ANDROID_SIGNING_CERTIFICATE.sha256. Une copie chiffrée indépendante du disque de travail reste à réaliser.

Changer de certificat empêche une mise à jour directe des APK d’essai existants. Avant la première distribution publique, choisir la stratégie de signature et prévoir export/import pour les testeurs. Ne pas désinstaller la version personnelle sans sauvegarde.

### Passage du Pixel de Louis à la clé de production (0.8.8, 1er décembre 2026)

Le Pixel avait une installation signée par la clé de développement (debug, SHA-256 `80facadd…`). Plutôt que désinstaller (perte des données locales et des widgets), la clé a été changée par rotation (APK Signature Scheme v3) :

```sh
apksigner rotate --out lineage-debug-to-production.bin \
  --old-signer --ks ~/.config/.android/debug.keystore --ks-pass pass:android --ks-key-alias androiddebugkey \
  --new-signer --ks production.p12 --ks-pass file:password.txt --ks-key-alias poulpoints
apksigner sign --in app-release-non-signe.apk --out poulpoints-rotation.apk \
  --rotation-min-sdk-version 28 --lineage lineage-debug-to-production.bin \
  --ks ~/.config/.android/debug.keystore --ks-pass pass:android --ks-key-alias androiddebugkey \
  --next-signer --ks production.p12 --ks-pass file:password.txt --ks-key-alias poulpoints
```

`adb install -r` de cet APK a gardé les données ; un APK signé seulement par la clé de production (comme celui du workflow « Release APK ») s'installe ensuite par-dessus. La lignée (sans clé privée) est conservée à côté de la clé de production. Un autre appareil encore en signature debug doit passer par le même APK de rotation (ou être réinstallé après sauvegarde).


## Publication

Dépôt public : https://github.com/LouisLePoulpe/Poulpoints. La 0.8.0 est livrée avec sources, APK de production, archive Linux, licences et empreintes SHA-256. Le dossier F-Droid est distinct et reste à finaliser.

## Linux

Compiler dans Distrobox : `flutter build linux --release`.
Installer depuis Bazzite : `bash desktop/install.sh build/linux/x64/release/bundle`.
Le compagnon démarre sans fenêtre à la connexion de session. Fermer la fenêtre laisse la synchronisation active. Les validations acquises de la 0.6.5 ne sont pas à refaire ; vérifier seulement les fonctions nouvelles de la 0.7.1.
