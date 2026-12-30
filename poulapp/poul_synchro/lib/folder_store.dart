import 'dart:io';
import 'dart:typed_data';

import 'src/blob_store.dart';

/// A plain folder, for instance one that the kDrive desktop client mirrors.
class FolderStore implements BlobStore {
  FolderStore(this.directory);

  final Directory directory;

  File _file(String name) => File('${directory.path}/$name');

  @override
  Future<List<String>> list() async {
    if (!await directory.exists()) return [];
    return [
      await for (final e in directory.list())
        if (e is File) e.uri.pathSegments.last,
    ];
  }

  @override
  Future<Uint8List?> read(String name) async {
    try {
      return await _file(name).readAsBytes();
    } on PathNotFoundException {
      return null;
    }
  }

  @override
  Future<void> create(String name, Uint8List bytes) async {
    await directory.create(recursive: true);
    if (await _file(name).exists()) throw BlobExists(name);
    // Rename, so that the mirror never uploads a half-written file.
    final tmp = _file('.$name.tmp');
    await tmp.writeAsBytes(bytes, flush: true);
    await tmp.rename(_file(name).path);
  }

  @override
  Future<void> delete(String name) async {
    try {
      await _file(name).delete();
    } on PathNotFoundException {
      // Already gone.
    }
  }
}
