import 'dart:math';
import 'dart:typed_data';

import 'package:poul_synchro/poul_synchro.dart';

class Clock {
  int t = 1798560000000;
  int call() => t += 1000;
}

/// A cloud that fails, answers too late, or shows files with a delay.
class FlakyStore implements BlobStore {
  FlakyStore(this.real, this.random, {this.rate = 0.25});
  final MemoryStore real;
  final Random random;
  double rate;

  void _maybe() {
    if (random.nextDouble() < rate) throw Exception('network');
  }

  @override
  Future<List<String>> list() async {
    _maybe();
    final l = await real.list();
    return [
      for (final n in l)
        if (random.nextDouble() >= rate / 3) n,
    ];
  }

  @override
  Future<Uint8List?> read(String name) async {
    _maybe();
    return real.read(name);
  }

  @override
  Future<void> create(String name, Uint8List bytes) async {
    _maybe();
    await real.create(name, bytes);
    _maybe(); // Written, but the answer is lost.
  }

  @override
  Future<void> delete(String name) async {
    _maybe();
    await real.delete(name);
  }
}

class KeepsEverything implements BlobStore {
  KeepsEverything(this.real);
  final MemoryStore real;
  @override
  Future<List<String>> list() => real.list();
  @override
  Future<Uint8List?> read(String name) => real.read(name);
  @override
  Future<void> create(String name, Uint8List bytes) => real.create(name, bytes);
  @override
  Future<void> delete(String name) => throw Exception('forbidden');
}
