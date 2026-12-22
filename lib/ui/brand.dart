import 'package:flutter/material.dart';

class WolfyMark extends StatelessWidget {
  const WolfyMark({super.key, this.size = 38});

  final double size;

  @override
  Widget build(BuildContext context) => SizedBox(
        width: size,
        height: size,
        child: CustomPaint(painter: _WolfPainter()),
      );
}

class _WolfPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final scale = size.width / 44;
    canvas.save();
    canvas.scale(scale);
    final outer = Paint()
      ..color = const Color(0xFFB9F34A)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    canvas.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(1, 1, 42, 42), const Radius.circular(13)), outer);

    final fill = Paint()..color = const Color(0xFFB9F34A);
    final face = Path()
      ..moveTo(8, 9)
      ..lineTo(18, 13)
      ..lineTo(22, 10)
      ..lineTo(26, 13)
      ..lineTo(36, 9)
      ..lineTo(33, 27)
      ..lineTo(22, 36)
      ..lineTo(11, 27)
      ..close();
    canvas.drawPath(face, fill);

    final cut = Paint()..color = const Color(0xFF101411);
    final leftEye = Path()
      ..moveTo(13, 20)
      ..lineTo(20, 21)
      ..lineTo(18, 24)
      ..lineTo(13, 23)
      ..close();
    final rightEye = Path()
      ..moveTo(24, 21)
      ..lineTo(31, 20)
      ..lineTo(31, 23)
      ..lineTo(26, 24)
      ..close();
    canvas
      ..drawPath(leftEye, cut)
      ..drawPath(rightEye, cut);
    final muzzle = Path()
      ..moveTo(18, 28)
      ..lineTo(22, 25)
      ..lineTo(26, 28)
      ..lineTo(22, 31)
      ..close();
    canvas.drawPath(muzzle, cut);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
