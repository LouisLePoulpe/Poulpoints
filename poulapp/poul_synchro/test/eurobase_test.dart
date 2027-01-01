import 'dart:async';
import 'dart:typed_data';

import 'package:poul_synchro/eurobase.dart';
import 'package:poul_synchro/poul_synchro.dart';
import 'package:test/test.dart';

import 'fake_eurobase.dart';

Matcher refused = throwsA(
  isA<EurobaseError>().having((e) => e.status, 'status', 403),
);

Future<void> until(bool Function() ok, {String what = 'condition'}) async {
  final limit = DateTime.now().add(const Duration(seconds: 8));
  while (!ok()) {
    if (DateTime.now().isAfter(limit)) fail('Never came: $what');
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
}

void main() {
  late FakeEurobase server;
  late Eurobase louis, marie, stranger;
  late SpaceKey family;

  Future<Eurobase> person(String name) async {
    final e = Eurobase(server.url, FakeEurobase.key);
    await e.signUp('$name@example.com', 'pass-$name');
    return e;
  }

  setUp(() async {
    server = await FakeEurobase.start();
    louis = await person('louis');
    marie = await person('marie');
    stranger = await person('stranger');
    family = SpaceKey.create('Famille');
    await EurobaseSpaces(louis).create(family);
  });
  tearDown(() => server.stop());

  Future<SpaceKey> bringMarie() async =>
      EurobaseSpaces(marie).join(await EurobaseSpaces(louis).invite(family));

  const name = '0123456789abcdef-00000001.poul';

  test('the secret key is refused, and so is plain http', () {
    expect(
      () => Eurobase(Uri.parse('https://x.eurobase.app'), 'eb_sk_x'),
      throwsArgumentError,
    );
    expect(
      () => Eurobase(Uri.parse('http://x.eurobase.app'), 'eb_pk_x'),
      throwsArgumentError,
    );
  });

  test('invited, Marie gets the same space and the same key', () async {
    final s = await bringMarie();
    expect(s.id, family.id);
    expect(s.key, family.key);
    expect(await EurobaseSpaces(louis).members(family.id), {
      louis.userId,
      marie.userId,
    });
    await bringMarie(); // Twice is harmless.
  });

  test('without the code nobody enters', () async {
    await EurobaseSpaces(louis).invite(family);
    final spaces = EurobaseSpaces(stranger);
    await expectLater(spaces.join('${family.invitation}.guess'), refused);
    await expectLater(spaces.create(family), refused);
    await expectLater(spaces.invite(family), refused);
    expect(await EurobaseStore(stranger, family.id).list(), isEmpty);
    await expectLater(
      EurobaseStore(stranger, family.id).create(name, Uint8List(3)),
      refused,
    );
    // A code stops working once invitations are closed.
    final code = await EurobaseSpaces(louis).invite(family);
    await EurobaseSpaces(louis).closeInvitations(family.id);
    await expectLater(EurobaseSpaces(marie).join(code), refused);
  });

  test('files: kept, never overwritten, removed', () async {
    final s = EurobaseStore(louis, family.id);
    final data = Uint8List.fromList([for (var i = 0; i < 999; i++) i % 256]);
    expect(await s.read(name), isNull);
    await s.create(name, data);
    expect(await s.list(), [name]);
    expect(await s.read(name), data);
    await expectLater(s.create(name, data), throwsA(isA<BlobExists>()));
    await s.delete(name);
    await s.delete(name);
    expect(await s.list(), isEmpty);
  });

  test('many things in one space, read one at a time', () async {
    final all = EurobaseStore(louis, family.id);
    for (final tag in ['aaaaaaaa', 'bbbbbbbb', 'cccccccc']) {
      for (var i = 1; i <= 70; i++) {
        await all.create(
          '${tag}00000001-${'$i'.padLeft(8, '0')}.poul',
          Uint8List.fromList([i]),
        );
      }
    }
    final one = EurobaseStore(louis, family.id, prefix: 'bbbbbbbb');
    final names = await one.list();
    expect(names, hasLength(70));
    expect(names.every((n) => n.startsWith('bbbbbbbb')), isTrue);
    expect(await one.read(names.last), [70]);
    expect(
      await EurobaseStore(louis, family.id, prefix: 'bbbbbbbc').list(),
      isEmpty,
    );
    expect(await all.list(), hasLength(210));
  });

  test('photos: given back to their owner only, all listed', () async {
    final mine = EurobaseFiles(louis), hers = EurobaseFiles(marie);
    final photo = Uint8List.fromList([
      for (var i = 0; i < 70000; i++) (i * 7) & 255,
    ]);
    server.listed = 3;
    for (var i = 0; i < 8; i++) {
      await mine.write('picto-$i.1', photo);
    }
    await hers.write('picto-0.1', Uint8List(4));
    expect(await mine.read('picto-3.1'), photo);
    expect(await mine.read('picto-9.1'), isNull);
    expect(await mine.list('picto-'), hasLength(8));
    expect((await mine.list())['picto-0.1'], 70000);
    expect(await hers.list(), {'picto-0.1': 4});
    // Not by knowing the name either.
    server.files['poul-${marie.userId}-secret'] = (louis.userId, [1]);
    expect(await hers.read('secret'), isNull);
    await mine.delete('picto-3.1');
    await mine.delete('picto-3.1');
    expect(await mine.list(), hasLength(7));
    server.expireTokens();
    expect(await mine.read('picto-4.1'), photo);
    server.tooMany = 2;
    expect(await mine.read('picto-4.1'), photo);
    server.storage = 0;
    await expectLater(
      mine.write('picto-x.1', photo),
      throwsA(isA<EurobaseError>()),
    );
    await expectLater(
      mine.write('picto-y.1', Uint8List(EurobaseFiles.largest + 1)),
      throwsA(isA<EurobaseError>()),
    );
  });

  test('a big file travels in parts and shows up only once complete', () async {
    final s = EurobaseStore(louis, family.id);
    final data = Uint8List.fromList([
      for (var i = 0; i < 1500000; i++) i * 7 % 256,
    ]);
    await s.create(name, data);
    expect(server.tables['poul_fichiers'], hasLength(3));
    expect(await EurobaseStore(louis, family.id).read(name), data);
    // Cut short: the first part is missing, so there is no file.
    server.tables['poul_fichiers']!.remove('${family.id}_${name}_001');
    expect(await s.list(), isEmpty);
    // Sent again with another seal: the leftovers must not get mixed in.
    final other = Uint8List.fromList(data.reversed.toList());
    await s.create(name, other);
    expect(await EurobaseStore(louis, family.id).read(name), other);
  });

  test('more than a thousand files are all listed', () async {
    for (var i = 1; i <= 2100; i++) {
      final n = '0123456789abcdef-${'$i'.padLeft(8, '0')}.poul';
      server.tables['poul_fichiers']!['${family.id}_${n}_001'] = {
        'id': '${family.id}_${n}_001',
        'espace_id': family.id,
        'user_id': louis.userId,
        'nom': n,
        'partie': '001',
        'parties': '001',
        'contenu': '',
      };
    }
    expect(
      (await EurobaseStore(louis, family.id).list()).toSet(),
      hasLength(2100),
    );
  });

  test('two people change the same item offline: both changes stay', () async {
    await bringMarie();
    final a = Replica(family), b = Replica(family);
    final sa = EurobaseStore(louis, family.id);
    final sb = EurobaseStore(marie, family.id);
    a.put('course', 'lait', {'nom': 'Lait', 'qte': 1, 'pris': false});
    await a.sync(sa);
    await b.sync(sb);
    a.put('course', 'lait', {'qte': 3});
    b.put('course', 'lait', {'pris': true});
    for (var i = 0; i < 2; i++) {
      await a.sync(sa);
      await b.sync(sb);
    }
    final want = {'nom': 'Lait', 'qte': 3, 'pris': true};
    expect(a.get('course', 'lait'), want);
    expect(b.get('course', 'lait'), want);
    expect(
      server.tables['poul_fichiers']!.values.join(),
      isNot(contains('Lait')),
    );
  });

  test('a long life: merged files, and a new device gets everything', () async {
    final a = Replica(family, compactAfter: 5);
    final s = EurobaseStore(louis, family.id);
    for (var i = 0; i < 40; i++) {
      a.put('course', 'c$i', {'nom': 'Article $i'});
      await a.sync(s);
    }
    expect(server.tables['poul_fichiers']!.length, lessThan(8));
    final fresh = Replica(family);
    final r = await fresh.sync(EurobaseStore(louis, family.id));
    expect(r.complete, isTrue);
    expect(fresh.all('course'), a.all('course'));
  });

  test('an expired token is renewed once, even with many requests', () async {
    final saved = <Session?>[];
    louis.onSession = saved.add;
    server.expireTokens();
    await Future.wait([
      for (var i = 0; i < 6; i++) EurobaseStore(louis, family.id).list(),
    ]);
    expect(saved, hasLength(1));
    expect(louis.session!.refresh, saved.single!.refresh);
    final back = Eurobase(
      server.url,
      FakeEurobase.key,
      session: Session.fromJson(saved.single!.toJson()),
    );
    expect(await EurobaseSpaces(back).members(family.id), [louis.userId]);
  });

  test('signed out elsewhere: says so, keeps nothing', () async {
    final copy = Eurobase(server.url, FakeEurobase.key, session: louis.session);
    await copy.signOut();
    server.expireTokens();
    await expectLater(
      EurobaseStore(louis, family.id).list(),
      throwsA(isA<SignedOut>()),
    );
    expect(louis.session, isNull);
  });

  test('told to slow down, it waits and goes on', () async {
    server.tooMany = 2;
    expect(await EurobaseStore(louis, family.id).list(), isEmpty);
  });

  test('removed, Marie no longer sees nor rings', () async {
    await bringMarie();
    await EurobaseStore(louis, family.id).create(name, Uint8List(3));
    final code = await EurobaseSpaces(louis).invite(family);
    await EurobaseSpaces(louis).remove(family.id, marie.userId);
    await expectLater(EurobaseSpaces(marie).join(code), refused);
    expect(await EurobaseStore(marie, family.id).list(), isEmpty);
    expect(await EurobaseSpaces(marie).members(family.id), isEmpty);
    await expectLater(EurobaseSpaces(marie).create(family), refused);
  });

  group('live', () {
    late Replica a, b;
    late LiveSync la, lb;

    setUp(() async {
      await bringMarie();
      a = Replica(family);
      b = Replica(family);
      la = LiveSync(louis, [a]);
      lb = LiveSync(marie, [b]);
      la.start();
      lb.start();
      await until(
        () => server.requests.where((r) => r.contains('realtime')).length == 2,
      );
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    tearDown(() async {
      await la.stop();
      await lb.stop();
    });

    test('a change shows up at the other one by itself, both ways', () async {
      a.put('course', 'pain', {'nom': 'Pain'});
      la.changed(a);
      await until(() => b.get('course', 'pain') != null, what: 'Pain');
      b.put('course', 'pain', {'pris': true});
      lb.changed(b);
      await until(() => a.get('course', 'pain')?['pris'] == true);
    });

    test('a list next to other things: only its own files are read', () async {
      final space = SpaceKey.create('Notes');
      await EurobaseSpaces(louis).create(space);
      // Something else of the same space, that the list must not take in.
      final sheet = Replica(space, prefix: 'ffffffff')
        ..put('stroke', 's1', {'d': 1});
      await sheet.sync(EurobaseStore(louis, space.id, prefix: sheet.prefix));
      final here = Replica(space, prefix: 'a1b2c3d4'),
          there = Replica(space, prefix: 'a1b2c3d4');
      expect(here.device, startsWith('a1b2c3d4'));
      expect(here.device, hasLength(16));
      final first = LiveSync(louis, [here])..start();
      final second = LiveSync(louis, [there])..start();
      addTearDown(first.stop);
      addTearDown(second.stop);
      here.put('note', 'n1', {'title': 'Courses'});
      first.changed(here);
      await until(() => there.get('note', 'n1')?['title'] == 'Courses');
      expect(there.known, {('note', 'n1')});
      expect(
        Replica.decode(space, there.encode(), prefix: there.prefix).prefix,
        'a1b2c3d4',
      );
    });

    test('quiet when nothing changes', () async {
      final n = server.requests.length;
      await Future<void>.delayed(const Duration(milliseconds: 700));
      expect(server.requests.length, n);
    });

    test('after a cut, what was missed arrives', () async {
      server
        ..down = true
        ..cutSockets();
      a.put('course', 'riz', {'nom': 'Riz'});
      la.changed(a);
      await Future<void>.delayed(const Duration(milliseconds: 600));
      expect(b.get('course', 'riz'), isNull);
      server.down = false;
      await until(() => b.get('course', 'riz') != null, what: 'Riz');
    });
  });
}
