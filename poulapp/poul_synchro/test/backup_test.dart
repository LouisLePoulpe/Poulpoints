import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:poul_synchro/backup.dart';
import 'package:poul_synchro/poul_synchro.dart';
import 'package:test/test.dart';

/// A server in memory, that can fail or change under our feet.
class FakeSource implements BackupSource {
  final spaces = <String, MemoryStore>{};
  var reads = 0, failAfter = 1 << 30;
  void Function()? onRead;

  @override
  Future<Map<String, Map<String, int>>> list() async => {
    for (final s in spaces.entries)
      if (s.value.files.isNotEmpty)
        s.key: {for (final n in s.value.files.keys) n: 1},
  };

  @override
  Future<Uint8List?> read(String space, String name, int parts) async {
    if (reads >= failAfter) throw Exception('network');
    reads++;
    onRead?.call();
    return spaces[space]?.files[name];
  }
}

void main() {
  late Directory tmp;
  late BackupFolder folder;
  late FakeSource source;
  final day = DateTime.utc(2027, 1, 10, 13);

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('poul-test-');
    folder = BackupFolder(Directory('${tmp.path}/PoulApp'));
    source = FakeSource();
  });
  tearDown(() => tmp.delete(recursive: true));

  Future<(SpaceKey, Replica, MemoryStore)> space(String name) async {
    final k = SpaceKey.create(name),
        store = source.spaces[k.id] = MemoryStore();
    final r = Replica(k)..put('course', 'lait', {'nom': 'Lait'});
    await r.sync(store);
    return (k, r, store);
  }

  List<File> stored() => [
    for (final f in tmp.listSync(recursive: true))
      if (f is File && f.path.endsWith('.poul')) f,
  ];

  test('copies only what is new, and notes a state only on change', () async {
    final (_, r, store) = await space('Famille');
    expect((await folder.copy(source, now: day)).added, 1);
    expect((await folder.copy(source, now: day)).added, 0);
    expect(await folder.states(), hasLength(1));
    r.put('course', 'pain', {'nom': 'Pain'});
    await r.sync(store);
    source.reads = 0;
    final later = await folder.copy(source, now: day);
    expect((later.added, later.files, source.reads), (1, 2, 1));
    expect(await folder.states(), hasLength(2));
  });

  test('goes back to before a loss, and before a bad change', () async {
    final (k, r, store) = await space('Famille');
    await folder.copy(source, now: day);
    r.remove('course', 'lait');
    await r.sync(store);
    await folder.copy(source, now: day.add(const Duration(days: 1)));
    source.spaces.clear();
    final lost = await folder.copy(
      source,
      now: day.add(const Duration(days: 2)),
    );
    expect(lost.vanished, [k.id]);

    final last = await folder.recover(k);
    expect(last.complete, isTrue);
    expect(last.content.all('course'), isEmpty);
    final before = await folder.recover(k, at: day);
    expect(before.content.get('course', 'lait'), {'nom': 'Lait'});
    expect(before.content.space.key, isNot(k.key));
    await expectLater(
      folder.recover(SpaceKey.create('Autre')),
      throwsA(isA<BackupError>()),
    );
  });

  test('cut short, it notes nothing and goes on next time', () async {
    for (var i = 0; i < 6; i++) {
      await space('Espace $i');
    }
    source.failAfter = 4;
    await expectLater(folder.copy(source, now: day), throwsException);
    expect(await folder.states(), isEmpty);
    source
      ..failAfter = 1 << 30
      ..reads = 0;
    final r = await folder.copy(source, now: day);
    expect((r.files, source.reads), (6, 2));
  });

  test('files merged while copying: the merged one is copied', () async {
    final k = SpaceKey.create('Famille');
    final store = source.spaces[k.id] = MemoryStore();
    final r = Replica(k, compactAfter: 3);
    for (var i = 0; i < 3; i++) {
      r.put('course', 'c$i', {'nom': 'Article $i'});
      await r.sync(store);
    }
    // Merged by hand at the first read: what was listed is gone.
    final merged = MemoryStore();
    final m = Replica(k);
    await m.sync(MemoryStore(), others: [store]);
    await m.renewed().sync(merged);
    source.onRead = () {
      source.onRead = null;
      store.files
        ..clear()
        ..addAll(merged.files);
    };
    final report = await folder.copy(source, now: day);
    expect(report.files, 1);
    expect(await folder.damaged(), isEmpty);
  });

  test('a file damaged in the folder is found and repaired', () async {
    final (k, _, store) = await space('Famille');
    await folder.copy(source, now: day);
    final f = stored().single;
    final good = f.readAsBytesSync();
    f.writeAsBytesSync(good.reversed.toList());
    expect(await folder.damaged(), hasLength(1));
    expect((await folder.recover(k)).complete, isFalse);
    expect((await folder.copy(source, now: day)).repaired, 0);
    expect((await folder.copy(source, now: day, verify: true)).repaired, 1);
    expect(f.readAsBytesSync(), good);
    f.deleteSync();
    expect((await folder.copy(source, now: day)).repaired, 1);

    // Changed online: the first version stays.
    store.files[store.files.keys.single] = Uint8List(50);
    f.deleteSync();
    final r = await folder.copy(source, now: day);
    expect(r.altered, hasLength(1));
    f
      ..createSync(recursive: true)
      ..writeAsBytesSync(good);
    expect((await folder.recover(k)).complete, isTrue);
  });

  test('two years of daily use: history kept, folder stays small', () async {
    final k = SpaceKey.create('Famille');
    final store = source.spaces[k.id] = MemoryStore();
    final r = Replica(k, compactAfter: 6);
    final random = Random(7);
    final seen = <DateTime, String>{};
    late DateTime now;
    for (var d = 0; d < 730; d++) {
      now = day.add(Duration(days: d, minutes: random.nextInt(600)));
      r.put('course', 'jour', {'n': d});
      await r.sync(store);
      await folder.copy(source, now: now);
      seen[now] = '$d';
    }
    final dates = await folder.states();
    expect(dates.length, inInclusiveRange(40, 46));
    expect(stored().length, lessThan(150));
    // Any day of the last month, and once per month before that.
    for (var d = 0; d <= 30; d++) {
      final at = seen.keys.elementAt(729 - d);
      final back = await folder.recover(k, at: at);
      expect(back.content.get('course', 'jour'), {'n': 729 - d});
      expect(back.complete, isTrue);
    }
    for (final t in dates) {
      expect(await folder.damaged(at: t), isEmpty);
    }
    expect(now.difference(dates.first).inDays, greaterThan(330));
  });

  test('nothing is thrown away while a state cannot be read', () async {
    final (_, r, store) = await space('Famille');
    await folder.copy(source, now: day);
    File(
      '${folder.root.path}/etats/2027-01-01T00-00-00Z.json',
    ).writeAsStringSync('{');
    store.files.clear();
    r.put('course', 'x', {'nom': 'X'});
    await r.sync(store);
    await folder.copy(source, now: day.add(const Duration(days: 400)));
    expect(stored(), hasLength(2));
  });

  test('foreign files in the folder are left alone', () async {
    await space('Famille');
    final mine = File('${folder.root.path}/fichiers/notes/a.txt')
      ..createSync(recursive: true);
    final other = File('${folder.root.path}/photo.jpg')..createSync();
    await folder.copy(source, now: day);
    await folder.copy(source, now: day.add(const Duration(days: 900)));
    expect(mine.existsSync() && other.existsSync(), isTrue);
  });
}
