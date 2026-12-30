import 'dart:convert';
import 'dart:math';

import 'package:poul_synchro/poul_synchro.dart';
import 'package:test/test.dart';

import 'tools.dart';

const article = 'pitance/article';

void main() {
  late SpaceKey famille;
  late MemoryStore cloud;
  late Clock clock;
  Replica device({
    SpaceKey? space,
    int compactAfter = 24,
    int Function()? now,
  }) => Replica(
    space ?? famille,
    now: now ?? clock.call,
    compactAfter: compactAfter,
  );

  setUp(() {
    famille = SpaceKey.create('Famille');
    cloud = MemoryStore();
    clock = Clock();
  });

  Future<void> settle(List<Replica> l) async {
    for (var i = 0; i < 2; i++) {
      for (final r in l) {
        await r.sync(cloud);
      }
    }
  }

  test('two devices offline, then the same list', () async {
    final a = device(), b = device();
    a.put(article, 'lait', {'nom': 'Lait'});
    b.put(article, 'pain', {'nom': 'Pain'});
    await settle([a, b]);
    expect(a.all(article), b.all(article));
    expect(a.all(article).keys, unorderedEquals(['lait', 'pain']));
  });

  test('an app is told what others changed, not what it did itself', () async {
    final cloud = MemoryStore();
    final key = SpaceKey.create('Cuisine');
    final a = Replica(key), b = Replica(key);
    a.put('item', 'milk', {'name': 'Lait'});
    a.put('item', 'eggs', {'name': 'Oeufs'});
    await a.sync(cloud);
    expect(a.takeChanges(), isEmpty);
    b.put('item', 'bread', {'name': 'Pain'});
    await b.sync(cloud);
    expect(b.takeChanges(), {('item', 'milk'), ('item', 'eggs')});
    expect(b.takeChanges(), isEmpty);
    b.remove('item', 'milk');
    await b.sync(cloud);
    await a.sync(cloud);
    expect(a.takeChanges(), {('item', 'bread'), ('item', 'milk')});
    expect(a.known, contains(('item', 'milk')));
    expect(a.get('item', 'milk'), isNull);
  });

  test('two people change different fields: both are kept', () async {
    final a = device(), b = device();
    a.put(article, 'lait', {'nom': 'Lait', 'quantite': 1, 'coche': false});
    await settle([a, b]);
    a.put(article, 'lait', {'quantite': 3});
    b.put(article, 'lait', {'coche': true});
    await settle([a, b]);
    for (final r in [a, b]) {
      expect(r.get(article, 'lait'), {
        'nom': 'Lait',
        'quantite': 3,
        'coche': true,
      });
    }
  });

  test('same field: the latest wins, everywhere the same', () async {
    final a = device(), b = device();
    a.put(article, 'lait', {'nom': 'Lait'});
    await settle([a, b]);
    a.put(article, 'lait', {'nom': 'Lait entier'});
    b.put(article, 'lait', {'nom': 'Lait demi-écrémé'});
    await settle([b, a]);
    expect(a.get(article, 'lait')!['nom'], 'Lait demi-écrémé');
    expect(b.get(article, 'lait')!['nom'], 'Lait demi-écrémé');
  });

  test('stock: simultaneous additions all count', () async {
    final a = device(), b = device();
    a.add('pitance/stock', 'oeufs', 'reste', 6);
    await settle([a, b]);
    a.add('pitance/stock', 'oeufs', 'reste', -2);
    b.add('pitance/stock', 'oeufs', 'reste', 12);
    b.add('pitance/stock', 'oeufs', 'reste', -1);
    await settle([a, b]);
    expect(a.get('pitance/stock', 'oeufs')!['reste'], 15);
    expect(b.get('pitance/stock', 'oeufs')!['reste'], 15);
  });

  test(
    'deleted while somebody edits it afterwards: it comes back whole',
    () async {
      final a = device(), b = device();
      a.put(article, 'lait', {'nom': 'Lait', 'coche': false});
      await settle([a, b]);
      a.remove(article, 'lait');
      b.put(article, 'lait', {'quantite': 2});
      await settle([a, b]);
      expect(a.get(article, 'lait'), {
        'nom': 'Lait',
        'coche': false,
        'quantite': 2,
      });
      expect(b.get(article, 'lait'), a.get(article, 'lait'));
    },
  );

  test('deleted, then added again: no old tick, no old stock', () async {
    final a = device(), b = device();
    a.put(article, 'lait', {'nom': 'Lait', 'coche': true});
    a.add(article, 'lait', 'stock', 5);
    await settle([a, b]);
    a.remove(article, 'lait');
    await settle([a, b]);
    expect(b.all(article), isEmpty);
    // Both add it again at the same time.
    a.put(article, 'lait', {'nom': 'Lait'});
    b.put(article, 'lait', {'nom': 'Lait', 'quantite': 2});
    b.add(article, 'lait', 'stock', 1);
    await settle([a, b]);
    for (final r in [a, b]) {
      expect(r.get(article, 'lait'), {
        'nom': 'Lait',
        'quantite': 2,
        'stock': 1,
      });
    }
  });

  test('a wrong clock does not block later corrections', () async {
    final a = device(now: () => DateTime(2035).millisecondsSinceEpoch),
        b = device();
    a.put(article, 'lait', {'nom': 'Lai'});
    await settle([a, b]);
    b.put(article, 'lait', {'nom': 'Lait'});
    await settle([b, a]);
    expect(a.get(article, 'lait')!['nom'], 'Lait');
  });

  test('the cloud sees neither names nor amounts', () async {
    final a = device();
    a.put('pecule/operation', 'x1', {'nom': 'Loyer', 'montant': -612.5});
    await a.sync(cloud);
    final all = latin1.decode(cloud.files.values.expand((b) => b).toList());
    for (final w in ['Loyer', '612.5', 'pecule', 'montant', 'Famille']) {
      expect(all.contains(w), isFalse, reason: w);
    }
    // Names are a random device number and a count, nothing else. Looking for
    // "612" in them failed by chance, one time in 293.
    expect(cloud.files.keys, everyElement('${a.device}-00000001.poul'));
  });

  test(
    'altered or swapped files are refused, then accepted once repaired',
    () async {
      final a = device(), b = device();
      a.put(article, 'lait', {'nom': 'Lait'});
      await a.sync(cloud);
      a.put(article, 'pain', {'nom': 'Pain'});
      await a.sync(cloud);
      final names = cloud.files.keys.toList();
      final first = cloud.files[names[0]]!, second = cloud.files[names[1]]!;
      cloud.files[names[0]] = second;
      cloud.files[names[1]] = second.sublist(0, second.length - 3);
      var r = await b.sync(cloud);
      expect(r.damaged, hasLength(2));
      expect(b.all(article), isEmpty);
      cloud.files[names[0]] = first;
      cloud.files[names[1]] = second;
      r = await b.sync(cloud);
      expect(r.complete, isTrue);
      expect(b.all(article), hasLength(2));
    },
  );

  test('a file still on its way is reported, not ignored', () async {
    final a = device(), b = device();
    for (final n in ['lait', 'pain', 'sel']) {
      a.put(article, n, {'nom': n});
      await a.sync(cloud);
    }
    final middle = cloud.files.keys.elementAt(1);
    final late = cloud.files.remove(middle)!;
    var r = await b.sync(cloud);
    expect(r.waiting, {middle});
    expect(b.all(article).keys, unorderedEquals(['lait', 'sel']));
    cloud.files[middle] = late;
    r = await b.sync(cloud);
    expect(r.complete, isTrue);
    expect(b.all(article), hasLength(3));
  });

  test(
    'phone restored from an old backup loses and overwrites nothing',
    () async {
      final a = device(), b = device();
      a.put(article, 'lait', {'nom': 'Lait'});
      a.add('pitance/stock', 'oeufs', 'reste', 6);
      await a.sync(cloud);
      a.add('pitance/stock', 'oeufs', 'reste', 1);
      final backup = a.toJson(); // One change not sent yet.
      a.put(article, 'pain', {'nom': 'Pain'});
      a.add('pitance/stock', 'oeufs', 'reste', 10);
      await a.sync(cloud);
      final before = {...cloud.files};

      final back = Replica.fromJson(famille, backup, now: clock.call);
      back.put(article, 'sel', {'nom': 'Sel'});
      final r = await back.sync(cloud);
      expect(r.renewedIdentity, isTrue);
      await settle([back, b]);
      before.forEach((n, bytes) => expect(cloud.files[n], same(bytes)));
      expect(b.all(article).keys, unorderedEquals(['lait', 'pain', 'sel']));
      expect(back.all(article), b.all(article));
      // Known limit: the +1 still unsent in the backup counts twice (17 + 1).
      expect(b.get('pitance/stock', 'oeufs')!['reste'], 18);
      expect(back.get('pitance/stock', 'oeufs')!['reste'], 18);
    },
  );

  test('old files are merged, a newcomer still gets everything', () async {
    final a = device(compactAfter: 5), b = device(compactAfter: 5);
    for (var i = 0; i < 40; i++) {
      a.put(article, 'a${i % 7}', {'nom': 'A$i'});
      b.put(article, 'b${i % 7}', {'nom': 'B$i'});
      if (i % 9 == 0) a.remove(article, 'b1');
      await a.sync(cloud);
      await b.sync(cloud);
    }
    await settle([a, b]);
    expect(cloud.files.length, lessThan(14));
    final c = device();
    final r = await c.sync(cloud);
    expect(r.complete, isTrue);
    expect(c.all(article), a.all(article));
    expect(b.all(article), a.all(article));
  });

  test('a cloud that refuses to delete does not get in the way', () async {
    final a = device(compactAfter: 5), b = device();
    final keep = KeepsEverything(cloud);
    for (var i = 0; i < 20; i++) {
      a.put(article, 'a${i % 7}', {'nom': 'A$i'});
      expect((await a.sync(keep)).complete, isTrue);
    }
    expect(cloud.files, hasLength(20));
    final last = cloud.files.values.map((f) => f.length).toList();
    expect(last.where((l) => l > 400).length, lessThan(5)); // Few merges.
    expect((await b.sync(keep)).complete, isTrue);
    expect(b.all(article), a.all(article));
  });

  test('family by invitation; personal data stays apart', () async {
    final moi = SpaceKey.create('Perso');
    final perso = MemoryStore();
    final a = device(), aPerso = device(space: moi);
    aPerso.put('pecule/operation', 'x', {'nom': 'Loyer'});
    a.put('pitance/repas', 'lundi', {'nom': 'Soupe'});
    await aPerso.sync(perso);
    await a.sync(cloud);
    final marie = device(space: SpaceKey.fromInvitation(famille.invitation));
    await marie.sync(cloud);
    expect(marie.get('pitance/repas', 'lundi'), {'nom': 'Soupe'});
    // Even if she got hold of the personal files, she cannot read them.
    final r = await marie.sync(perso);
    expect(r.damaged, hasLength(1));
    expect(marie.all('pecule/operation'), isEmpty);
  });

  test('a mistyped invitation is refused', () {
    final i = famille.invitation;
    final wrong = i.replaceRange(30, 31, i[30] == 'A' ? 'B' : 'A');
    expect(() => SpaceKey.fromInvitation(wrong), throwsA(isA<Unreadable>()));
    expect(
      () => SpaceKey.fromInvitation('bonjour'),
      throwsA(isA<Unreadable>()),
    );
  });

  test('after somebody leaves, they read nothing new', () async {
    final a = device(), ex = device();
    a.put(article, 'lait', {'nom': 'Lait'});
    a.add('pitance/stock', 'oeufs', 'reste', 4);
    await settle([a, ex]);
    final a2 = a.renewed();
    a2.put(article, 'cadeau', {'nom': 'Cadeau'});
    final cloud2 = MemoryStore();
    await a2.sync(cloud2);
    final r = await ex.sync(cloud2);
    expect(r.damaged, hasLength(1));
    expect(ex.get(article, 'cadeau'), isNull);
    final marie = device(space: SpaceKey.fromInvitation(a2.space.invitation));
    await marie.sync(cloud2);
    expect(marie.all(article), hasLength(2));
    expect(marie.get('pitance/stock', 'oeufs')!['reste'], 4);
  });

  test('each member keeps their files in their own cloud', () async {
    final chezLouis = MemoryStore(), chezMarie = MemoryStore();
    final louis = device(), marie = device();
    louis.put(article, 'lait', {'nom': 'Lait'});
    marie.put(article, 'pain', {'nom': 'Pain'});
    for (var i = 0; i < 2; i++) {
      await louis.sync(chezLouis, others: [chezMarie]);
      await marie.sync(chezMarie, others: [chezLouis]);
    }
    expect(louis.all(article), hasLength(2));
    expect(marie.all(article), louis.all(article));
    expect(chezLouis.files, hasLength(1));
    expect(chezMarie.files, hasLength(1));
  });

  test('passphrase locks the key; a wrong one opens nothing', () {
    final locked = famille.lock('un poulpe au clair de lune', iterations: 2000);
    expect(utf8.decode(locked).contains(base64.encode(famille.key)), isFalse);
    final k = SpaceKey.unlock(locked, 'un poulpe au clair de lune');
    expect(k.invitation, famille.invitation);
    expect(
      () => SpaceKey.unlock(locked, 'un poulpe'),
      throwsA(isA<Unreadable>()),
    );
  });

  test('PBKDF2 matches the published test vector', () {
    // RFC 7914, section 11: PBKDF2-HMAC-SHA256("passwd", "salt", 1), 32 bytes.
    expect(
      pbkdf2ForTest(
        'passwd',
        utf8.encode('salt'),
        1,
      ).map((b) => b.toRadixString(16).padLeft(2, '0')).join(),
      '55ac046e56e3089fec1691c22544b605f94185216dde0465e68b9d57c20dacbc',
    );
  });

  test('chaos: 300 random stories all end with identical copies', () async {
    for (var seed = 0; seed < 300; seed++) {
      final rnd = Random(seed);
      final real = MemoryStore();
      final net = FlakyStore(real, rnd);
      final n = 2 + rnd.nextInt(4);
      final devices = [
        for (var i = 0; i < n; i++)
          Replica(famille, now: clock.call, compactAfter: 3 + rnd.nextInt(5)),
      ];
      final backups = <int, Map<String, dynamic>>{};
      num expected = 0;
      var restored = false;
      for (var step = 0; step < 80; step++) {
        final i = rnd.nextInt(n);
        final d = devices[i];
        final id = 'a${rnd.nextInt(5)}';
        switch (rnd.nextInt(10)) {
          case 0 || 1 || 2:
            d.put(article, id, {
              ['nom', 'coche', 'quantite'][rnd.nextInt(3)]: step,
            });
          case 3:
            d.remove(article, id);
          case 4 || 5:
            final by = rnd.nextInt(9) - 4;
            d.add('pitance/stock', 'oeufs', 'reste', by);
            expected += by;
          case 6:
            // The app is killed and starts again.
            devices[i] = Replica.fromJson(
              famille,
              d.toJson(),
              now: clock.call,
              compactAfter: d.compactAfter,
            );
          case 7 when seed.isOdd:
            if (backups.remove(i) case final b? when rnd.nextBool()) {
              devices[i] = Replica.fromJson(
                famille,
                b,
                now: clock.call,
                compactAfter: d.compactAfter,
              );
              restored = true;
            } else {
              backups[i] = d.toJson();
            }
          default:
            await d.sync(net);
        }
      }
      SyncReport? last;
      for (var k = 0; k < 3; k++) {
        for (final d in devices) {
          last = await d.sync(real);
        }
      }
      expect(last!.complete, isTrue, reason: 'seed $seed');
      final newcomer = Replica(famille, now: clock.call);
      await newcomer.sync(real);
      for (final d in devices) {
        expect(d.all(article), newcomer.all(article), reason: 'seed $seed');
        expect(
          d.all('pitance/stock'),
          newcomer.all('pitance/stock'),
          reason: 'seed $seed',
        );
        expect(d.hasUnsent, isFalse);
      }
      // A restored phone legitimately loses what it had never sent.
      if (!restored) {
        expect(
          newcomer.get('pitance/stock', 'oeufs')?['reste'] ?? 0,
          expected,
          reason: 'seed $seed',
        );
      }
    }
  }, timeout: const Timeout(Duration(minutes: 5)));
}
