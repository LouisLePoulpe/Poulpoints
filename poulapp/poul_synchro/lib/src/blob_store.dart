import 'dart:typed_data';

class BlobExists implements Exception {
  BlobExists(this.name);
  final String name;
  @override
  String toString() => 'BlobExists($name)';
}

/// The only thing asked of a cloud: keep small files that never change.
/// Network failures throw.
abstract interface class BlobStore {
  Future<List<String>> list();

  /// Null when the file does not exist (or not yet).
  Future<Uint8List?> read(String name);

  /// Never overwrites: throws [BlobExists].
  Future<void> create(String name, Uint8List bytes);

  Future<void> delete(String name);
}

class MemoryStore implements BlobStore {
  final Map<String, Uint8List> files = {};

  @override
  Future<List<String>> list() async => files.keys.toList();

  @override
  Future<Uint8List?> read(String name) async => files[name];

  @override
  Future<void> create(String name, Uint8List bytes) async {
    if (files.containsKey(name)) throw BlobExists(name);
    files[name] = bytes;
  }

  @override
  Future<void> delete(String name) async => files.remove(name);
}
