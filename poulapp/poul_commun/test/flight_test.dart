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
  }) => MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: poulTheme(brightness),
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context).copyWith(disableAnimations: calm),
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

  testWidgets('scrolled fast, nothing hides the title', (tester) async {
    usePhone(tester);
    await tester.pumpWidget(page(list()));
    scrollTo(tester, 12 + 60.0 * 4);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 40));
    expect(tester.hasRunningAnimations, isTrue);
    await capture(tester, 'envol-9-vite');
    // Four rows fly; the two that are far over the line do not show any more.
    // (The layers of Flutter's page transitions are opaque.)
    final seen = [
      for (final layer in tester.layers.whereType<OpacityLayer>())
        if (layer.alpha! < 255) layer.alpha!,
    ]..sort();
    expect(seen, [0, 0, inInclusiveRange(1, 80), greaterThan(150)]);
    await tester.pumpAndSettle();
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
