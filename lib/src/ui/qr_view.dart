import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:qr/qr.dart';

/// The most a QR code can hold, in bytes.
const kMaxQrBytes = 2953;

/// The QR code for [text], or null when it is empty or too long for one.
QrImage? qrImageOf(String text) {
  final length = utf8.encode(text).length;
  if (length == 0 || length > kMaxQrBytes) return null;
  try {
    return QrImage(
      QrCode.fromData(
        data: text,
        // Short ones can afford to survive a smudge or a poor camera.
        errorCorrectLevel: length < 600
            ? QrErrorCorrectLevel.M
            : QrErrorCorrectLevel.L,
      ),
    );
  } on InputTooLongException {
    return null;
  }
}

/// [text] as a QR code: always dark on white with a white margin, whatever
/// the theme, as cameras expect it.
class QrView extends StatelessWidget {
  const QrView({super.key, required this.text, required this.tooLong});

  final String text;

  /// Shown when there is more text than a code can hold.
  final Widget tooLong;

  @override
  Widget build(BuildContext context) {
    final image = qrImageOf(text);
    if (image == null) return tooLong;
    return Semantics(
      container: true,
      image: true,
      label: 'QR code of the text',
      child: AspectRatio(
        aspectRatio: 1,
        child: CustomPaint(painter: _QrPainter(image)),
      ),
    );
  }
}

class _QrPainter extends CustomPainter {
  const _QrPainter(this.image);

  final QrImage image;

  /// Blank modules around the code, which readers need to find it.
  static const _margin = 4;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(
      Offset.zero & size,
      Paint()..color = const Color(0xFFFFFFFF),
    );
    final count = image.moduleCount;
    final module = size.shortestSide / (count + _margin * 2);
    final dark = Paint()
      ..color = const Color(0xFF000000)
      // Smoothed edges would leave pale lines between the modules.
      ..isAntiAlias = false;
    for (var row = 0; row < count; row++) {
      for (var column = 0; column < count; column++) {
        if (!image.isDark(row, column)) continue;
        canvas.drawRect(
          Rect.fromLTWH(
            (column + _margin) * module,
            (row + _margin) * module,
            module,
            module,
          ),
          dark,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_QrPainter oldDelegate) => oldDelegate.image != image;
}
