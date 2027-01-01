import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:poul_commun/poul_commun.dart';
import 'package:poul_commun/testing.dart';

import '../../poul_synchro/test/fake_eurobase.dart';

/// These tests have a real network: never as far as the catalogue.
final noStore = PoulStore(
  newClient: () => MockClient((_) => throw const SocketException('none')),
);

void main() {
  late FakeEurobase server;
  setUpAll(() async {
    HttpOverrides.global = null;
    await loadPoulFonts();
  });

  PoulAccount device([AccountStore? store]) => PoulAccount(
    Eurobase(server.url, FakeEurobase.key),
    store ?? MemoryAccountStore(),
    derive: (mail, pass) async =>
        AccountKey.fromPassword(mail, pass, iterations: 2),
  )..open();

  Widget app(Widget home, {Brightness brightness = Brightness.light}) =>
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: poulTheme(brightness),
        home: home,
      );

  /// Real network and real time, a little at a time.
  Future<void> until(WidgetTester tester, bool Function() ok) async {
    for (var i = 0; i < 300; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump(const Duration(milliseconds: 20));
      if (ok()) return;
    }
    fail('Never came');
  }

  /// A tap whose work goes on in real time.
  Future<void> press(WidgetTester tester, Finder button) async {
    await tester.ensureVisible(button);
    await tester.pump();
    await tester.runAsync(() => tester.tap(button));
  }

  Future<void> serve(WidgetTester tester) async {
    usePhone(tester);
    server = (await tester.runAsync(FakeEurobase.start))!;
  }

  Future<void> close(WidgetTester tester, List<PoulAccount> accounts) async {
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(() async {
      for (final a in accounts) {
        await a.stop();
      }
      await server.stop();
    });
    // What the page asked by itself: its connection waits that long.
    await tester.pump(const Duration(seconds: 15));
  }

  testWidgets('create an account with its octopus, then the rescue key', (
    tester,
  ) async {
    final copied = <Object?>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('fr.poulapp/family'),
      (call) async {
        if (call.method == 'copySecret') copied.add(call.arguments);
        return null;
      },
    );
    await serve(tester);
    server
      ..signupsOff = true
      ..trialCode = 'TESTTESTTEST';
    final account = device();
    await tester.pumpWidget(
      app(AccountPage(account: account, app: PoulApp.pitance)),
    );
    await tester.pumpAndSettle();
    await capture(tester, 'compte-1-accueil');
    await tester.tap(find.text('Créer mon compte'));
    await tester.pumpAndSettle();

    // What a password manager is told: Bitwarden asks once, for the first
    // field, and does not know about new passwords.
    await tester.tap(find.widgetWithText(TextFormField, 'Prénom'));
    await tester.pump();
    expect(tester.testTextInput.setClientArgs!['autofill'], isNull);
    await tester.tap(find.widgetWithText(TextFormField, 'Adresse e-mail'));
    await tester.pump();
    final fields = tester.testTextInput.setClientArgs!['fields'] as List;
    expect(
      [for (final f in fields) (f as Map)['autofill']['hints']],
      [
        ['username', 'email'],
        ['newPassword', 'password'],
      ],
    );

    // Nothing is sent as long as something is missing.
    await tester.tap(find.widgetWithText(FilledButton, 'Créer mon compte'));
    await tester.pumpAndSettle();
    expect(find.text('Au moins 10 caractères'), findsOneWidget);
    expect(find.text('Adresse incomplète'), findsOneWidget);
    expect(find.text('Douze lettres ou chiffres'), findsOneWidget);

    await tester.tap(find.text('Faire mon poulpe'));
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('Corail'));
    await tester.tap(find.text('Coiffure'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Bouclée'));
    await tester.pumpAndSettle();
    await capture(tester, 'compte-2-atelier');
    await tester.tap(find.text('Garder ce poulpe'));
    await tester.pumpAndSettle();

    final code = find.widgetWithText(TextFormField, 'Code d’invitation');
    await tester.enterText(code, 'TEST-TEST-TES0');
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Prénom'),
      'Louis',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Adresse e-mail'),
      'louis@example.com',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Mot de passe'),
      'une petite phrase',
    );
    await tester.pumpAndSettle();
    final create = find.widgetWithText(FilledButton, 'Créer mon compte');
    await press(tester, create);
    final refused = find.textContaining('Ce code ne marche pas');
    await until(tester, () => refused.evaluate().isNotEmpty);
    expect(tester.testTextInput.isVisible, isFalse);
    await tester.pumpAndSettle();
    await capture(tester, 'compte-3-code-refuse');
    expect(server.users, isEmpty);
    await tester.enterText(code, 'test test test');
    await tester.pumpAndSettle();
    await capture(tester, 'compte-3-creation');
    await press(tester, create);
    await until(
      tester,
      () => find.text('Je l’ai gardée').evaluate().isNotEmpty,
    );
    await tester.pumpAndSettle();
    expect(find.text(account.rescueKey.split('-').first), findsWidgets);
    await capture(tester, 'compte-4-cle');
    await tester.tap(find.text('Copier la clé'));
    await tester.pumpAndSettle();
    expect(copied, [account.rescueKey]);
    expect(find.text('Clé copiée'), findsOneWidget);
    await capture(tester, 'compte-4-cle-copiee');
    await tester.tap(find.text('Je l’ai gardée'));
    await tester.pumpAndSettle();
    expect(find.text('Louis'), findsOneWidget);
    await until(tester, () => find.text('À jour').evaluate().isNotEmpty);
    await capture(tester, 'compte-5-profil');

    // Later, from the profile: hidden at first, copied without showing it.
    copied.clear();
    await tester.ensureVisible(find.text('Clé de secours'));
    await tester.tap(find.text('Clé de secours'));
    await tester.pumpAndSettle();
    expect(find.text(account.rescueKey.split('-').first), findsNothing);
    await capture(tester, 'compte-6-cle-profil');
    await tester.tap(find.text('Copier la clé'));
    await tester.pumpAndSettle();
    expect(copied, [account.rescueKey]);
    expect(find.text(account.rescueKey.split('-').first), findsNothing);
    await tester.tap(find.text('Afficher la clé'));
    await tester.pumpAndSettle();
    expect(find.text(account.rescueKey.split('-').first), findsWidgets);
    expect(find.text('Je l’ai gardée'), findsNothing);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(account.poulpe[LookPart.color], 'coral');
    expect(account.poulpe[LookPart.hair], 'curly');
    await close(tester, [account]);
  });

  testWidgets('invite: only for the one who may, make, copy, cancel', (
    tester,
  ) async {
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String;
        }
        return null;
      },
    );
    await serve(tester);
    server.host = 'louis@example.com';
    final louis = device(), marie = device();
    await tester.runAsync(() async {
      for (final (account, name) in [(louis, 'Louis'), (marie, 'Marie')]) {
        await account.create(
          email: '${name.toLowerCase()}@example.com',
          password: 'le bon mot',
          name: name,
        );
      }
    });
    server.signupsOff = true;
    final invite = find.text('Inviter quelqu’un');

    await tester.pumpWidget(
      app(AccountPage(account: marie, app: PoulApp.plan)),
    );
    int asked() => server.requests.where((r) => r.contains('gardiens')).length;
    await until(tester, () => asked() == 1);
    await until(tester, () => find.text('À jour').evaluate().isNotEmpty);
    expect(invite, findsNothing);
    await tester.pumpWidget(const SizedBox());

    await tester.pumpWidget(
      app(AccountPage(account: louis, app: PoulApp.plan)),
    );
    await until(tester, () => invite.evaluate().isNotEmpty);
    await capture(tester, 'compte-7-profil-inviter');
    await tester.ensureVisible(invite);
    await tester.tap(invite);
    await until(
      tester,
      () => find.text('Aucun code en attente.').evaluate().isNotEmpty,
    );
    await press(tester, find.text('Créer un code'));
    final copy = find.text('Copier l’invitation');
    await until(tester, () => copy.evaluate().isNotEmpty);
    await tester.pumpAndSettle();
    await tester.ensureVisible(copy);
    await tester.tap(copy);
    await tester.pumpAndSettle();
    await capture(tester, 'compte-8-code');
    final code = RegExp(r'([0-9A-Z]{4}-){2}[0-9A-Z]{4}').stringMatch(copied!)!;
    expect(find.text(code), findsOneWidget);

    final zoe = device();
    await tester.runAsync(
      () => zoe.create(
        email: 'zoe@example.com',
        password: 'p',
        name: 'Zoé',
        code: code,
      ),
    );
    await press(tester, find.text('Créer un code'));
    await until(
      tester,
      () => copy.evaluate().isNotEmpty && find.text(code).evaluate().isEmpty,
    );
    await tester.pumpAndSettle();
    await press(tester, find.text('Annuler ce code'));
    await until(
      tester,
      () => find.text('Aucun code en attente.').evaluate().isNotEmpty,
    );
    expect(server.tables['poul_codes'], isEmpty);

    server.down = true;
    await tester.pumpAndSettle();
    await press(tester, find.text('Créer un code'));
    await until(
      tester,
      () => find.textContaining('Pas de connexion').evaluate().isNotEmpty,
    );
    server.down = false;
    await close(tester, [louis, marie, zoe]);
  });

  testWidgets('sign in: wrong password, then the rescue key', (tester) async {
    await serve(tester);
    final first = device(), second = device();
    await tester.runAsync(
      () => first.create(
        email: 'a@example.com',
        password: 'le bon mot',
        name: 'Ana',
      ),
    );
    await tester.pumpWidget(
      app(AccountPage(account: second, app: PoulApp.plan)),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('J’ai déjà un compte'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Adresse e-mail'),
      'a@example.com',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Mot de passe'),
      'pas le bon',
    );
    await press(tester, find.widgetWithText(FilledButton, 'Me connecter'));
    await until(
      tester,
      () =>
          find.text('Adresse ou mot de passe incorrect.').evaluate().isNotEmpty,
    );
    await capture(tester, 'compte-6-erreur');
    await tester.tap(find.textContaining('Mot de passe oublié'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Clé de secours'),
      first.rescueKey.toLowerCase(),
    );
    await press(tester, find.widgetWithText(FilledButton, 'Me connecter'));
    await until(tester, () => find.text('Ana').evaluate().isNotEmpty);
    await tester.pumpAndSettle();
    await close(tester, [first, second]);
  });

  testWidgets('the account of another app on the same phone', (tester) async {
    await serve(tester);
    final first = device(), second = device();
    await tester.runAsync(
      () => first.create(
        email: 'a@example.com',
        password: 'le bon mot',
        name: 'Ana',
      ),
    );
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    const channel = MethodChannel('fr.poulapp/family');
    String? answer;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      channel,
      (call) async => switch (call.method) {
        'installed' => ['plan', 'pause', 'pitance'],
        'askAccount' => answer,
        _ => null,
      },
    );
    await tester.pumpWidget(
      app(AccountPage(account: second, app: PoulApp.pitance)),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('Continuer avec'), findsOneWidget);
    await tester.tap(find.text('Continuer avec le compte de PoulPlan'));
    await tester.pumpAndSettle();
    expect(second.signedIn, isFalse); // refused there
    answer = 'none';
    await tester.tap(find.text('Continuer avec le compte de PoulPlan'));
    await tester.pumpAndSettle();
    expect(find.textContaining('pas encore de compte'), findsOneWidget);
    answer = first.handover;
    await press(tester, find.text('Continuer avec le compte de PoulPlan'));
    await until(tester, () => second.signedIn);
    expect(second.name, 'Ana');
    debugDefaultTargetPlatformOverride = null;
    await close(tester, [first, second]);
  });

  testWidgets('the account of another app on the same computer', (
    tester,
  ) async {
    await serve(tester);
    final first = device(), second = device();
    await tester.runAsync(
      () => first.create(
        email: 'a@example.com',
        password: 'le bon mot',
        name: 'Ana',
      ),
    );
    final folder = Directory.systemTemp.createTempSync('pc');
    addTearDown(() => folder.deleteSync(recursive: true));
    void put(String path, String text) => File('${folder.path}/$path')
      ..createSync(recursive: true)
      ..writeAsStringSync(text);
    // As each app really keeps it.
    final kept = jsonEncode({
      ...jsonDecode(first.handover) as Map,
      'space': 'x',
      'session': null,
    });
    for (final app in PoulApp.values) {
      if (app.command case final name?) put('bin/$name', '');
    }
    put('org.poulapp.poulplan/partage/account.json', kept);
    put('com.example.poulpoints/partage/account.json', kept);
    put(
      'fr.louislepoulpe.mescomptes/compte/account',
      base64.encode(gzip.encode(utf8.encode(kept))),
    );
    put('fr.poulpitance.app/partage/account.json', '{"v":1'); // cut short
    final family = PoulFamily(
      const MethodChannel('rien'),
      '${folder.path}/bin',
      folder.path,
    );
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    for (final app in [PoulApp.plan, PoulApp.points, PoulApp.pecule]) {
      expect(await family.askAccount(app), first.handover, reason: app.label);
    }
    expect(await family.askAccount(PoulApp.pitance), 'none');
    await tester.pumpWidget(
      app(AccountPage(account: second, app: PoulApp.picto, family: family)),
    );
    await tester.pumpAndSettle();
    // Only those that have an account to lend.
    expect(find.textContaining('Continuer avec'), findsNWidgets(3));
    final plan = find.text('Continuer avec le compte de PoulPlan');
    await tester.tap(plan);
    await tester.pumpAndSettle();
    expect(find.textContaining('a@example.com'), findsOneWidget);
    await capture(tester, 'compte-pc-accord');
    await tester.tap(find.text('Annuler'));
    await tester.pumpAndSettle();
    expect(second.signedIn, isFalse);
    await press(tester, plan);
    await tester.pumpAndSettle();
    await press(tester, find.text('Continuer'));
    await until(tester, () => second.signedIn);
    expect(second.name, 'Ana');
    debugDefaultTargetPlatformOverride = null;
    await close(tester, [first, second]);
  });

  testWidgets('Android is told that the copied key is a secret', (
    tester,
  ) async {
    usePhone(tester);
    final calls = <MethodCall>[], plain = <MethodCall>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    var knows = true;
    messenger.setMockMethodCallHandler(
      const MethodChannel('fr.poulapp/family'),
      (call) async {
        calls.add(call);
        if (!knows) throw PlatformException(code: 'error');
        return null;
      },
    );
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') plain.add(call);
      return null;
    });
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    await tester.pumpWidget(app(const RescueKeyPage(rescueKey: 'ABCD-EFGH')));
    await tester.tap(find.text('Copier la clé'));
    await tester.pumpAndSettle();
    expect(calls.single.method, 'copySecret');
    expect(calls.single.arguments, 'ABCD-EFGH');
    expect(plain, isEmpty);
    // Refused: copied like any other text rather than not at all.
    knows = false;
    await tester.tap(find.text('Clé copiée'));
    await tester.pumpAndSettle();
    expect((plain.single.arguments as Map)['text'], 'ABCD-EFGH');
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('workshop: at random, undo, leave without keeping', (
    tester,
  ) async {
    usePhone(tester);
    PoulpeLook? kept = const PoulpeLook({'color': 'rose'});
    await tester.pumpWidget(
      app(
        Builder(
          builder: (context) => TextButton(
            onPressed: () async => kept = await Navigator.of(context).push(
              MaterialPageRoute<PoulpeLook>(
                builder: (_) =>
                    WorkshopPage(look: const PoulpeLook(), random: Random(5)),
              ),
            ),
            child: const Text('Ouvrir'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Ouvrir'));
    await tester.pumpAndSettle();
    PoulpeLook shown() =>
        tester.widgetList<PersonPoulpe>(find.byType(PersonPoulpe)).first.look;
    await tester.tap(find.byTooltip('Au hasard'));
    await tester.pumpAndSettle();
    final random = shown();
    expect(random, isNot(const PoulpeLook()));
    await capture(tester, 'atelier-hasard');
    await tester.tap(find.byTooltip('Annuler le dernier choix'));
    await tester.pumpAndSettle();
    expect(shown(), const PoulpeLook());
    Navigator.of(tester.element(find.byType(WorkshopPage))).pop();
    await tester.pumpAndSettle();
    expect(kept, isNull);
  });

  for (final (name, size, scale) in [
    ('small phone, big text', const Size(320, 568), 2.0),
    ('landscape', const Size(780, 360), 1.0),
  ]) {
    testWidgets('every screen fits: $name', (tester) async {
      await serve(tester);
      usePhone(tester, size: size);
      server.host = 'a@example.com';
      final account = device();
      Future<void> show(Widget page, {Finder? ready}) async {
        await tester.pumpWidget(
          app(
            MediaQuery(
              data: MediaQueryData(
                size: size,
                textScaler: TextScaler.linear(scale),
              ),
              child: page,
            ),
            brightness: Brightness.dark,
          ),
        );
        if (ready != null) {
          await until(tester, () {
            final list = tester
                .state<ScrollableState>(find.byType(Scrollable).first)
                .position;
            list.jumpTo(list.maxScrollExtent);
            return ready.evaluate().isNotEmpty;
          });
        }
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: '$page');
        await tester.pumpWidget(const SizedBox());
      }

      await show(AccountPage(account: account, app: PoulApp.points));
      await show(CreateAccountPage(account: account));
      await show(SignInPage(account: account));
      await show(WorkshopPage(look: PoulpeLook.random(Random(1))));
      await show(FamilyPage(current: PoulApp.points, store: noStore));
      await tester.runAsync(
        () => account.create(
          email: 'a@example.com',
          password: 'le bon mot',
          name: 'Un prénom vraiment très long',
        ),
      );
      await show(AccountPage(account: account, app: PoulApp.points));
      await show(RescueKeyPage(rescueKey: account.rescueKey, first: true));
      await tester.runAsync(SignupCodes(account).create);
      await show(
        InvitePage(account: account),
        ready: find.text('Annuler ce code'),
      );
      await close(tester, [account]);
    });
  }

  testWidgets('the octopus, and only it, is kept for the other apps', (
    tester,
  ) async {
    await serve(tester);
    final dir = Directory.systemTemp.createTempSync();
    addTearDown(() => dir.deleteSync(recursive: true));
    final store = FileAccountStore(dir);
    final account = device();
    shareLook(account, store);
    expect(store.read('look'), isNull);
    await tester.runAsync(
      () => account.create(
        email: 'a@example.com',
        password: 'le bon mot',
        name: 'Alix',
        look: 'hat=cap',
      ),
    );
    await tester.pump();
    expect(store.read('look'), '{"look":"hat=cap"}');
    account.changeLook('hat=beanie');
    await tester.pump();
    expect(store.read('look'), '{"look":"hat=beanie"}');
    await tester.runAsync(account.signOut);
    await tester.pump();
    expect(store.read('look'), isNull);
    await close(tester, [account]);
  });

  test('files: kept, replaced whole, deleted', () {
    final dir = Directory.systemTemp.createTempSync();
    addTearDown(() => dir.deleteSync(recursive: true));
    final store = FileAccountStore(Directory('${dir.path}/partage'));
    expect(store.read('account'), isNull);
    store.write('account', 'un');
    store.write('account', 'deux');
    expect(store.read('account'), 'deux');
    expect(store.folder.listSync().length, 1);
    store.write('account', null);
    expect(store.folder.listSync(), isEmpty);
  });
}
