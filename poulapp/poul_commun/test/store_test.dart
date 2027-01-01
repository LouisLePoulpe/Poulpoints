import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:poul_commun/poul_commun.dart';
import 'package:poul_commun/testing.dart';

import '../../poul_synchro/test/fake_eurobase.dart';

const _source = 'https://github.com/LouisLePoulpe';

Map<String, Object> _file(String name, {int? code, int size = 29005247}) => {
  'url': '$_source/$name',
  'sha256': 'ab' * 32,
  'size': size,
  'code': ?code,
};

final _catalogue = {
  'format': 1,
  'apps': {
    'plan': {
      'version': '1.7.0',
      'news': 'Installer les autres applis depuis la famille.',
      'android': [
        {..._file('plan.apk', code: 34), 'package': 'org.poulapp.poulplan'},
        {
          ..._file('plan-essai.apk', code: 34),
          'package': 'org.poulapp.poulplan.essai',
        },
      ],
      'linux': _file('plan.tar.gz'),
    },
    'points': {
      'version': '0.10.0',
      'android': [
        {..._file('points.apk', code: 32), 'package': 'org.poulapp.poulpoints'},
      ],
      'linux': _file('points.tar.gz'),
    },
    'pause': {
      'version': '4.1.0',
      'android': [
        {
          ..._file('pause.apk', code: 15, size: 358491),
          'package': 'fr.louis.focus',
        },
        {
          ..._file('pause-telephone.apk', code: 15, size: 362587),
          'package': 'fr.louis.focus.debug',
        },
      ],
    },
    'pitance': {'version': 12, 'android': 'later'},
    'picto': {'version': '0.1.0'},
    'something new': {'version': '1.0.0'},
  },
};

const _planHere = InstalledApp(
  '1.6.2',
  code: 33,
  package: 'org.poulapp.poulplan',
);

