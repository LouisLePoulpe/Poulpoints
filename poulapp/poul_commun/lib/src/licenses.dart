import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Lists the fonts of the family with the licenses of the code, in
/// « À propos ». To call once, before the app starts.
void registerPoulLicenses() => LicenseRegistry.addLicense(() async* {
  for (final font in ['Fredoka', 'Nunito']) {
    yield LicenseEntryWithLineBreaks([
      'Police $font',
    ], await rootBundle.loadString('packages/poul_commun/fonts/$font-OFL.txt'));
  }
});
