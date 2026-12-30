import 'dart:math';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:poul_commun/poul_commun.dart';
import 'package:poul_commun/testing.dart';

void main() {
  setUpAll(loadPoulFonts);

  final taps = <int>[];
  setUp(taps.clear);

  Widget row(int i, {double height = 60}) => SizedBox(
    height: height,
    child: PoulRow(
      title: 'Ligne $i',
      subject: PoulSubjects.meals,
      onTap: () => taps.add(i),
    ),
  );
  Widget page(
    Widget body, {
    Brightness brightness = Brightness.light,
    bool calm = false,
    bool service = false,
  }) => MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: poulTheme(brightness),
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(
        context,
      ).copyWith(disableAnimations: calm, accessibleNavigation: service),
      child: child!,
    ),
    home: PoulScaffold(
      appBar: AppBar(title: const Text('Semaine')),
      body: body,
    ),
  );
  Widget list() => PoulList(
    padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
    children: [for (var i = 0; i < 40; i++) row(i)],
  );
  double line(WidgetTester tester) =>
      tester.getRect(find.byType(AppBar)).bottom;
  Finder text(int i) => find.text('Ligne $i', skipOffstage: false);
  void scrollTo(WidgetTester tester, double offset) => tester
      .state<ScrollableState>(find.byType(Scrollable).first)
      .position
      .jumpTo(offset);

  testWidgets('a row takes off over the line, and lands when it comes back', (
    tester,
  ) async {
    usePhone(tester);
    await tester.pumpWidget(page(list()));
    final top = tester.getTopLeft(text(0)).dy;
    expect(top, greaterThan(line(tester) + 12));
    // The list ends there: « next page », on a keyboard or with a screen
    // reader, goes through all that can be read.
    expect(tester.getRect(find.byType(Scrollable).first).top, line(tester));
    // The sky goes from the line to the very top.
    final sky = tester.renderObject(
      find.ancestor(
        of: find.byType(PoulList),
        matching: find.byWidgetPredicate(
          (w) => w is CustomPaint && '${w.painter}'.contains('Sky'),
        ),
      ),
    );
    final height = line(tester);
    expect(
      sky,
      paints..rect(
        rect:
            Offset(0, -height) &
            Size(tester.getSize(find.byType(PoulList)).width, height),
      ),
    );
    await tester.tap(text(0));
    expect(taps, [0]);

    // Over the line by a little: still on the ground.
    scrollTo(tester, 12 + 10);
    await tester.pumpAndSettle();
    expect(find.text('Ligne 0').hitTestable(), findsOneWidget);
    await capture(tester, 'envol-1-au-sol');

    // Then it goes, by itself: the finger does not move any more.
    scrollTo(tester, 12 + 26);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 230));
    expect(tester.hasRunningAnimations, isTrue);
    await capture(tester, 'envol-2-decolle');
    await tester.pumpAndSettle();
    expect(find.text('Ligne 0').hitTestable(), findsNothing);
    expect(find.text('Ligne 1').hitTestable(), findsOneWidget);
    await capture(tester, 'envol-3-parti');

    scrollTo(tester, 0);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 170));
    await capture(tester, 'envol-4-atterrit');
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(text(0)).dy, top);
    await tester.tap(text(0));
    expect(taps, [0, 0]);
  });

  testWidgets('in the dark, in the middle of a long scroll', (tester) async {
    usePhone(tester);
    await tester.pumpWidget(page(list(), brightness: Brightness.dark));
    await tester.fling(find.byType(PoulList), const Offset(0, -300), 2500);
    await tester.pump(const Duration(milliseconds: 60));
    await tester.pump(const Duration(milliseconds: 60));
    await capture(tester, 'envol-5-sombre');
    await tester.pumpAndSettle();
  });

  /// The rows in the air that can be seen: how much each is turned.
  Iterable<double> inTheAir(WidgetTester tester) sync* {
    for (final layer in tester.layers.whereType<OpacityLayer>().toSet()) {
      if (layer.alpha! < 50) continue;
      if (layer.firstChild case final TransformLayer moved) {
        final m = moved.transform!.storage;
        final turn = atan2(m[1], m[0]).abs() * 180 / pi;
        if (turn >= 3) yield turn;
      }
    }
  }

  for (final speed in [300, 1000, 2500]) {
    testWidgets('at $speed pixels a second, rows are seen flying', (
      tester,
    ) async {
      usePhone(tester);
      await tester.pumpWidget(page(list()));
      final finger = await tester.startGesture(tester.getCenter(text(6)));
      await finger.moveBy(const Offset(0, -20));
      var frames = 0, seen = 0;
      for (var y = 0.0; y < 700; y += speed / 60) {
        await finger.moveBy(Offset(0, -speed / 60));
        await tester.pump(const Duration(microseconds: 16667));
        frames++;
        if (inTheAir(tester).isNotEmpty) seen++;
        if (seen == 6) await capture(tester, 'envol-9-a-$speed');
      }
      expect(seen / frames, greaterThan(.5));
      await finger.up();
      await tester.pumpAndSettle();
      expect(inTheAir(tester), isEmpty);
    });
  }

  testWidgets('flies with an accessibility service, and lands when reached', (
    tester,
  ) async {
    usePhone(tester);
    await tester.pumpWidget(page(list(), service: true));
    scrollTo(tester, 12 + 60.0 * 2 + 30);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(inTheAir(tester), isNotEmpty);
    await tester.pumpAndSettle();
    // Half over the line, it has gone; a screen reader brings it back whole.
    expect(text(2).hitTestable(), findsNothing);
    tester.renderObject(text(2)).showOnScreen();
    await tester.pumpAndSettle();
    expect(text(2).hitTestable(), findsOneWidget);
    expect(tester.getRect(text(2)).top, greaterThanOrEqualTo(line(tester)));
    // Once out of the page, it flies again like the others.
    scrollTo(tester, 400);
    await tester.pumpAndSettle();
    scrollTo(tester, 0);
    await tester.pumpAndSettle();
    scrollTo(tester, 12 + 60.0 * 2 + 30);
    await tester.pumpAndSettle();
    expect(text(2).hitTestable(), findsNothing);
  });

  testWidgets('a row is moved, also up to those above the line', (
    tester,
  ) async {
    usePhone(tester);
    final order = [for (var i = 0; i < 40; i++) i];
    await tester.pumpWidget(
      page(
        StatefulBuilder(
          builder: (context, refresh) => PoulReorderList(
            header: const Text('Ordre'),
            onReorderItem: (from, to) =>
                refresh(() => order.insert(to, order.removeAt(from))),
            children: [
              for (final i in order)
                SizedBox(key: ValueKey(i), height: 60, child: Text('Ligne $i')),
            ],
          ),
        ),
      ),
    );
    final position = tester
        .state<ScrollableState>(find.byType(Scrollable).first)
        .position;
    position.jumpTo(600);
    await tester.pumpAndSettle();
    final finger = await tester.startGesture(tester.getCenter(text(14)));
    await tester.pump(kLongPressTimeout + const Duration(milliseconds: 100));
    await finger.moveBy(const Offset(0, -40));
    await tester.pump();
    // Held at the line, the list comes down by itself, to its very top.
    await finger.moveTo(Offset(100, line(tester) + 5));
    for (var i = 0; i < 300; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(position.pixels, 0);
    await finger.moveBy(const Offset(0, 1));
    await tester.pump(const Duration(milliseconds: 300));
    await finger.up();
    await tester.pumpAndSettle();
    expect(order.indexOf(14), lessThan(2));
    expect(order.length, 40);
  });

  testWidgets('what is brought into view is whole, below the line', (
    tester,
  ) async {
    usePhone(tester);
    await tester.pumpWidget(page(list()));
    scrollTo(tester, 400);
    await tester.pumpAndSettle();
    final row3 = find.ancestor(
      of: text(3),
      matching: find.byType(PoulRow, skipOffstage: false),
    );
    await tester.ensureVisible(row3);
    await tester.pump();
    expect(tester.getTopLeft(row3).dy, line(tester));
    await tester.tap(text(3));
    expect(taps, [3]);
    await tester.pumpAndSettle();
  });

  testWidgets('a high card stays as long as it can be read', (tester) async {
    usePhone(tester);
    await tester.pumpWidget(
      page(
        PoulList(
          children: [row(0, height: 500), for (var i = 1; i < 30; i++) row(i)],
        ),
      ),
    );
    Finder card() => find.byType(PoulRow, skipOffstage: false).first;
    bool there() => tester.any(
      find
          .byWidget(tester.widget(card()))
          .hitTestable(at: const Alignment(0, .95)),
    );
    scrollTo(tester, 370);
    await tester.pumpAndSettle();
    expect(there(), isTrue);
    scrollTo(tester, 390);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
    // Its end flies: the title is not covered by the rest.
    await capture(tester, 'envol-8-haute');
    await tester.pumpAndSettle();
    expect(there(), isFalse);
  });

  testWidgets('the cards of a column go one by one', (tester) async {
    usePhone(tester);
    await tester.pumpWidget(
      page(
        PoulList(
          children: [
            FlyColumn(children: [for (var i = 0; i < 5; i++) row(i)]),
            for (var i = 5; i < 30; i++) row(i),
          ],
        ),
      ),
    );
    scrollTo(tester, 100);
    await tester.pumpAndSettle();
    expect(find.text('Ligne 1').hitTestable(), findsNothing);
    expect(find.text('Ligne 2').hitTestable(), findsOneWidget);
  });

  testWidgets('a field in which one writes does not fly away', (tester) async {
    usePhone(tester);
    await tester.pumpWidget(
      page(
        PoulList(
          children: [
            const TextField(key: ValueKey('champ')),
            for (var i = 0; i < 30; i++) row(i),
          ],
        ),
      ),
    );
    await tester.showKeyboard(find.byType(TextField));
    scrollTo(tester, 30);
    await tester.pumpAndSettle();
    expect(
      find.byType(TextField).hitTestable(at: const Alignment(0, .8)),
      findsOneWidget,
    );
    // Far away, the list keeps it: nothing breaks.
    scrollTo(tester, 1200);
    await tester.pumpAndSettle();
    scrollTo(tester, 0);
    await tester.pumpAndSettle();
    expect(find.byType(TextField).hitTestable(), findsOneWidget);
  });

  testWidgets('less motion: it only fades', (tester) async {
    usePhone(tester);
    await tester.pumpWidget(page(list(), calm: true));
    scrollTo(tester, 40);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    await capture(tester, 'envol-6-calme');
    await tester.pump(const Duration(milliseconds: 80));
    expect(tester.hasRunningAnimations, isFalse);
    expect(find.text('Ligne 0').hitTestable(), findsNothing);
  });

  testWidgets('under a field that stays, and in a sheet', (tester) async {
    usePhone(tester);
    await tester.pumpWidget(
      page(
        PoulAbove(
          above: const [
            Padding(padding: EdgeInsets.all(12), child: TextField()),
          ],
          child: PoulList.builder(
            itemCount: 1000,
            itemBuilder: (_, i) => row(i),
          ),
        ),
      ),
    );
    final field = tester.getRect(find.byType(TextField));
    expect(field.top, line(tester) + 12);
    expect(tester.getTopLeft(text(0)).dy, greaterThan(field.bottom + 12));
    expect(text(900), findsNothing);
    scrollTo(tester, 26);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    await capture(tester, 'envol-7-recherche');
    await tester.pumpAndSettle();
    expect(find.text('Ligne 0').hitTestable(), findsNothing);

    await tester.pumpWidget(MaterialApp(home: Material(child: list())));
    scrollTo(tester, 32);
    await tester.pumpAndSettle();
    expect(find.text('Ligne 0').hitTestable(), findsOneWidget);
  });
}
