import 'dart:io';
import 'dart:isolate';

import 'package:poul_synchro/account.dart';

import 'file_store.dart';

/// The common server. The public key may be in the apps; it opens nothing by
/// itself. Without it, the app simply has no account to offer.
abstract final class PoulServer {
  static const url = String.fromEnvironment('POUL_URL');
  static const publicKey = String.fromEnvironment('POUL_KEY');
  static bool get known => url.isNotEmpty && publicKey.startsWith('eb_pk_');
}

/// The account of this device, already open. [support] is the app's support
/// folder. Null when the app was built without a server.
PoulAccount? openPoulAccount(Directory support) {
  if (!PoulServer.known) return null;
  return poulAccountOn(
    Eurobase(Uri.parse(PoulServer.url), PoulServer.publicKey),
    support,
  );
}

PoulAccount poulAccountOn(Eurobase api, Directory support) => PoulAccount(
  api,
  FileAccountStore(Directory('${support.path}/partage')),
  derive: _derive,
)..open();

/// Half a second of computing, away from the screen.
Future<AccountKey> _derive(String email, String password) =>
    Isolate.run(() => AccountKey.fromPassword(email, password));
