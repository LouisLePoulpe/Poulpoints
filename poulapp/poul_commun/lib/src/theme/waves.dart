import 'dart:math';

import 'package:flutter/material.dart';

/// Bottom of the headers: a row of waves, like the ball tentacles.
///
/// The waves stay inside the box, so that nothing below is ever hidden.
class WaveBorder extends ShapeBorder {
  const WaveBorder({required this.edge, this.width = 2.5});

  final Color edge;
  final double width;

  static const depth = 15.0;

  @override
  EdgeInsetsGeometry get dimensions => EdgeInsets.zero;

  Path _waves(Rect rect, {required bool closed}) {
    final count = max(1, (rect.width / 40).round());
    final radius = rect.width / count / 2;
    final y = rect.bottom - depth;
    // Up to the middle of the stroke: it must not be cut.
    final height = depth - width / 2;
    final path = Path()..moveTo(rect.right, y);
    for (var i = 1; i <= count; i++) {
      path.arcToPoint(
        Offset(rect.right - 2 * radius * i, y),
        radius: Radius.elliptical(radius, height),
      );
    }
    if (closed) {
      path
        ..lineTo(rect.left, rect.top)
        ..lineTo(rect.right, rect.top)
        ..close();
    }
    return path;
  }

  @override
  Path getInnerPath(Rect rect, {TextDirection? textDirection}) =>
      _waves(rect, closed: true);
  @override
  Path getOuterPath(Rect rect, {TextDirection? textDirection}) =>
      _waves(rect, closed: true);

  @override
  void paint(Canvas canvas, Rect rect, {TextDirection? textDirection}) =>
      canvas.drawPath(
        _waves(rect, closed: false),
        Paint()
          ..color = edge
          ..style = PaintingStyle.stroke
          ..strokeWidth = width
          ..strokeJoin = StrokeJoin.round,
      );

  @override
  ShapeBorder scale(double t) => WaveBorder(edge: edge, width: width * t);
  @override
  bool operator ==(Object other) =>
      other is WaveBorder && other.edge == edge && other.width == width;
  @override
  int get hashCode => Object.hash(edge, width);
}
