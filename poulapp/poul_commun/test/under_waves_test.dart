import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:poul_commun/poul_commun.dart';
import 'package:poul_commun/testing.dart';

void main() {
  setUpAll(loadPoulFonts);

  Widget page(Widget body) => MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: poulTheme(Brightness.light),
    home: Scaffold(
      appBar: AppBar(title: const Text('Semaine')),
      body: body,
    ),
  );
  List<Widget> rows() => [
    for (var i = 0; i < 40; i++)
      SizedBox(
        height: 50,
        child: ColoredBox(color: Colors.amber, child: Text('$i')),
      ),
  ];

  testWidgets('a list starts below the waves and scrolls under them', (
    tester,
  ) async {
    usePhone(tester);
    await tester.pumpWidget(
      page(PoulList(padding: const EdgeInsets.only(top: 12), children: rows())),
    );
    final header = tester.getRect(find.byType(AppBar)).bottom;
    expect(
      tester.getRect(find.byType(CustomScrollView)).top,
      header - WaveBorder.depth,
    );
    expect(
      tester.getRect(find.byType(CustomScrollView)).bottom,
      tester.getRect(find.byType(Scaffold)).bottom,
    );
    expect(tester.getTopLeft(find.text('0')).dy, header + 12);

    await tester.drag(find.byType(CustomScrollView), const Offset(0, -45));
    await tester.pump();
    await capture(tester, 'vagues-defilement');

    // Brought back into view, a row is whole, not half under the waves.
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -400));
    await tester.pump();
    await tester.ensureVisible(find.text('3', skipOffstage: false));
    await tester.pump();
    expect(tester.getTopLeft(find.text('3')).dy, greaterThanOrEqualTo(header));
  });

  testWidgets('a list under something else keeps its place', (tester) async {
    usePhone(tester);
    await tester.pumpWidget(
      page(PoulList(underHeader: false, children: rows())),
    );
    expect(
      tester.getRect(find.byType(CustomScrollView)).top,
      tester.getRect(find.byType(AppBar)).bottom,
    );
    expect(find.byType(UnderWaves), findsNothing);
  });

  testWidgets('a long list is built as it goes', (tester) async {
    usePhone(tester);
    await tester.pumpWidget(
      page(
        PoulList.builder(
          itemCount: 1000,
          itemBuilder: (_, i) => SizedBox(height: 50, child: Text('$i')),
        ),
      ),
    );
    expect(find.text('0'), findsOneWidget);
    expect(find.text('900'), findsNothing);
  });
}
