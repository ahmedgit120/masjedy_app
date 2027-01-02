import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

/// Simple shield matching Apple's ShieldConfiguration template
/// (Ahmed, 2027-01-02): Android now looks like iOS instead of
/// the old rich Midnight design. Solid background, app logo,
/// title, subtitle, one filled primary button («دخول / Enter»)
/// and a plain-text secondary («إغلاق / Close») — exactly the
/// fields Apple allows, drawn identically on Android natively
/// (AppLock.kt) and mapped 1:1 on iOS
/// (ShieldConfigurationExtension.swift). No gradient, no logo
/// box, no divider, no mosque artwork, no prayer name, no
/// countdown. Enter opens Masjedy's rich themed lock screen;
/// Close leaves the locked app with the lock still armed.
class AppLockShieldScreen extends StatelessWidget {
  const AppLockShieldScreen({super.key, this.onEnter, this.onClose});

  final VoidCallback? onEnter;
  final VoidCallback? onClose;

  static const background = Color(0xFF071426);
  static const accent = Color(0xFF0E9488);
  static const muted = Color(0xFFA9BDD3);

  @override
  Widget build(BuildContext context) {
    return Material(
      color: background,
      child: Container(
        color: background,
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(36, 24, 36, 28),
            child: Column(
              children: [
                Expanded(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: SizedBox(
                      width: 318,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Image.asset(
                            'assets/images/slogo.png',
                            width: 120,
                            height: 120,
                            fit: BoxFit.contain,
                          ),
                          const SizedBox(height: 28),
                          Text(
                            'app_lock_shield_title'.tr(),
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              fontFamily: 'IBMPlexSansArabic',
                              color: Colors.white,
                              fontSize: 28,
                              fontWeight: FontWeight.w800,
                              height: 1.35,
                            ),
                          ),
                          const SizedBox(height: 10),
                          Text(
                            'app_lock_shield_subtitle'.tr(),
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              fontFamily: 'IBMPlexSansArabic',
                              color: muted,
                              fontSize: 17,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: onEnter ?? () {},
                    style: FilledButton.styleFrom(
                      backgroundColor: accent,
                      foregroundColor: Colors.white,
                      minimumSize: const Size.fromHeight(56),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(28),
                      ),
                      textStyle: const TextStyle(
                        fontFamily: 'IBMPlexSansArabic',
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    child: Text('app_lock_shield_enter'.tr()),
                  ),
                ),
                const SizedBox(height: 6),
                TextButton(
                  onPressed: onClose ?? () {},
                  style: TextButton.styleFrom(
                    foregroundColor: muted,
                    minimumSize: const Size.fromHeight(52),
                    textStyle: const TextStyle(
                      fontFamily: 'IBMPlexSansArabic',
                      fontSize: 17,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  child: Text('app_lock_shield_close'.tr()),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
