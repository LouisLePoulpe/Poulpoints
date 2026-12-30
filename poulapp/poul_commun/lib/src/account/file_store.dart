import 'dart:io';

import 'package:poul_synchro/account.dart';

/// The account in files of their own, in the folder « partage » of the app's
/// support folder: Android's backups must leave it out, it holds the key.
class FileAccountStore implements AccountStore {
  FileAccountStore(this.folder);

  final Directory folder;
  File _file(String name) => File('${folder.path}/$name.json');

  @override
  String? read(String name) {
    final file = _file(name);
    try {
      return file.existsSync() ? file.readAsStringSync() : null;
    } on FileSystemException {
      return null;
    }
  }

  @override
  void write(String name, String? value) {
    final file = _file(name);
    if (value == null) {
      if (file.existsSync()) file.deleteSync();
      return;
    }
    if (!folder.existsSync()) {
      folder.createSync(recursive: true);
      // Android already keeps it for the app alone.
      if (Platform.isLinux) Process.runSync('chmod', ['700', folder.path]);
    }
    File('${file.path}.new')
      ..writeAsStringSync(value, flush: true)
      ..renameSync(file.path);
  }
}
