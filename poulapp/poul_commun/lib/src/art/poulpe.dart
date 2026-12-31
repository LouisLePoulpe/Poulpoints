import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

import 'look.dart';
import 'poulpe_art.g.dart';

/// The apps of the family. One octopus, one head each.
enum PoulApp {
  plan('Plan', 'org.poulapp.poulplan', 'Mon agenda', 'poulplan'),
  points('Points', 'org.poulapp.poulpoints', 'Mes tâches', 'poulpoints'),
  pitance('Pitance', 'fr.poulpitance.app', 'Repas et courses', 'poulpitance'),
  pecule('Pécule', 'fr.louislepoulpe.mescomptes', 'Mes comptes', 'poulpecule'),
  pause('Pause', 'fr.louis.focus', 'Mes limites'),
  picto('Picto', 'org.poulapp.poulpicto', 'Mes notes', 'poulpicto');

  const PoulApp(this.suffix, this.packageName, this.purpose, [this.command]);

  /// Name after « Poul ».
  final String suffix;

  /// Android identifier; null for an app that does not exist yet.
  final String? packageName;
  final String purpose;

  /// Its launcher on a computer; null when it is for phones only.
  final String? command;

  String get label => 'Poul$suffix';
}

/// The octopus of an app; the plain family one without [app].
class Poulpe extends StatelessWidget {
  const Poulpe(
    this.app, {
    super.key,
    this.size = 52,
    this.asleep = false,
    this.semanticLabel,
  });

  final PoulApp? app;
  final double size;
  final bool asleep;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final name = asleep ? 'pauseAsleep' : app?.name ?? 'base';
    // Lips become a blur in the smallest sizes.
    final small = size < 24 && smallArt.containsKey(name);
    return _Art(
      id: small ? 'small.$name' : name,
      layers: () => small ? smallArt[name]! : appArt[name]!,
      colors: _family,
      view: const Rect.fromLTWH(60, 40, 1134, 1134),
      size: size,
      semanticLabel: semanticLabel,
    );
  }
}

/// Somebody's own octopus.
class PersonPoulpe extends StatelessWidget {
  const PersonPoulpe(
    this.look, {
    super.key,
    this.size = 52,
    this.semanticLabel,
  });

  final PoulpeLook look;
  final double size;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final body = bodyColors[look[LookPart.color]]!;
    return _Art(
      id: 'person.${look.encode()}',
      layers: () => look.layers,
      colors: {
        ..._family,
        'b': _hex(body[1]),
        'o': _hex(body[2]),
        'm': _hex(body[3]),
        'h': _hex(hairColors[look[LookPart.hairColor]]![1]),
      },
      view: const Rect.fromLTWH(-66, -170, 1386, 1386),
      size: size,
      semanticLabel: semanticLabel,
    );
  }
}

/// Colour of a body or of hair, for the workshop.
Color lookColor(LookPart part, String id) =>
    _hex(part == LookPart.color ? bodyColors[id]![1] : hairColors[id]![1]);

Color _hex(String code) =>
    Color(0xFF000000 | int.parse(code.substring(1), radix: 16));

final _family = {
  'b': _hex('#54B9FF'),
  'o': _hex('#0B2559'),
  'm': _hex('#FFB0A8'),
  'a': _hex('#FFD04A'),
  'w': _hex('#FFFFFF'),
  'h': _hex('#0B2559'),
};

class _Art extends StatelessWidget {
  const _Art({
    required this.id,
    required this.layers,
    required this.colors,
    required this.view,
    required this.size,
    this.semanticLabel,
  });

  final String id;
  final List<String> Function() layers;
  final Map<String, Color> colors;
  final Rect view;
  final double size;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final picture = CustomPaint(
      size: Size.square(size),
      painter: _ArtPainter(this),
    );
    return semanticLabel == null
        ? ExcludeSemantics(child: picture)
        : Semantics(label: semanticLabel, image: true, child: picture);
  }

  /// Drawn once, then only scaled: lists show many of them.
  static final _pictures = <String, ui.Picture>{};

  ui.Picture get picture {
    final known = _pictures.remove(id);
    if (known != null) return _pictures[id] = known;
    if (_pictures.length >= 60) {
      _pictures.remove(_pictures.keys.first)!.dispose();
    }
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    for (final layer in layers()) {
      final [fill, stroke, width, path, clip] = layer.split('|');
      if (clip.isNotEmpty) {
        canvas
          ..save()
          ..clipPath(parsePath(clip));
      }
      final shape = parsePath(path)..fillType = PathFillType.evenOdd;
      if (fill.isNotEmpty) {
        canvas.drawPath(shape, Paint()..color = colors[fill]!);
      }
      if (stroke.isNotEmpty) {
        canvas.drawPath(
          shape,
          Paint()
            ..color = colors[stroke]!
            ..style = PaintingStyle.stroke
            ..strokeWidth = double.parse(width)
            ..strokeCap = StrokeCap.round
            ..strokeJoin = StrokeJoin.round,
        );
      }
      if (clip.isNotEmpty) canvas.restore();
    }
    return _pictures[id] = recorder.endRecording();
  }
}

class _ArtPainter extends CustomPainter {
  _ArtPainter(this.art);
  final _Art art;

  @override
  void paint(Canvas canvas, Size size) {
    canvas
      ..save()
      ..scale(size.width / art.view.width)
      ..translate(-art.view.left, -art.view.top)
      ..drawPicture(art.picture)
      ..restore();
  }

  @override
  bool shouldRepaint(_ArtPainter old) => old.art.id != art.id;
}

final _tokens = RegExp(r'[MLCQAZ]|-?\d+(?:\.\d+)?');

/// Reads the paths written by `dessins/exporter.py`: absolute M L C Q A Z.
@visibleForTesting
Path parsePath(String text) {
  final path = Path();
  final tokens = [for (final m in _tokens.allMatches(text)) m[0]!];
  var i = 0;
  double n() => double.parse(tokens[i++]);
  while (i < tokens.length) {
    switch (tokens[i++]) {
      case 'M':
        path.moveTo(n(), n());
      case 'L':
        path.lineTo(n(), n());
      case 'C':
        path.cubicTo(n(), n(), n(), n(), n(), n());
      case 'Q':
        path.quadraticBezierTo(n(), n(), n(), n());
      case 'A':
        final radius = Radius.elliptical(n(), n());
        final rotation = n();
        final large = n() == 1, clockwise = n() == 1;
        path.arcToPoint(
          Offset(n(), n()),
          radius: radius,
          rotation: rotation,
          largeArc: large,
          clockwise: clockwise,
        );
      case 'Z':
        path.close();
      case final other:
        throw FormatException('Unknown command', other);
    }
  }
  return path;
}
