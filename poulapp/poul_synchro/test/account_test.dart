import 'dart:convert';
import 'dart:typed_data';

import 'package:pointycastle/export.dart' hide Mac;
import 'package:poul_synchro/account.dart';
import 'package:poul_synchro/src/pbkdf2.dart';
import 'package:test/test.dart';

import 'fake_eurobase.dart';

Matcher problem(AccountProblem p) =>
    throwsA(isA<AccountException>().having((e) => e.problem, 'problem', p));

void main() {
  group('keys', () {
    test('PBKDF2: published vectors, and the same as the general library', () {
      String hex(List<int> b) =>
          b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
      // RFC 7914, section 11, first 32 bytes.
      expect(
        hex(pbkdf2(utf8.encode('passwd'), utf8.encode('salt'), 1)),
        '55ac046e56e3089fec1691c22544b605f94185216dde0465e68b9d57c20dacbc',
      );
      expect(
        hex(pbkdf2(utf8.encode('Password'), utf8.encode('NaCl'), 80000)),
        '4ddcd8f60b98be21830cee5ef22701f9641a4418d04c0414aeff08876b34ab56',
      );
      for (final (pass, salt, n) in [
        ('', 'x', 3),
        ('é' * 50, 's' * 90, 5),
        ('a' * 64, 'b' * 51, 2),
        ('a' * 65, 'b' * 52, 7),
      ]) {
        final slow = PBKDF2KeyDerivator(HMac(SHA256Digest(), 64))
          ..init(Pbkdf2Parameters(utf8.encode(salt), n, 32));
        expect(
          pbkdf2(utf8.encode(pass), utf8.encode(salt), n),
          slow.process(utf8.encode(pass)),
        );
        final mac = HMac(SHA256Digest(), 64)
          ..init(KeyParameter(utf8.encode('k$pass')));
        expect(
          hmacSha256(utf8.encode('k$pass'), salt),
          mac.process(utf8.encode(salt)),
        );
      }
    });

    test('rescue key: read back whatever the way it was written', () {
      for (var i = 0; i < 60; i++) {
        final key = AccountKey.fromPassword('a@b.fr', 'pass$i', iterations: 2);
        final text = key.rescue;
        expect(
          text,
          matches(r'^([0-9A-HJKMNP-TV-Z]{4}-){8}[0-9A-HJKMNP-TV-Z]{4}$'),
        );
        final typed = text
            .toLowerCase()
            .replaceAll('-', i.isEven ? ' ' : '')
            .replaceAll('0', 'o')
            .replaceAll('1', i.isEven ? 'l' : 'i');
        expect(AccountKey.fromRescue(typed).serverPassword, key.serverPassword);
        expect(AccountKey.fromRescue(typed).box, key.box);
      }
    });

    test('rescue key: a mistake is noticed', () {
      final text = AccountKey.fromPassword('a@b.fr', 'x', iterations: 2).rescue;
      for (var i = 0; i < text.length; i++) {
        if (text[i] == '-') continue;
        final wrong = text.replaceRange(i, i + 1, text[i] == '7' ? '8' : '7');
        expect(() => AccountKey.fromRescue(wrong), throwsFormatException);
      }
      expect(() => AccountKey.fromRescue('hello'), throwsFormatException);
      expect(() => AccountKey.fromRescue(''), throwsFormatException);
    });

    test('the same when the web page did the long computation', () {
      const mail = ' Camille@Exemple.FR ', pass = 'une phrase fictive';
      final elsewhere = pbkdf2(
        utf8.encode(pass),
        utf8.encode(AccountKey.saltFor(mail)),
        2,
        length: AccountKey.size,
      );
      final key = AccountKey.fromBytes(elsewhere);
      final here = AccountKey.fromPassword(mail, pass, iterations: 2);
      expect(key.serverPassword, here.serverPassword);
      expect(key.rescue, here.rescue);
      expect(() => AccountKey.fromBytes(Uint8List(3)), throwsFormatException);
    });

    test('the two keys differ, and depend on the address', () {
      AccountKey key(String mail) =>
          AccountKey.fromPassword(mail, 'secret', iterations: 2);
      expect(key(' A@B.fr ').rescue, key('a@b.fr').rescue);
      expect(key('a@b.fr').rescue, isNot(key('c@b.fr').rescue));
      expect(
        base64Url.decode(key('a@b.fr').serverPassword),
        isNot(key('a@b.fr').box),
      );
    });
  });

  group('account', () {
    late FakeEurobase server;
    final opened = <PoulAccount>[];
    PoulAccount device([AccountStore? store]) {
      final a = PoulAccount(
        Eurobase(server.url, FakeEurobase.key),
        store ?? MemoryAccountStore(),
        derive: (mail, pass) async =>
            AccountKey.fromPassword(mail, pass, iterations: 3),
      )..open();
      opened.add(a);
      return a;
    }

    setUp(() async => server = await FakeEurobase.start());
    tearDown(() async {
      for (final a in opened) {
        await a.stop();
      }
      opened.clear();
      await server.stop();
    });

    Future<void> until(bool Function() ok) async {
      final limit = DateTime.now().add(const Duration(seconds: 6));
      while (!ok()) {
        if (DateTime.now().isAfter(limit)) fail('Never came');
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
    }

    Future<PoulAccount> louis([AccountStore? store]) async {
      final a = device(store);
      await a.create(
        email: 'Louis@example.com',
        password: 'mot de passe',
        name: 'Louis',
        look: 'color=coral',
      );
      return a;
    }

    test('same account, same octopus on two devices, live', () async {
      final a = await louis(), b = device();
      await b.signIn(' louis@EXAMPLE.com', 'mot de passe');
      expect(
        (b.name, b.look, b.email),
        ('Louis', 'color=coral', 'louis@example.com'),
      );
      expect(b.personal.space.id, a.personal.space.id);
      b.changeLook('color=lilac');
      await until(() => a.look == 'color=lilac');
      a.edit((p) => p.put('link', 'x', {'title': 'Dentiste'}));
      await until(() => b.personal.get('link', 'x')?['title'] == 'Dentiste');
    });

    test('whose account it is, without the network', () async {
      final a = device();
      await a.create(email: 'a@b.fr', password: 'le bon', name: 'A');
      expect(await a.isMine('le bon'), isTrue);
      expect(await a.isMine('un autre'), isFalse);
      expect(await a.isMine(a.rescueKey.toLowerCase()), isTrue);
      expect(await a.isMine(''), isFalse);
      await a.signOut();
      expect(await a.isMine('le bon'), isFalse);
    });

    test('a wrong password opens nothing and leaves nothing', () async {
      await louis();
      final store = MemoryAccountStore();
      final b = device(store);
      await expectLater(
        b.signIn('louis@example.com', 'autre'),
        problem(AccountProblem.wrongPassword),
      );
      expect(b.signedIn, isFalse);
      expect(store.values, isEmpty);
      await b.signIn('louis@example.com', 'mot de passe');
      expect(b.name, 'Louis');
    });

    test('the server never sees the password, the name or a key', () async {
      final a = await louis();
      final key = AccountKey.fromPassword(
        'louis@example.com',
        'mot de passe',
        iterations: 3,
      );
      final seen = '${server.tables} ${server.users}';
      for (final secret in [
        'mot de passe',
        'Louis',
        'coral',
        a.rescueKey,
        a.personal.space.invitation,
        base64Url.encode(key.box),
        base64.encode(key.box),
        base64Url.encode(a.personal.space.key),
      ]) {
        expect(seen, isNot(contains(secret)));
      }
    });

    test('password forgotten: the rescue key opens everything', () async {
      final a = await louis(), b = device();
      final note = a.rescueKey.toLowerCase().replaceAll('-', ' ');
      await expectLater(
        b.signInWithRescue('louis@example.com', '${note}x'),
        problem(AccountProblem.wrongPassword),
      );
      await b.signInWithRescue('louis@example.com', note);
      expect(b.name, 'Louis');
    });

    test('from one app to another on the same phone', () async {
      final a = await louis(), b = device();
      await b.signInWithHandover(a.handover);
      expect(b.personal.space.id, a.personal.space.id);
      expect(b.personal.device, isNot(a.personal.device));
      // Each one keeps its own session: signing out of one leaves the other.
      await a.signOut();
      b.rename('Loulou');
      await until(() => !b.personal.hasUnsent);
      expect(a.signedIn, isFalse);
      await expectLater(
        device().signInWithHandover('rubbish'),
        problem(AccountProblem.other),
      );
    });

    test('closed and opened again, without network', () async {
      final store = MemoryAccountStore();
      final a = await louis(store);
      await a.stop();
      server.down = true;
      final again = device(store);
      expect(
        (again.signedIn, again.name, again.look),
        (true, 'Louis', 'color=coral'),
      );
      again.start();
      again.rename('Louis B.');
      final third = device(store);
      expect(third.name, 'Louis B.');
      await third.stop();
      server.down = false;
      final b = device();
      await until(() => !again.personal.hasUnsent);
      await b.signIn('louis@example.com', 'mot de passe');
      expect(b.name, 'Louis B.');
    });

    test('session over: signs in again by itself', () async {
      server.tokenSeconds = 1;
      final a = await louis();
      server.endSessions();
      a.rename('Après');
      await until(() => !a.personal.hasUnsent);
      expect(a.signedIn, isTrue);
    });

    test('creation cut half-way: signing in finishes it', () async {
      final a = device();
      final key = AccountKey.fromPassword(
        'louis@example.com',
        'mot de passe',
        iterations: 3,
      );
      await a.api.signUp('louis@example.com', key.serverPassword);
      a.api.session = null;
      await expectLater(
        a.create(
          email: 'louis@example.com',
          password: 'mot de passe',
          name: 'Louis',
        ),
        problem(AccountProblem.emailTaken),
      );
      await a.signIn('louis@example.com', 'mot de passe');
      expect(a.signedIn, isTrue);
      expect(a.name, '');
      a.rename('Louis');
      final b = device();
      await until(() => !a.personal.hasUnsent);
      await b.signIn('louis@example.com', 'mot de passe');
      expect(b.name, 'Louis');
    });

    test('each problem has its own words', () async {
      await louis();
      final b = device();
      await expectLater(
        b.create(email: 'louis@example.com', password: 'x', name: ''),
        problem(AccountProblem.emailTaken),
      );
      server.signupsOff = true;
      await expectLater(
        b.create(email: 'new@example.com', password: 'x', name: ''),
        problem(AccountProblem.signupsClosed),
      );
      server.down = true;
      await expectLater(
        b.signIn('louis@example.com', 'x'),
        problem(AccountProblem.offline),
      );
      expect(
        {
          for (final p in AccountProblem.values) AccountException(p).message,
        }.length,
        AccountProblem.values.length,
      );
    });

    group('invited', () {
      late PoulAccount host;
      late SignupCodes codes;

      setUp(() async {
        server.host = 'louis@example.com';
        host = await louis();
        codes = SignupCodes(host);
        server.signupsOff = true;
      });

      Future<String> code() async {
        await codes.create();
        return (await codes.waiting()).first.text!;
      }

      Future<PoulAccount> newcomer(
        String code, {
        String email = 'zoe@example.com',
      }) async {
        final a = device();
        await a.create(email: email, password: 'p', name: 'Zoé', code: code);
        return a;
      }

      test('a code opens one account, once', () async {
        final text = await code();
        expect(
          text,
          matches(r'^([0-9A-HJKMNP-TV-Z]{4}-){2}[0-9A-HJKMNP-TV-Z]{4}$'),
        );
        final invited = (await codes.waiting()).single;
        expect(invited.message, contains(text));
        expect(invited.until, matches(r'^(1er|\d+) [a-zéû]+$'));
        expect(await code(), isNot(text));
        // However it was typed.
        final zoe = await newcomer(
          ' ${text.toLowerCase().replaceAll('-', ' ').replaceAll('0', 'o').replaceAll('1', 'l')}',
        );
        expect(zoe.name, 'Zoé');
        expect(zoe.signedIn, isTrue);
        await expectLater(
          newcomer(text, email: 'tom@example.com'),
          problem(AccountProblem.badCode),
        );
        expect(server.users.keys, ['louis@example.com', 'zoe@example.com']);
        // Used, it is cleared away.
        expect((await codes.waiting()).map((c) => c.text), isNot([text]));
        expect(server.tables['poul_codes'], hasLength(1));
      });

      test('only one person may invite', () async {
        expect(await codes.allowed(), isTrue);
        final zoe = await newcomer(await code());
        expect(await SignupCodes(zoe).allowed(), isFalse);
        expect(await SignupCodes(zoe).waiting(), isEmpty);
        await expectLater(
          SignupCodes(zoe).create(),
          throwsA(isA<EurobaseError>().having((e) => e.status, 'status', 403)),
        );
      });

      test('cancelled or too old, it opens nothing', () async {
        final cancelled = await code();
        await codes.cancel((await codes.waiting()).single);
        expect(await codes.waiting(), isEmpty);
        expect(host.personal.all('code'), isEmpty);
        final old = await code();
        server.tables['poul_codes']!.values.single['expire_le'] = DateTime.now()
            .subtract(const Duration(minutes: 1))
            .toUtc()
            .toIso8601String();
        for (final text in [cancelled, old, 'AAAA-AAAA-AAAA', 'x']) {
          await expectLater(newcomer(text), problem(AccountProblem.badCode));
        }
        expect(await codes.waiting(), isEmpty);
        expect(server.tables['poul_codes'], isEmpty);
        expect(server.users, hasLength(1));
      });

      test('an address already taken leaves the code good', () async {
        final text = await code();
        await expectLater(
          newcomer(text, email: 'louis@example.com'),
          problem(AccountProblem.emailTaken),
        );
        expect((await newcomer(text)).signedIn, isTrue);
      });

      test('answer lost on the way: trying again gets in', () async {
        final text = await code();
        server.answerLost = true;
        await expectLater(newcomer(text), problem(AccountProblem.offline));
        server.answerLost = false;
        final zoe = await newcomer(text);
        expect(zoe.name, 'Zoé');
        expect(server.users, hasLength(2));
      });

      test('with a bad code, an existing account keeps its name', () async {
        final again = device();
        await again.create(
          email: 'louis@example.com',
          password: 'mot de passe',
          name: 'Autre',
          code: 'AAAA-AAAA-AAAA',
        );
        expect(again.name, 'Louis');
      });

      test('the server only knows the fingerprint of a code', () async {
        final text = await code();
        final kept = jsonEncode(server.tables);
        expect(kept, isNot(contains(text)));
        expect(kept, isNot(contains(text.replaceAll('-', ''))));
        expect(kept, contains(fingerprint(text.replaceAll('-', ''))));
      });

      test('read again on another device of the same person', () async {
        final text = await code();
        await host.sendNow();
        final tablet = device();
        await tablet.signIn('louis@example.com', 'mot de passe');
        expect((await SignupCodes(tablet).waiting()).single.text, text);
      });

      test('the server part is not there yet', () async {
        server.tables
          ..remove('poul_gardiens')
          ..remove('poul_codes');
        expect(await codes.allowed(), isFalse);
        await expectLater(
          newcomer('AAAA-AAAA-AAAA'),
          problem(AccountProblem.signupsClosed),
        );
        await host.erase();
        expect(host.signedIn, isFalse);
      });

      test('erased with the rest', () async {
        final text = await code();
        await host.erase();
        expect(server.tables['poul_codes'], isEmpty);
        await expectLater(newcomer(text), problem(AccountProblem.badCode));
      });
    });

    test('erased: nothing left on the server nor on the device', () async {
      final store = MemoryAccountStore();
      final a = await louis(store);
      server.down = true;
      await expectLater(a.erase(), problem(AccountProblem.offline));
      expect(a.signedIn, isTrue);
      server.down = false;
      await a.erase();
      expect(a.signedIn, isFalse);
      expect(store.values, isEmpty);
      for (final t in server.tables.entries) {
        expect(t.value, isEmpty, reason: t.key);
      }
    });

    test('erased with its photos', () async {
      final phone = device();
      await phone.create(email: 'l@x.fr', password: 'secret 1', name: 'L');
      await phone.files.write('picto-1.1', Uint8List(9));
      await phone.reachOwn('picto-notes');
      final space = phone.ownSpace('picto-notes').id;
      expect(server.tables['poul_espaces'], contains(space));
      expect(server.files, hasLength(1));
      await phone.erase();
      expect(server.files, isEmpty);
      expect(server.tables['poul_espaces'], isNot(contains(space)));
    });

    test('erased, then back with the same address: an empty account', () async {
      final a = await louis(), other = device();
      await other.signIn('louis@example.com', 'mot de passe');
      a.editOwn('plan', (r) => r.put('event', '1', {'title': 'Essai'}));
      await a.exchangeOwn('plan');
      await a.erase();
      final back = device();
      await back.signIn('louis@example.com', 'mot de passe');
      await back.exchangeOwn('plan');
      expect(back.signedIn, isTrue);
      expect(back.own('plan').all('event'), isEmpty);
      back.editOwn('plan', (r) => r.put('event', '2', {'title': 'Vrai'}));
      await back.exchangeOwn('plan');
      final second = device();
      await second.signIn('louis@example.com', 'mot de passe');
      await second.exchangeOwn('plan');
      expect(second.own('plan').all('event').keys, ['2']);
    });

    test('the data of an app: alone in its space, on every device', () async {
      final store = MemoryAccountStore();
      final a = await louis(store), b = device();
      await b.signIn('louis@example.com', 'mot de passe');
      // Both begin at the same time: the same space, without agreeing.
      a.editOwn('plan', (r) => r.put('event', '1', {'title': 'Dentiste'}));
      b.editOwn('plan', (r) => r.put('event', '2', {'title': 'Garage'}));
      await Future.wait([a.exchangeOwn('plan'), b.exchangeOwn('plan')]);
      await until(() => a.own('plan').all('event').length == 2);
      await until(() => b.own('plan').all('event').length == 2);
      expect(a.personal.all('event'), isEmpty);
      expect(a.own('points').known, isEmpty);
      expect(a.ownSpace('plan').id, isNot(a.ownSpace('points').id));

      // Kept on the device, and offline changes leave later.
      server.down = true;
      a.editOwn(
        'plan',
        (r) => r.put('event', '1', {'title': 'Dentiste, 10 h'}),
      );
      await expectLater(a.exchangeOwn('plan'), throwsA(anything));
      await a.stop();
      final again = device(MemoryAccountStore()..values.addAll(store.values));
      expect(again.own('plan').all('event'), hasLength(2));
      server.down = false;
      await again.exchangeOwn('plan');
      await until(
        () => b.own('plan').get('event', '1')?['title'] == 'Dentiste, 10 h',
      );

      // Another person cannot open it, even knowing its name.
      final other = device();
      await other.create(email: 'marie@example.com', password: 'p', name: 'M');
      expect(other.ownSpace('plan').id, isNot(b.ownSpace('plan').id));

      await again.erase();
      expect(again.signedIn, isFalse);
      expect(
        server.tables['poul_fichiers']!.values.where(
          (f) => '$f'.contains(b.ownSpace('plan').id),
        ),
        isEmpty,
      );
    });

    test('unreadable files on the device: signed out, no crash', () async {
      final store = MemoryAccountStore();
      final a = await louis(store);
      await a.stop();
      final broken = MemoryAccountStore()..values.addAll(store.values);
      broken.values['personal'] = '{"half';
      final b = device(broken);
      expect(b.signedIn, isTrue);
      b.start();
      await until(() => b.name == 'Louis');
      store.values['account'] = 'rubbish';
      expect(device(store).signedIn, isFalse);
    });

    test('a shared space follows on the same connection', () async {
      final a = await louis(), b = device();
      await b.create(email: 'marie@example.com', password: 'p', name: 'Marie');
      final space = SpaceKey.create('Cuisine');
      await EurobaseSpaces(a.api).create(space);
      final ra = Replica(space);
      a.follow(ra);
      ra.put('item', '1', {'n': 'Lait'});
      a.sendSoon(ra);
      await until(() => !ra.hasUnsent);
      final rb = Replica(
        await EurobaseSpaces(
          b.api,
        ).join(await EurobaseSpaces(a.api).invite(space)),
      );
      b.follow(rb);
      await until(() => rb.get('item', '1') != null);
      rb.put('item', '1', {'n': 'Pain'});
      b.sendSoon(rb);
      await until(() => ra.get('item', '1')?['n'] == 'Pain');
      b.unfollow(rb);
      ra.put('item', '1', {'n': 'Thé'});
      a.sendSoon(ra);
      await until(() => !ra.hasUnsent);
      await Future<void>.delayed(const Duration(milliseconds: 400));
      expect(rb.get('item', '1')?['n'], 'Pain');
    });
  });
}
