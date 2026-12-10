import 'package:flutter/material.dart';

class AppColors {
  const AppColors._();

  static const Color bg = Color(0xFF07090E);
  static const Color surface = Color(0xFF0F172A);
  static const Color surfaceDark = Color(0xFF020617);
  static const Color border = Color(0xFF1E293B);
  static const Color borderLight = Color(0xFF334155);
  static const Color amber = Color(0xFFF59E0B);
  static const Color amberLight = Color(0xFFFBBF24);
  static const Color orange = Color(0xFFEA580C);
  static const Color indigo = Color(0xFF6366F1);
  static const Color violet = Color(0xFF7C3AED);
  static const Color emerald = Color(0xFF10B981);
  static const Color red = Color(0xFFEF4444);
  static const Color textPrimary = Color(0xFFF8FAFC);
  static const Color textSecondary = Color(0xFF94A3B8);
  static const Color textMuted = Color(0xFF64748B);
}

class ProntoFixMark extends StatelessWidget {
  const ProntoFixMark({super.key, this.size = 40});

  final double size;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(painter: _ProntoFixMarkPainter()),
    );
  }
}

class _ProntoFixMarkPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final sx = size.width / 512.0;
    final sy = size.height / 512.0;
    canvas.save();
    canvas.scale(sx, sy);

    final bgRect = RRect.fromRectAndRadius(
      const Rect.fromLTWH(20, 20, 472, 472),
      const Radius.circular(112),
    );
    final bgPaint = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xFF151C2C), Color(0xFF080C14)],
      ).createShader(const Rect.fromLTWH(20, 20, 472, 472));
    canvas.drawRRect(bgRect, bgPaint);

    final borderRect = RRect.fromRectAndRadius(
      const Rect.fromLTWH(23, 23, 466, 466),
      const Radius.circular(109),
    );
    final borderPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 8
      ..color = const Color(0xFF28354D);
    canvas.drawRRect(borderRect, borderPaint);

    final pPath = Path()
      ..moveTo(156, 120)
      ..lineTo(292, 120)
      ..arcToPoint(
        const Offset(292, 296),
        radius: const Radius.circular(88),
        clockwise: true,
      )
      ..lineTo(248, 296)
      ..quadraticBezierTo(236, 296, 236, 284)
      ..lineTo(236, 248)
      ..quadraticBezierTo(236, 236, 248, 236)
      ..lineTo(290, 236)
      ..arcToPoint(
        const Offset(290, 180),
        radius: const Radius.circular(28),
        clockwise: false,
      )
      ..lineTo(214, 180)
      ..quadraticBezierTo(206, 180, 206, 188)
      ..lineTo(206, 378)
      ..quadraticBezierTo(206, 392, 192, 392)
      ..lineTo(156, 392)
      ..quadraticBezierTo(142, 392, 142, 378)
      ..lineTo(142, 134)
      ..quadraticBezierTo(142, 120, 156, 120)
      ..close();

    final amberPaint = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xFFFBBF24), Color(0xFFF59E0B), Color(0xFFD97706)],
      ).createShader(const Rect.fromLTWH(142, 120, 240, 272));
    canvas.drawPath(pPath, amberPaint);

    final barRect = RRect.fromRectAndRadius(
      const Rect.fromLTWH(236, 338, 136, 54),
      const Radius.circular(13),
    );
    canvas.drawRRect(barRect, Paint()..color = const Color(0xFFF8FAFC));

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
