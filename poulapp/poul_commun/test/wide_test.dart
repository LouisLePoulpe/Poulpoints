import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:poul_commun/poul_commun.dart';
import 'package:poul_commun/testing.dart';

void main() {
  setUpAll(loadPoulFonts);

  PoulHeader header(PoulApp app, {String? subtitle, double scale = 1}) =>
      PoulHeader(
        app: app,
        title: 'Titre',
        subtitle: subtitle,
        compact: true,
        textScale: scale,
        onAccount: () {},
      );

  Future<Rect> title(WidgetTester tester, PoulHeader bar) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: poulTheme(Brightness.light),
        home: PoulScaffold(appBar: bar, body: const SizedBox()),
      ),
    );
    return tester.getRect(find.text('Titre'));
  }

  testWidgets('wide header: the same place in every app', (tester) async {
    tester.view.physicalSize = const Size(960, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final places = <double>{};
    for (final app in PoulApp.values) {
      final left = (await title(tester, header(app, subtitle: 'Sous'))).left;
      places.add(left);
      // Its name is whole: it would fade under the title.
      final name = tester.getRect(find.byType(PoulName));
      expect(left - name.right, greaterThan(12), reason: app.label);
      expect(tester.takeException(), isNull, reason: app.label);
    }
    expect(places, hasLength(1));
    expect(
      header(PoulApp.plan).preferredSize,
      header(PoulApp.pitance, subtitle: 'Sous').preferredSize,
    );
  });

  testWidgets('narrow phone: the name is legible or absent', (tester) async {
    tester.view.physicalSize = const Size(360, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    for (var icons = 0; icons <= 4; icons++) {
      await title(
        tester,
        PoulHeader(
          app: PoulApp.pitance,
          title: 'Titre',
          onAccount: () {},
          actions: [
            for (var i = 0; i < icons; i++)
              IconButton(onPressed: () {}, icon: const Icon(Icons.search)),
          ],
        ),
      );
      expect(tester.takeException(), isNull, reason: '$icons');
      final name = find.byType(PoulName);
      expect(name, icons < 4 ? findsOneWidget : findsNothing, reason: '$icons');
      if (icons < 4) expect(tester.getRect(name).width, greaterThan(70));
    }
  });

  testWidgets('wide header: big letters fit', (tester) async {
    tester.view.physicalSize = const Size(960, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: poulTheme(Brightness.light),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: const TextScaler.linear(2)),
          child: child!,
        ),
        home: PoulScaffold(
          appBar: header(PoulApp.pitance, subtitle: 'Sous', scale: 2),
          body: const SizedBox(),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('tabs on the left: chosen, and all there on a low screen', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(900, 260);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    int? chosen;
    await tester.pumpWidget(
      MaterialApp(
        theme: poulTheme(Brightness.dark),
        home: Scaffold(
          body: PoulNavRail(
            selectedIndex: 0,
            onSelected: (i) => chosen = i,
            destinations: [
              for (var i = 0; i < 5; i++)
                NavigationDestination(
                  icon: const Icon(Icons.circle),
                  label: i == 0 ? 'Aujourd’hui' : 'Onglet $i',
                ),
            ],
            child: const Text('Page'),
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    expect(tester.getSize(find.byType(NavigationRail)).width, 96);
    await tester.ensureVisible(find.text('Onglet 4'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Onglet 4'));
    expect(chosen, 4);
  });

  test('on a computer: the installed apps, and they open', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final folder = await Directory.systemTemp.createTemp('famille');
    addTearDown(() => folder.delete(recursive: true));
    final opened = File('${folder.path}/ouverte');
    final launcher = File('${folder.path}/poulplan');
    await launcher.writeAsString('#!/bin/sh\ntouch "${opened.path}"\n');
    await Process.run('chmod', ['755', launcher.path]);
    final family = PoulFamily(const MethodChannel('rien'), folder.path);
    expect(await family.installed(), {PoulApp.plan});
    expect(await family.open(PoulApp.points), isFalse);
    expect(await family.open(PoulApp.pause), isFalse);
    expect(await family.open(PoulApp.plan), isTrue);
    for (var i = 0; i < 50 && !opened.existsSync(); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 40));
    }
    expect(opened.existsSync(), isTrue);
    debugDefaultTargetPlatformOverride = null;
  });
}
