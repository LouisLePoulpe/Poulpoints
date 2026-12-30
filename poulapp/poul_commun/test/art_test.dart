import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:poul_commun/poul_commun.dart';
import 'package:poul_commun/src/art/poulpe.dart' show parsePath;
import 'package:poul_commun/src/art/poulpe_art.g.dart';

void main() {
  test('every drawing can be read', () {
    for (final layers in [
      ...appArt.values,
      ...smallArt.values,
      ...personArt.values,
    ]) {
      for (final layer in layers) {
        final [_, _, _, path, clip] = layer.split('|');
        expect(parsePath(path).getBounds().isEmpty && path.isEmpty, isFalse);
        if (clip.isNotEmpty) parsePath(clip);
      }
    }
  });

  test('same layers as the drawings, for looks taken at random', () async {
    final cases =
        jsonDecode(File('../../dessins/references.json').readAsStringSync())
            as List;
    for (final c in cases.cast<Map<String, dynamic>>()) {
      final look = PoulpeLook((c['look'] as Map).cast());
      final result = await Process.start('sha256sum', []);
      result.stdin.add(utf8.encode(look.layers.join('\n')));
      await result.stdin.close();
      final sum = (await result.stdout.transform(utf8.decoder).join())
          .split(' ')
          .first;
      expect(sum, c['layers'], reason: look.encode());
    }
  }, skip: !File('../../dessins/references.json').existsSync());

  test('a choice made with a newer app is kept, and drawn as the default', () {
    final look = PoulpeLook.decode('hair=antennas;color=coral;wings=big');
    expect(look[LookPart.hair], 'none');
    expect(look[LookPart.color], 'coral');
    final changed = look.change(LookPart.eyes, 'wink');
    expect(changed.encode(), 'color=coral;eyes=wink;hair=antennas;wings=big');
    expect(PoulpeLook.decode(changed.encode()), changed);
    expect(PoulpeLook.decode(null).layers, const PoulpeLook().layers);
  });

  test('at random: always a look that can be drawn', () {
    for (var seed = 0; seed < 300; seed++) {
      final look = PoulpeLook.random(Random(seed));
      expect(look.layers.length, greaterThan(5));
      for (final part in LookPart.values) {
        expect(PoulpeLook.idsOf(part), contains(look[part]));
        expect(PoulpeLook.labelOf(part, look[part]), isNotEmpty);
      }
    }
  });

  testWidgets('an octopus has a size and, if wanted, a name', (tester) async {
    await tester.pumpWidget(
      const Directionality(
        textDirection: TextDirection.ltr,
        child: Center(
          child: Poulpe(PoulApp.plan, size: 40, semanticLabel: 'PoulPlan'),
        ),
      ),
    );
    expect(tester.getSize(find.byType(Poulpe)), const Size(40, 40));
    expect(find.bySemanticsLabel('PoulPlan'), findsOneWidget);
  });
}
