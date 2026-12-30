import 'package:flutter/material.dart';
import 'package:qr/qr.dart';

import '../theme/poul_theme.dart';

/// [data] as a QR code, always dark on white so that any camera reads it.
class PoulQr extends StatelessWidget {
  const PoulQr(this.data, {super.key, this.size = 260, required this.label});

  final String data;
  final double size;

  /// What it is, for screen readers.
  final String label;

  @override
  Widget build(BuildContext context) => Semantics(
    image: true,
    label: label,
    child: Container(
      width: size,
      height: size,
      padding: EdgeInsets.all(size / 14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: PoulColors.of(context).edge, width: 3),
      ),
      child: CustomPaint(painter: _QrPainter(data)),
    ),
  );
}

class _QrPainter extends CustomPainter {
  _QrPainter(this.data);
  final String data;
  late final _image = QrImage(
    QrCode(
      payload: QrPayload.fromString(data),
      errorCorrectLevel: QrErrorCorrectLevel.low,
    ),
  );

  @override
  void paint(Canvas canvas, Size size) {
    final n = _image.moduleCount, step = size.shortestSide / n;
    final path = Path();
    for (var y = 0; y < n; y++) {
      for (var x = 0; x < n; x++) {
        // A little wider than their cell: no light line between them.
        if (_image.isDark(y, x)) {
          path.addRect(Rect.fromLTWH(x * step, y * step, step + .3, step + .3));
        }
      }
    }
    canvas.drawPath(path, Paint()..color = PoulColors.navy);
  }

  @override
  bool shouldRepaint(_QrPainter old) => old.data != data;
}
