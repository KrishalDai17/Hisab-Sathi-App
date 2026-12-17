import 'package:flutter/material.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';

/// Vector-style flat illustration card matching the reference Onboarding screen:
/// sage green backdrop, Nepali user holding a phone, floating rupee card,
/// microphone badge, and growth mini-chart.
class OnboardingIllustration extends StatelessWidget {
  const OnboardingIllustration({
    super.key,
    required this.slideIndex,
  });

  final int slideIndex;

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 190, maxHeight: 310),
      child: Container(
        width: double.infinity,
        decoration: BoxDecoration(
          color: AppColors.mintTint,
          borderRadius: BorderRadius.circular(AppSpacing.radiusLg),
        ),
        clipBehavior: Clip.antiAlias,
        child: Stack(
          alignment: Alignment.center,
          children: [
            // Soft circular aura behind character
            Positioned(
              top: 24,
              child: Container(
                width: 210,
                height: 210,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: AppColors.mintBorder.withValues(alpha: 0.45),
                ),
              ),
            ),
            // Center stylized character & phone scene
            Positioned.fill(
              child: CustomPaint(
                painter: _CompanionScenePainter(slideIndex: slideIndex),
              ),
            ),
            // Floating top-left banknote/ledger badge
            Positioned(
              top: 22,
              left: 22,
              child: _FloatingBadge(
                color: AppColors.forestGreen,
                icon: slideIndex == 1
                    ? Icons.storefront_rounded
                    : Icons.payments_outlined,
                iconColor: AppColors.surfaceWhite,
                size: 46,
              ),
            ),
            // Floating top-right voice microphone badge
            Positioned(
              top: 38,
              right: 24,
              child: _FloatingBadge(
                color: AppColors.leafGreen,
                icon: slideIndex == 3
                    ? Icons.cloud_done_outlined
                    : Icons.mic_rounded,
                iconColor: AppColors.surfaceWhite,
                size: 44,
                isCircle: true,
              ),
            ),
            // Floating bottom-right mini analytics card
            Positioned(
              bottom: 20,
              right: 20,
              child: Container(
                constraints: const BoxConstraints(minWidth: 100),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: AppColors.surfaceWhite,
                  borderRadius: BorderRadius.circular(14),
                  boxShadow: AppSpacing.cardShadow,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 8,
                          height: 8,
                          decoration: const BoxDecoration(
                            color: AppColors.leafGreen,
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 6),
                        const Text(
                          'Savings',
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w600,
                            color: AppColors.textPrimary,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    SizedBox(
                      height: 24,
                      width: 80,
                      child: CustomPaint(painter: _MiniSparklinePainter()),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _FloatingBadge extends StatelessWidget {
  const _FloatingBadge({
    required this.color,
    required this.icon,
    required this.iconColor,
    required this.size,
    this.isCircle = false,
  });

  final Color color;
  final IconData icon;
  final Color iconColor;
  final double size;
  final bool isCircle;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: color,
        shape: isCircle ? BoxShape.circle : BoxShape.rectangle,
        borderRadius: isCircle ? null : BorderRadius.circular(12),
        boxShadow: [
          BoxShadow(
            color: color.withValues(alpha: 0.25),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Icon(icon, color: iconColor, size: size * 0.52),
    );
  }
}

class _CompanionScenePainter extends CustomPainter {
  const _CompanionScenePainter({required this.slideIndex});

  final int slideIndex;

  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width * 0.48;
    final bottomY = size.height;

    // Subtle ground hills
    final hillPaint = Paint()
      ..color = AppColors.mintBorder.withValues(alpha: 0.65);
    final hill = Path()
      ..moveTo(0, bottomY)
      ..lineTo(0, bottomY - 40)
      ..quadraticBezierTo(size.width * 0.35, bottomY - 68, size.width, bottomY - 32)
      ..lineTo(size.width, bottomY)
      ..close();
    canvas.drawPath(hill, hillPaint);

    // Torso (emerald green shirt)
    final shirtPaint = Paint()..color = AppColors.forestGreenLight;
    final torso = Path()
      ..moveTo(cx - 56, bottomY)
      ..quadraticBezierTo(cx - 52, bottomY - 108, cx - 22, bottomY - 122)
      ..lineTo(cx + 22, bottomY - 122)
      ..quadraticBezierTo(cx + 52, bottomY - 108, cx + 56, bottomY)
      ..close();
    canvas.drawPath(torso, shirtPaint);

    // Neck
    final skinPaint = Paint()..color = const Color(0xFFE8B088);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: Offset(cx, bottomY - 128),
          width: 24,
          height: 26,
        ),
        const Radius.circular(10),
      ),
      skinPaint,
    );

    // Head
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(cx, bottomY - 166),
        width: 58,
        height: 68,
      ),
      skinPaint,
    );

    // Hair
    final hairPaint = Paint()..color = const Color(0xFF1F2723);
    final hair = Path()
      ..moveTo(cx - 30, bottomY - 168)
      ..quadraticBezierTo(cx - 34, bottomY - 208, cx, bottomY - 208)
      ..quadraticBezierTo(cx + 34, bottomY - 206, cx + 28, bottomY - 168)
      ..quadraticBezierTo(cx + 12, bottomY - 186, cx - 8, bottomY - 182)
      ..quadraticBezierTo(cx - 22, bottomY - 180, cx - 30, bottomY - 168)
      ..close();
    canvas.drawPath(hair, hairPaint);

    // Eyes & friendly smile
    final featurePaint = Paint()
      ..color = const Color(0xFF1F2723)
      ..style = PaintingStyle.fill;
    canvas.drawCircle(Offset(cx - 10, bottomY - 166), 3, featurePaint);
    canvas.drawCircle(Offset(cx + 10, bottomY - 166), 3, featurePaint);

    final smilePaint = Paint()
      ..color = const Color(0xFF7B3E2B)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.4
      ..strokeCap = StrokeCap.round;
    final smile = Path()
      ..moveTo(cx - 8, bottomY - 150)
      ..quadraticBezierTo(cx, bottomY - 144, cx + 9, bottomY - 150);
    canvas.drawPath(smile, smilePaint);

    // Smartphone held in right hand
    final phoneRect = RRect.fromRectAndRadius(
      Rect.fromLTWH(cx + 38, bottomY - 140, 38, 66),
      const Radius.circular(8),
    );
    canvas.drawRRect(phoneRect, Paint()..color = const Color(0xFF1E2925));
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(cx + 42, bottomY - 133, 30, 50),
        const Radius.circular(4),
      ),
      Paint()..color = AppColors.surfaceWhite,
    );
    // Mini green card inside phone screen
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(cx + 45, bottomY - 129, 24, 14),
        const Radius.circular(3),
      ),
      Paint()..color = AppColors.forestGreen,
    );

    // Hand holding phone
    canvas.drawCircle(Offset(cx + 42, bottomY - 96), 10, skinPaint);
  }

  @override
  bool shouldRepaint(covariant _CompanionScenePainter oldDelegate) =>
      oldDelegate.slideIndex != slideIndex;
}

class _MiniSparklinePainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..moveTo(0, size.height * 0.85)
      ..lineTo(size.width * 0.25, size.height * 0.62)
      ..lineTo(size.width * 0.50, size.height * 0.72)
      ..lineTo(size.width * 0.75, size.height * 0.30)
      ..lineTo(size.width, size.height * 0.12);

    canvas.drawPath(
      path,
      Paint()
        ..color = AppColors.leafGreen
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.4
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
