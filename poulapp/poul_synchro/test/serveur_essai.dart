import 'dart:io';

import 'fake_eurobase.dart';

/// Le faux serveur, pour essayer les applis sur l'émulateur :
/// `dart run test/serveur_essai.dart 8787`, puis
/// `emulateur.sh adb reverse tcp:8787 tcp:8787`. Tout est oublié à l'arrêt.
Future<void> main(List<String> args) async {
  final server = await FakeEurobase.start(port: int.parse(args.first));
  server
    // Autant d’essais que l’on veut.
    ..signups = -1 << 40
    ..signupsOff = true
    ..trialCode = 'TESTTESTTEST'
    ..host = 'louis@example.com';
  stdout.writeln('prêt : ${server.url} ${FakeEurobase.key}');
  stdout.writeln('code d’invitation : TEST-TEST-TEST ; ${server.host} invite');
}
