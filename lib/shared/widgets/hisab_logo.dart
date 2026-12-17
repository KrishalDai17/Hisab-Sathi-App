import 'package:flutter/material.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_typography.dart';

/// Brand emblem for Hisab Sathi: ascending 4-bar growth chart with
/// an upward curve arrow and two sprouting leaves.
class HisabLogo extends StatelessWidget {
  const HisabLogo({
    super.key,
    this.iconSize = 72,
    this.showWordmark = true,
    this.wordmarkFontSize = 30,
  });

  final double iconSize;
  final bool showWordmark;
  final double wordmarkFontSize;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          width: iconSize,
          height: iconSize,
          child: CustomPaint(painter: _HisabLogoPainter()),
        ),
        if (showWordmark) ...[
          const SizedBox(height: 10),
          Text(
            'Hisab Sathi',
            style: AppTypography.headlineLarge.copyWith(
              fontSize: wordmarkFontSize,
              color: AppColors.forestGreenDark,
              letterSpacing: -0.5,
            ),
          ),
        ],
      ],
    );
  }
}

class _HisabLogoPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    final barPaint = Paint()
      ..color = AppColors.forestGreenDark
      ..style = PaintingStyle.fill;

    // Four ascending bars anchored near bottom
    final barWidth = w * 0.14;
    final gap = w * 0.055;
    final startX = w * 0.14;
    final baselineY = h * 0.90;
    final heights = [0.22, 0.34, 0.46, 0.62];

    for (var i = 0; i < heights.length; i++) {
      final left = startX + i * (barWidth + gap);
      final barHeight = h * heights[i];
      final rect = RRect.fromRectAndCorners(
        Rect.fromLTWH(left, baselineY - barHeight, barWidth, barHeight),
        topLeft: Radius.circular(w * 0.04),
        topRight: Radius.circular(w * 0.04),
      );
      canvas.drawRRect(rect, barPaint);
    }

    // Curved upward arrow sweeping across the bars
    final arrowPaint = Paint()
      ..color = AppColors.forestGreen
      ..style = PaintingStyle.stroke
      ..strokeWidth = w * 0.065
      ..strokeCap = StrokeCap.round;

    final curvePath = Path()
      ..moveTo(w * 0.14, h * 0.58)
      ..quadraticBezierTo(w * 0.44, h * 0.44, w * 0.66, h * 0.18);
    canvas.drawPath(curvePath, arrowPaint);

    // Arrowhead
    final headPaint = Paint()
      ..color = AppColors.forestGreen
      ..style = PaintingStyle.fill;
    final headPath = Path()
      ..moveTo(w * 0.72, h * 0.11)
      ..lineTo(w * 0.56, h * 0.16)
      ..lineTo(w * 0.69, h * 0.27)
      ..close();
    canvas.drawPath(headPath, headPaint);

    // Two vibrant green leaves sprouting at top right
    final leafPaint = Paint()
      ..color = AppColors.leafGreen
      ..style = PaintingStyle.fill;

    // Larger upper-right leaf
    final rightLeaf = Path()
      ..moveTo(w * 0.72, h * 0.24)
      ..quadraticBezierTo(w * 0.76, h * 0.04, w * 0.94, h * 0.05)
      ..quadraticBezierTo(w * 0.91, h * 0.23, w * 0.72, h * 0.24)
      ..close();
    canvas.drawPath(rightLeaf, leafPaint);

    // Smaller left leaf
    final leftLeaf = Path()
      ..moveTo(w * 0.72, h * 0.24)
      ..quadraticBezierTo(w * 0.55, h * 0.08, w * 0.46, h * 0.15)
      ..quadraticBezierTo(w * 0.54, h * 0.28, w * 0.72, h * 0.24)
      ..close();
    canvas.drawPath(leftLeaf, leafPaint);

    // Subtle midrib vein on right leaf
    final veinPaint = Paint()
      ..color = AppColors.surfaceWhite.withValues(alpha: 0.45)
      ..style = PaintingStyle.stroke
      ..strokeWidth = w * 0.018
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(
      Offset(w * 0.74, h * 0.22),
      Offset(w * 0.88, h * 0.10),
      veinPaint,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
