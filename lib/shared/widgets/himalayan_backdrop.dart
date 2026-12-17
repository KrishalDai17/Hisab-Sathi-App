import 'package:flutter/material.dart';
import '../../core/theme/app_colors.dart';

/// Custom-painted Himalayan peaks and traditional Nepali tiered pagoda
/// temple silhouettes used on the Splash and Login headers.
class HimalayanBackdrop extends StatelessWidget {
  const HimalayanBackdrop({
    super.key,
    this.showPagodas = true,
    this.opacity = 1.0,
  });

  final bool showPagodas;
  final double opacity;

  @override
  Widget build(BuildContext context) {
    return Opacity(
      opacity: opacity,
      child: CustomPaint(
        painter: _HimalayanPainter(showPagodas: showPagodas),
        size: Size.infinite,
      ),
    );
  }
}

class _HimalayanPainter extends CustomPainter {
  const _HimalayanPainter({required this.showPagodas});

  final bool showPagodas;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    // Far misty ridge
    final farPath = Path()
      ..moveTo(0, h * 0.56)
      ..lineTo(w * 0.14, h * 0.36)
      ..lineTo(w * 0.28, h * 0.46)
      ..lineTo(w * 0.46, h * 0.22)
      ..lineTo(w * 0.64, h * 0.40)
      ..lineTo(w * 0.82, h * 0.26)
      ..lineTo(w, h * 0.42)
      ..lineTo(w, h)
      ..lineTo(0, h)
      ..close();

    canvas.drawPath(
      farPath,
      Paint()..color = AppColors.mountainFar.withValues(alpha: 0.55),
    );

    // Mid green mountain ridge
    final midPath = Path()
      ..moveTo(0, h * 0.64)
      ..lineTo(w * 0.20, h * 0.46)
      ..lineTo(w * 0.38, h * 0.58)
      ..lineTo(w * 0.58, h * 0.42)
      ..lineTo(w * 0.78, h * 0.55)
      ..lineTo(w, h * 0.48)
      ..lineTo(w, h)
      ..lineTo(0, h)
      ..close();

    canvas.drawPath(
      midPath,
      Paint()..color = AppColors.mountainMid.withValues(alpha: 0.72),
    );

    // Near forest hill fading into deep forest green
    final nearPath = Path()
      ..moveTo(0, h * 0.74)
      ..quadraticBezierTo(w * 0.25, h * 0.66, w * 0.52, h * 0.75)
      ..quadraticBezierTo(w * 0.78, h * 0.82, w, h * 0.70)
      ..lineTo(w, h)
      ..lineTo(0, h)
      ..close();

    final nearPaint = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [AppColors.mountainNear, AppColors.forestGreenDark],
      ).createShader(Rect.fromLTWH(0, h * 0.65, w, h * 0.35));
    canvas.drawPath(nearPath, nearPaint);

    if (showPagodas) {
      final pagodaPaint = Paint()..color = AppColors.pagodaSilhouette;
      _drawPagoda(canvas, pagodaPaint, Offset(w * 0.14, h * 0.88), w * 0.14);
      _drawPagoda(canvas, pagodaPaint, Offset(w * 0.34, h * 0.86), w * 0.11);
      _drawPagoda(canvas, pagodaPaint, Offset(w * 0.80, h * 0.87), w * 0.22);
    }
  }

  void _drawPagoda(Canvas canvas, Paint paint, Offset baseCenter, double scale) {
    final tiers = 3;
    var currentY = baseCenter.dy;

    // Base plinth
    canvas.drawRect(
      Rect.fromCenter(
        center: Offset(baseCenter.dx, currentY - scale * 0.08),
        width: scale * 0.72,
        height: scale * 0.16,
      ),
      paint,
    );
    currentY -= scale * 0.16;

    for (var i = 0; i < tiers; i++) {
      final factor = 1.0 - i * 0.22;
      final roofW = scale * factor;
      final roofH = scale * 0.14 * factor;
      final bodyW = roofW * 0.52;
      final bodyH = scale * 0.14 * factor;

      // Wall body
      canvas.drawRect(
        Rect.fromLTWH(
          baseCenter.dx - bodyW / 2,
          currentY - bodyH,
          bodyW,
          bodyH,
        ),
        paint,
      );
      currentY -= bodyH;

      // Swept Nepali pagoda roof
      final roof = Path()
        ..moveTo(baseCenter.dx - roofW * 0.55, currentY)
        ..quadraticBezierTo(
          baseCenter.dx - roofW * 0.30,
          currentY - roofH * 0.25,
          baseCenter.dx,
          currentY - roofH,
        )
        ..quadraticBezierTo(
          baseCenter.dx + roofW * 0.30,
          currentY - roofH * 0.25,
          baseCenter.dx + roofW * 0.55,
          currentY,
        )
        ..close();
      canvas.drawPath(roof, paint);
      currentY -= roofH * 0.72;
    }

    // Gajur pinnacle
    final spire = Path()
      ..moveTo(baseCenter.dx - scale * 0.03, currentY)
      ..lineTo(baseCenter.dx, currentY - scale * 0.18)
      ..lineTo(baseCenter.dx + scale * 0.03, currentY)
      ..close();
    canvas.drawPath(spire, paint);
  }

  @override
  bool shouldRepaint(covariant _HimalayanPainter oldDelegate) =>
      oldDelegate.showPagodas != showPagodas;
}