const _pointsHere = InstalledApp(
  '0.10.0',
  code: 32,
  package: 'org.poulapp.poulpoints',
);

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('fr.poulapp/store');
  final messenger = binding.defaultBinaryMessenger;
  setUpAll(loadPoulFonts);

  /// The Android side: what is installed, and what it answers to « install ».
  final asked = <Map>[];
  late Map<PoulApp, InstalledApp> phone;
  late Future<void> Function(Map release) install;
  Future<void> tell(String method, [Object? value]) =>
      messenger.handlePlatformMessage(
        channel.name,
        channel.codec.encodeMethodCall(MethodCall(method, value)),
        (_) {},
      );

  var familyWanted = false;
  String? kept;
  setUp(() {
    asked.clear();
    kept = null;
    familyWanted = false;
    phone = {PoulApp.plan: _planHere, PoulApp.points: _pointsHere};
    install = (_) async => tell('end');
    messenger.setMockMethodCallHandler(channel, (call) async {
      switch (call.method) {
        case 'own':
          return 'org.poulapp.poulpoints';
        case 'versions':
          return {
            for (final MapEntry(key: app, value: here) in phone.entries)
              app.name: {
                'version': here.version,
                'code': here.code,
                'package': here.package,
              },
          };
        case 'takeFamily':
          final wanted = familyWanted;
          familyWanted = false;
          return wanted;
        case 'keep':
          kept = call.arguments as String;
        case 'install':
          asked.add(call.arguments as Map);
          install(call.arguments as Map);
          return null;
      }
      return null;
    });
    messenger.setMockMethodCallHandler(
      const MethodChannel('fr.poulapp/family'),
      (call) async => switch (call.method) {
        'installed' => [for (final app in phone.keys) app.name],
        'open' => true,
        _ => null,
      },
    );
  });

  var reads = 0;
  PoulStore online([Object? catalogue]) => PoulStore(
    newClient: () => MockClient((request) async {
      reads++;
      return http.Response.bytes(
        utf8.encode(jsonEncode(catalogue ?? _catalogue)),
        200,
      );
    }),
  );
  final offline = PoulStore(
    newClient: () => MockClient((_) => throw http.ClientException('no')),
  );

  group('the catalogue', () {
    PoulOffers read(
      Map<PoulApp, InstalledApp> installed, {
      String? own = 'org.poulapp.poulpoints',
    }) => PoulStore.readCatalogue(jsonEncode(_catalogue), installed, own: own);

    test('offers what is missing and what is older, nothing else', () {
      final offers = read({
        PoulApp.plan: _planHere,
        PoulApp.points: const InstalledApp(
          '0.10.0',
          code: 32,
          package: 'org.poulapp.poulpoints',
        ),
      }).releases;
      expect(offers.keys, {PoulApp.plan, PoulApp.pause});
      expect(offers[PoulApp.plan]!.from, '1.6.2');
      expect(offers[PoulApp.plan]!.version, '1.7.0');
      expect(offers[PoulApp.pause]!.from, isNull);
      expect(offers[PoulApp.pause]!.package, 'fr.louis.focus');
      expect(offers[PoulApp.pause]!.weight, '0,4 Mo');
      expect(offers[PoulApp.plan]!.weight, '29 Mo');
    });

    test('a newer version than the published one is left alone', () {
      final offers = read({
        PoulApp.plan: const InstalledApp(
          '1.8.0',
          code: 35,
          package: 'org.poulapp.poulplan',
        ),
      });
      expect(offers.releases, isNot(contains(PoulApp.plan)));
    });

    test('each copy of an app gets its own file', () {
      PoulRelease? pause(String package) => read({
        PoulApp.pause: InstalledApp('4.0.1', code: 14, package: package),
      }).releases[PoulApp.pause];
      expect(pause('fr.louis.focus')!.url, endsWith('pause.apk'));
      expect(
        pause('fr.louis.focus.debug')!.url,
        endsWith('pause-telephone.apk'),
      );
      expect(pause('fr.louis.focus.essai'), isNull);
    });

    test('a trial installs trials, where there are some', () {
      final offers = read({}, own: 'org.poulapp.poulpoints.essai').releases;
      expect(offers[PoulApp.plan]!.package, 'org.poulapp.poulplan.essai');
      expect(offers[PoulApp.points]!.package, 'org.poulapp.poulpoints');
    });

    test('on a computer, versions are compared, and phone apps left out', () {
      final offers = read({
        PoulApp.plan: const InstalledApp('1.7.0'),
        PoulApp.points: const InstalledApp('0.9.1'),
      }, own: null).releases;
      expect(offers.keys, {PoulApp.points});
      expect(offers[PoulApp.points]!.from, '0.9.1');
    });

    test('a catalogue of another time offers nothing', () {
      for (final text in ['{"format":2,"apps":{}}', '[]', '{"format":1}']) {
        expect(PoulStore.readCatalogue(text, {}, own: '').releases, isEmpty);
      }
    });

    test('versions are numbers, not text', () {
      expect(PoulStore.compareVersions('1.10.0', '1.9.2'), greaterThan(0));
      expect(PoulStore.compareVersions('1.6', '1.6.0'), 0);
      expect(PoulStore.compareVersions('0.9.1', '1.0'), lessThan(0));
    });
  });

  Widget show(Widget home, [Brightness brightness = Brightness.light]) =>
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: poulTheme(brightness),
        home: home,
      );

  group('the family', () {
    for (final brightness in Brightness.values) {
      testWidgets('installs and updates, ${brightness.name}', (tester) async {
        usePhone(tester, size: const Size(390, 960));
        await tester.pumpWidget(
          show(
            FamilyPage(current: PoulApp.points, store: online()),
            brightness,
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Mettre à jour'), findsOneWidget);
        expect(
          find.textContaining('Installer'),
          findsOneWidget,
          reason: 'PoulPause',
        );
        expect(find.text('Installer · 0,4 Mo'), findsOneWidget);
        // PoulPitance, PoulPécule and PoulPicto: no file for this phone.
        expect(find.text('Pas installée'), findsNWidgets(3));
        expect(find.text('Bientôt'), findsNothing);
        await capture(tester, 'famille-installer-${brightness.name}');

        // Downloading, then Android asks.
        install = (_) => tell('progress', .4);
        await tester.tap(find.textContaining('Installer'));
        await tester.pump();
        await tester.pump();
        expect(find.text('40 %'), findsOneWidget);
        await capture(tester, 'famille-telecharge-${brightness.name}');
        await tell('progress', 1.0);
        await tester.pump();
        expect(find.text('Installation…'), findsOneWidget);
        phone[PoulApp.pause] = const InstalledApp(
          '4.1.0',
          code: 15,
          package: 'fr.louis.focus',
        );
        await tell('end');
        await tester.pumpAndSettle();
        expect(find.textContaining('Installer'), findsNothing);
        expect(find.text('PoulPause est installée.'), findsOneWidget);
        expect(asked.single['package'], 'fr.louis.focus');
        expect(asked.single['sha256'], 'ab' * 32);
      });
    }

    // The same numbers as in PoulPécule (tests/browser/store.spec.js): the page
    // is the same in every app.
    testWidgets('has its tiles where the other apps have them', (tester) async {
      usePhone(tester, size: const Size(412, 900));
      await tester.pumpWidget(
        show(FamilyPage(current: PoulApp.points, store: online())),
      );
      await tester.pumpAndSettle();
      Rect tile(PoulApp app) => tester.getRect(find.byKey(ValueKey(app)));
      void at(PoulApp app, Rect place) {
        for (final (is_, expected) in [
          (tile(app).left, place.left),
          (tile(app).top, place.top),
          (tile(app).width, place.width),
          (tile(app).height, place.height),
        ]) {
          expect(is_, closeTo(expected, 2), reason: '$app ${tile(app)}');
        }
      }

      // « Mettre à jour » under PoulPlan: its row is higher, the others not.
      at(PoulApp.plan, const Rect.fromLTWH(16, 72, 183, 236));
      at(PoulApp.points, const Rect.fromLTWH(213, 72, 183, 236));
      at(PoulApp.pitance, const Rect.fromLTWH(16, 322, 183, 180));

      // Three in a row on a tablet, in the middle.
      usePhone(tester, size: const Size(1000, 900));
      await tester.pumpAndSettle();
      at(PoulApp.plan, const Rect.fromLTWH(140, 72, 230.7, 236));
      at(PoulApp.pitance, const Rect.fromLTWH(629.3, 72, 230.7, 236));
      at(PoulApp.pecule, const Rect.fromLTWH(140, 322, 230.7, 236));
    });

    testWidgets('leaves what it read to PoulPause', (tester) async {
      usePhone(tester);
      await tester.pumpWidget(
        show(FamilyPage(current: PoulApp.points, store: online())),
      );
      await tester.pumpAndSettle();
      expect(jsonDecode(kept!), _catalogue);
    });

    testWidgets('says what went wrong, and can start again', (tester) async {
      usePhone(tester, size: const Size(390, 960));
      await tester.pumpWidget(
        show(FamilyPage(current: PoulApp.points, store: online())),
      );
      await tester.pumpAndSettle();
      install = (_) => tell('end', 'damaged');
      await tester.tap(find.textContaining('Installer'));
      await tester.pumpAndSettle();
      expect(find.text(StoreProblem.damaged.message), findsOneWidget);
      expect(find.textContaining('Installer'), findsOneWidget);
    });

    testWidgets('without Internet, only opens', (tester) async {
      usePhone(tester, size: const Size(390, 960));
      await tester.pumpWidget(
        show(FamilyPage(current: PoulApp.points, store: offline)),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('Installer'), findsNothing);
      await tester.tap(find.text('Pas installée').first);
      await tester.pumpAndSettle();
      expect(find.text(StoreProblem.network.message), findsOneWidget);
    });

    testWidgets('reads aloud, and fits in large letters', (tester) async {
      final semantics = tester.ensureSemantics();
      usePhone(tester, size: const Size(360, 1300));
      tester.platformDispatcher.textScaleFactorTestValue = 1.6;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpWidget(
        show(FamilyPage(current: PoulApp.points, store: online())),
      );
      await tester.pumpAndSettle();
      expect(find.bySemanticsLabel('Mettre à jour PoulPlan'), findsOneWidget);
      expect(
        find.bySemanticsLabel(RegExp('PoulPicto, Pas installée')),
        findsOneWidget,
      );
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(textContrastGuideline));
      await capture(tester, 'famille-grandes-lettres');
      semantics.dispose();
    });
  });

  group('new versions', () {
    late FakeEurobase server;
    late PoulAccount account;
    var now = DateTime(2027, 1, 2, 9);

    Future<void> start(WidgetTester tester, {bool signedIn = true}) async {
      usePhone(tester);
      reads = 0;
      now = DateTime(2027, 1, 2, 9);
      await tester.runAsync(() async {
        await HttpOverrides.runWithHttpOverrides(() async {
          server = await FakeEurobase.start();
          account = PoulAccount(
            Eurobase(server.url, FakeEurobase.key),
            MemoryAccountStore(),
            derive: (mail, pass) async =>
                AccountKey.fromPassword(mail, pass, iterations: 2),
          );
          if (signedIn) {
            await account.create(
              email: 'alice@example.com',
              password: 'un long mot de passe',
              name: 'Alice',
            );
          }
        }, _RealNetwork());
      });
      addTearDown(() => tester.runAsync(server.stop));
    }

    Widget main(PoulStore store) => show(
      PoulUpdates(
        app: PoulApp.points,
        account: account,
        store: store,
        now: () => now,
        child: const Scaffold(body: Text('Mes tâches')),
      ),
    );

    /// Leaves the app, then comes back to it.
    Future<void> comeBack(WidgetTester tester) async {
      for (final state in [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
      await tester.pumpAndSettle();
    }

    testWidgets('are offered to somebody with an account', (tester) async {
      await start(tester);
      // The three buttons of Android, at the bottom.
      final ratio = tester.view.devicePixelRatio;
      tester.view.padding = FakeViewPadding(bottom: 48 * ratio);
      addTearDown(tester.view.resetPadding);
      phone[PoulApp.points] = const InstalledApp(
        '0.9.1',
        code: 31,
        package: 'org.poulapp.poulpoints',
      );
      await tester.pumpWidget(main(online()));
      await tester.pumpAndSettle();
      expect(
        tester.getRect(find.widgetWithText(TextButton, 'Plus tard')).bottom,
        lessThanOrEqualTo(tester.view.physicalSize.height / ratio - 48),
      );
      expect(find.text('Nouvelles versions'), findsOneWidget);
      expect(find.text('1.7.0 (tu as la 1.6.2) · 29 Mo'), findsOneWidget);
      await capture(tester, 'nouvelles-versions');

      // This app goes last: Android closes it to replace it.
      await tester.tap(find.text('Tout mettre à jour'));
      await tester.pumpAndSettle();
      expect(asked.map((a) => a['package']), [
        'org.poulapp.poulplan',
        'org.poulapp.poulpoints',
      ]);
      expect(find.text('Nouvelles versions'), findsNothing);
    });

    testWidgets('« Plus tard » lasts a week, unless a newer one comes', (
      tester,
    ) async {
      await start(tester);
      await tester.pumpWidget(main(online()));
      await tester.pumpAndSettle();
      expect(find.text('Nouvelle version'), findsOneWidget);
      await tester.tap(find.text('Plus tard'));
      await tester.pumpAndSettle();

      // Not read again right away, then read, but not shown again.
      await comeBack(tester);
      expect(reads, 1);
      now = now.add(const Duration(days: 1));
      await comeBack(tester);
      expect(reads, 2);
      expect(find.text('Nouvelle version'), findsNothing);

      now = now.add(const Duration(days: 7));
      await comeBack(tester);
      expect(find.text('Nouvelle version'), findsOneWidget);
    });

    testWidgets('a newer one is offered in spite of « Plus tard »', (
      tester,
    ) async {
      await start(tester);
      account.store.write(
        'versions',
        jsonEncode({
          'later': {
            'until': now.add(const Duration(days: 5)).millisecondsSinceEpoch,
            'apps': {'plan': '1.6.9'},
          },
        }),
      );
      await tester.pumpWidget(main(online()));
      await tester.pumpAndSettle();
      expect(find.text('Nouvelle version'), findsOneWidget);
    });

    testWidgets('a problem stops there and is said', (tester) async {
      await start(tester);
      await tester.pumpWidget(main(online()));
      await tester.pumpAndSettle();
      install = (_) => tell('end', 'refused');
      await tester.tap(find.text('Mettre à jour'));
      await tester.pumpAndSettle();
      expect(find.text(StoreProblem.refused.message), findsOneWidget);
      expect(find.text('Mettre à jour'), findsOneWidget);

      // The phone said no, not the person.
      install = (_) => tell('end', 'blocked');
      await tester.tap(find.text('Mettre à jour'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Play Protect'), findsOneWidget);
    });

    testWidgets('nothing without an account, without Internet, or up to date', (
      tester,
    ) async {
      await start(tester, signedIn: false);
      await tester.pumpWidget(main(online()));
      await tester.pumpAndSettle();
      expect(reads, 0);
      expect(find.text('Nouvelle version'), findsNothing);

      await tester.pumpWidget(const SizedBox());
      await start(tester);
      await tester.pumpWidget(main(offline));
      await tester.pumpAndSettle();
      expect(find.text('Nouvelle version'), findsNothing);
      expect(account.store.read('versions'), isNull, reason: 'tries again');

      await tester.pumpWidget(const SizedBox());
      phone[PoulApp.plan] = const InstalledApp(
        '1.7.0',
        code: 34,
        package: 'org.poulapp.poulplan',
      );
      await tester.pumpWidget(main(online()));
      await tester.pumpAndSettle();
      expect(reads, 1);
      expect(find.text('Nouvelle version'), findsNothing);
    });

    testWidgets('PoulPause can send here to install an app', (tester) async {
      await start(tester, signedIn: false);
      familyWanted = true;
      await tester.pumpWidget(main(online()));
      await tester.pumpAndSettle();
      expect(find.text('La famille Poulp'), findsOneWidget);
    });
  });

  group('on a computer', () {
    late Directory folder;
    setUp(() {
      debugDefaultTargetPlatformOverride = TargetPlatform.linux;
      folder = Directory.systemTemp.createTempSync('poulapp');
      Link(
        '${folder.path}/poulplan',
      ).createSync('poulplan-1.6.2-2026-12-31-020202');
      Directory('${folder.path}/poulpoints').createSync();
    });
    tearDown(() {
      debugDefaultTargetPlatformOverride = null;
      folder.deleteSync(recursive: true);
    });

    PoulStore store() => PoulStore(
      folder: folder.path,
      newClient: () => MockClient(
        (_) async =>
            http.Response.bytes(utf8.encode(jsonEncode(_catalogue)), 200),
      ),
    );

    test('reads the versions put by the installer', () async {
      final here = await store().installed();
      expect(here.keys, {PoulApp.plan});
      expect(here[PoulApp.plan]!.version, '1.6.2');
      final offers = await store().look();
      expect(offers!.releases.keys, {PoulApp.plan, PoulApp.points});
    });

    test('follows maj.py to its end', () async {
      final release = (await store().look())!.releases[PoulApp.plan]!;
      Future<(StoreProblem?, List<double>, List)> run(String end) async {
        File('${folder.path}/maj.py').writeAsStringSync('''
import json, sys
open("${folder.path}/asked", "w").write(json.dumps(sys.argv[1:]))
print('{"progress": 0.5}', flush=True)
print('{"progress": 1}', flush=True)
$end
''');
        final steps = <double>[];
        final problem = await store().install(
          release,
          onProgress: steps.add,
          itself: true,
        );
        final asked = jsonDecode(
          File('${folder.path}/asked').readAsStringSync(),
        );
        return (problem, steps, asked as List);
      }

      final (none, steps, asked) = await run("print('{\"end\": null}')");
      expect(none, isNull);
      expect(steps, [.5, 1]);
      expect(asked, [
        'installer',
        'plan',
        '--catalogue=${PoulStore.address}',
        '--rouvrir',
      ]);
      final (damaged, _, _) = await run("print('{\"end\": \"damaged\"}')");
      expect(damaged, StoreProblem.damaged);
      final (stopped, _, _) = await run('sys.exit(1)');
      expect(stopped, StoreProblem.failed);
    });
  });
}

class _RealNetwork extends HttpOverrides {}
