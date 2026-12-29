import 'package:flutter/material.dart';
import 'package:mosques_app/core/routing/routes.dart';
import 'package:mosques_app/features/bottom_nav/views/bottom_nav_screen.dart';
import 'package:mosques_app/features/home/view/home_screen.dart';
import 'package:mosques_app/features/onboarding/views/onboarding_screen.dart';
import 'package:mosques_app/features/more/views/about_us_screen.dart';
import 'package:mosques_app/features/more/views/change_location_screen.dart';
import 'package:mosques_app/features/more/views/contact_us_screen.dart';
import 'package:mosques_app/features/more/views/localization_screen.dart';
import 'package:mosques_app/features/more/views/theme_screen.dart';
import 'package:mosques_app/features/calendar/views/calendar_screen.dart';
import 'package:mosques_app/features/adhkar/views/adhkar_screen.dart';
import 'package:mosques_app/features/seasonal/views/friday_screen.dart';
import 'package:mosques_app/features/seasonal/views/kahf_screen.dart';
import 'package:mosques_app/features/seasonal/views/ramadan_screen.dart';
import 'package:mosques_app/features/seasonal/views/seasonal_screen.dart';
import 'package:mosques_app/features/worship/views/worship_screen.dart';
import 'package:mosques_app/features/mushaf/views/mushaf_screen.dart';
import 'package:mosques_app/features/recitations/recitations_screen.dart';
import 'package:mosques_app/features/qibla/qibla_screen.dart';
import 'package:mosques_app/features/tasbih/tasbih_screen.dart';
import 'package:mosques_app/features/app_lock/app_lock_screen.dart';
import 'package:mosques_app/features/more/views/prayer_settings_screen.dart';
import 'package:mosques_app/features/more/views/adhan_sound_settings_screen.dart';
import 'package:mosques_app/features/more/views/privacy_policy_screen.dart';
import 'package:mosques_app/features/more/views/support_center_screen.dart';
import 'package:mosques_app/features/mosque_details/views/mosque_details_screen.dart';
import 'package:mosques_app/features/mosque_search/models/mosque_model.dart';

class AppRouter {
  Route generateRoute(RouteSettings settings) {
    switch (settings.name) {
      case Routes.onboarding:
        return _createRoute(const OnboardingScreen(), settings);
      case Routes.homeScreen:
        return _createRoute(const HomeScreen(), settings);
      case Routes.searchScreen:
      case Routes.favScreen:
      case Routes.more:
        // These are bottom-nav tabs, not standalone pages; landing on
        // About Us (the old fall-through) was simply wrong.
        return _createRoute(const BottomNavScreen(), settings);
      case Routes.aboutUs:
        return _createRoute(const AboutUsScreen(), settings);
      case Routes.localization:
        return _createRoute(const LocalizationScreen(), settings);
      case Routes.themeMode:
        return _createRoute(const ThemeScreen(), settings);
      case Routes.contactUs:
        return _createRoute(const ContactUsScreen(), settings);
      case Routes.privacyPolicy:
        return _createRoute(const PrivacyPolicyScreen(), settings);
      case Routes.supportCenter:
        return _createRoute(const SupportCenterScreen(), settings);
      case Routes.changeLocation:
        return _createRoute(const ChangeLocationScreen(), settings);
      case Routes.prayerSettings:
        return _createRoute(const PrayerSettingsScreen(), settings);
      case Routes.adhanSoundSettings:
        return _createRoute(const AdhanSoundSettingsScreen(), settings);
      case Routes.calendar:
        // No arguments: the screen loads the saved location context
        // itself, so coordinates never travel through a route.
        return _createRoute(const CalendarScreen(), settings);
      case Routes.adhkar:
        // Bundled offline dataset; no arguments, no location.
        return _createRoute(const AdhkarScreen(), settings);
      case Routes.seasonal:
        return _createRoute(const SeasonalScreen(), settings);
      case Routes.ramadan:
        return _createRoute(const RamadanScreen(), settings);
      case Routes.friday:
        return _createRoute(const FridayScreen(), settings);
      case Routes.worship:
        return _createRoute(const WorshipScreen(), settings);
      case Routes.mushaf:
        // Bundled verbatim Tanzil text; no arguments, no location.
        return _createRoute(const MushafScreen(), settings);
      case Routes.recitations:
        return _createRoute(const RecitationsScreen(), settings);
      case Routes.qibla:
        // No arguments: the screen resolves the saved/manual
        // location or a fresh GPS fix itself.
        return _createRoute(const QiblaScreen(), settings);
      case Routes.tasbih:
        return _createRoute(const TasbihScreen(), settings);
      case Routes.appLock:
        return _createRoute(const AppLockScreen(), settings);
      case Routes.kahf:
        // Bundled verbatim Tanzil text; no arguments, no location.
        return _createRoute(const KahfScreen(), settings);
      case Routes.mosqueDetails:
        final args = settings.arguments;
        final preview = args is MosqueModel ? args : null;
        final mosqueId = args is MosqueModel
            ? args.id
            : args is String
            ? args
            : '';
        return _createRoute(
          MosqueDetailsScreen(mosqueId: mosqueId, preview: preview),
          settings,
        );
      case Routes.bottomNavScreen:
      case '/':
        // '/' arrives from notification taps / deep links /
        // launcher intents; it must land on the app, not an
        // error screen (seen on a real Galaxy, 2026-12-26).
        return _createRoute(const BottomNavScreen(), settings);
      default:
        // Unknown routes fall back to the app instead of a
        // dead-end error screen the user cannot leave.
        return _createRoute(const BottomNavScreen(), settings);
    }
  }

  PageRouteBuilder _createRoute(Widget page, [RouteSettings? settings]) {
    return PageRouteBuilder(
      settings: settings,
      transitionDuration: const Duration(milliseconds: 400),
      pageBuilder: (context, animation, secondaryAnimation) => page,
      transitionsBuilder: (context, animation, secondaryAnimation, child) {
        return FadeTransition(opacity: animation, child: child);
      },
    );
  }
}
