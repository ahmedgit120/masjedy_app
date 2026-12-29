import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

/// Midnight shield (Ahmed's approved option 1, 2026-12-27): the
/// first screen over a locked app on both platforms. App logo,
/// no prayer name, no unlock countdown. «دخول / Enter» opens
/// Masjedy's rich themed lock screen; «إغلاق / Close» closes the
/// locked app. Android draws this natively in its overlay and
/// iOS maps it onto Apple's ShieldConfiguration fields (same
/// logo, midnight background, title, subtitle and buttons); this
/// widget is the shared design reference and screenshot source.
class AppLockShieldScreen extends StatelessWidget {
  const AppLockShieldScreen({
    super.key,
    this.onEnter,
    this.onClose,
  });

  final VoidCallback? onEnter;
  final VoidCallback? onClose;

  static const backgroundTop = Color(0xFF071426);
  static const backgroundBottom = Color(0xFF030B18);
  static const accent = Color(0xFF0E9488);
  static const muted = Color(0xFFA9BDD3);
  static const closeBackground = Color(0xFF1B2739);

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [backgroundTop, backgroundBottom],
        ),
      ),
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(36, 24, 36, 28),
          child: Column(
            children: [
              Expanded(
                child: SingleChildScrollView(
                  child: Column(
                    children: [
                      const SizedBox(height: 48),
                      Container(
                        width: 190,
                        height: 190,
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: const Color(0xFF0A1B33),
                          borderRadius: BorderRadius.circular(42),
                        ),
                        child: Image.asset(
                          'assets/images/slogo.png',
                          fit: BoxFit.contain,
                        ),
                      ),
                      const SizedBox(height: 40),
                      Text(
                        'app_lock_shield_title'.tr(),
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontFamily: 'IBMPlexSansArabic',
                          color: Colors.white,
                          fontSize: 34,
                          fontWeight: FontWeight.w800,
                          height: 1.35,
                        ),
                      ),
                      const SizedBox(height: 14),
                      Container(width: 44, height: 3, color: accent),
                      const SizedBox(height: 16),
                      Text(
                        'app_lock_shield_subtitle'.tr(),
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontFamily: 'IBMPlexSansArabic',
                          color: muted,
                          fontSize: 19,
                        ),
                      ),
                      const SizedBox(height: 44),
                      const _MosqueLine(),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 20),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: onEnter,
                  style: FilledButton.styleFrom(
                    backgroundColor: accent,
                    foregroundColor: Colors.white,
                    minimumSize: const Size.fromHeight(64),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(32),
                    ),
                    textStyle: const TextStyle(
                      fontFamily: 'IBMPlexSansArabic',
                      fontSize: 19,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  child: Text('app_lock_shield_enter'.tr()),
                ),
              ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: onClose,
                  style: FilledButton.styleFrom(
                    backgroundColor: closeBackground,
                    foregroundColor: muted,
                    minimumSize: const Size.fromHeight(64),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(32),
                    ),
                    textStyle: const TextStyle(
                      fontFamily: 'IBMPlexSansArabic',
                      fontSize: 17,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  child: Text('app_lock_shield_close'.tr()),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Faint mosque skyline line under the subtitle, as in the
/// approved mockup.
class _MosqueLine extends StatelessWidget {
  const _MosqueLine();

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: const Size(double.infinity, 92),
      painter: _MosqueLinePainter(),
    );
  }
}

class _MosqueLinePainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = const Color(0xFF35506E)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4;
    final w = size.width;
    final base = size.height - 2;
    canvas.drawLine(Offset(0, base), Offset(w, base), paint);
    // Central dome.
    final dome = Path()
      ..moveTo(w * .32, base)
      ..arcToPoint(
        Offset(w * .68, base),
        radius: Radius.elliptical(w * .18, size.height * .72),
      );
    canvas.drawPath(dome, paint);
    canvas.drawLine(
      Offset(w * .5, base - size.height * .72),
      Offset(w * .5, base - size.height * .86),
      paint,
    );
    // Minarets.
    for (final x in [w * .14, w * .86]) {
      canvas.drawLine(Offset(x, base), Offset(x, size.height * .34), paint);
      final cap = Path()
        ..moveTo(x - 9, size.height * .34)
        ..arcToPoint(
          Offset(x + 9, size.height * .34),
          radius: const Radius.elliptical(9, 16),
        );
      canvas.drawPath(cap, paint);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
