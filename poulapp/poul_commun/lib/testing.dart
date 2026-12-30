/// Pour les tests des applis : vraies polices et captures d'écran.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// Without it, tests draw every letter as a box.
Future<void> loadPoulFonts() async {
  final config = File('.dart_tool/package_config.json').absolute;
  final packages =
      (jsonDecode(config.readAsStringSync()) as Map)['packages'] as List;
  final here = packages.cast<Map>().firstWhere(
    (p) => p['name'] == 'poul_commun',
  );
  final root = config.uri.resolve('${here['rootUri']}/');
  final sdk =
      Platform.environment['FLUTTER_ROOT'] ??
      '${Platform.environment['HOME']}/flutter';
  Future<ByteData> read(Uri file) async =>
      ByteData.sublistView(await File.fromUri(file).readAsBytes());
  for (final (family, file) in [
    ('packages/poul_commun/Fredoka', root.resolve('fonts/Fredoka.ttf')),
    ('packages/poul_commun/Nunito', root.resolve('fonts/Nunito.ttf')),
    (
      'MaterialIcons',
      Uri.file(
        '$sdk/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
      ),
    ),
  ]) {
    await (FontLoader(family)..addFont(read(file))).load();
  }
}

/// A phone screen: 390 x 844, like the drawings.
void usePhone(
  WidgetTester tester, {
  Size size = const Size(390, 844),
  double ratio = 2,
}) {
  tester.view
    ..physicalSize = size * ratio
    ..devicePixelRatio = ratio;
  addTearDown(tester.view.reset);
}

/// Writes what is on screen to [name].png in the folder of the variable
/// CAPTURES; does nothing without it.
Future<void> capture(WidgetTester tester, String name) async {
  final folder = Platform.environment['CAPTURES'];
  if (folder == null) return;
  final view = tester.binding.renderViews.first;
  await tester.runAsync(() async {
    final layer = view.debugLayer! as OffsetLayer;
    final image = await layer.toImage(
      Offset.zero & view.size * tester.view.devicePixelRatio,
    );
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    File('$folder/$name.png')
      ..parent.createSync(recursive: true)
      ..writeAsBytesSync(bytes!.buffer.asUint8List());
  });
}
