import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../../core/constants/app_colors.dart';
import 'theme_state.dart';

/// Light, dark (default, original design) and follow-system themes.
/// [AppColor.isDark] always holds the *effective* brightness so every
/// AppColor call site follows the selected palette, including when
/// the OS flips while "system" is selected.
class ThemeCubit extends Cubit<ThemeState> with WidgetsBindingObserver {
  /// Legacy bool (true = dark); kept written for older builds/tests.
  static const _legacyKey = 'theme_mode';

  /// 'light' | 'dark' | 'system'.
  static const _key = 'theme_mode_v2';
  int _generation = 0;

  ThemeCubit() : super(ThemeState.initial()) {
    WidgetsBinding.instance.addObserver(this);
    _load();
  }

  bool get _systemIsDark =>
      WidgetsBinding.instance.platformDispatcher.platformBrightness ==
      Brightness.dark;

  bool _effectiveDark(ThemeMode mode) => switch (mode) {
    ThemeMode.dark => true,
    ThemeMode.light => false,
    ThemeMode.system => _systemIsDark,
  };

  Future<void> _load() async {
    final generation = _generation;
    final prefs = await SharedPreferences.getInstance();
    if (isClosed || generation != _generation) return;
    final saved = prefs.getString(_key);
    final mode = switch (saved) {
      'light' => ThemeMode.light,
      'dark' => ThemeMode.dark,
      'system' => ThemeMode.system,
      // Migrate the pre-system bool choice; first run stays dark.
      _ =>
        (prefs.getBool(_legacyKey) ?? true) ? ThemeMode.dark : ThemeMode.light,
    };
    _apply(mode);
  }

  void _apply(ThemeMode mode) {
    final isDark = _effectiveDark(mode);
    AppColor.isDark = isDark;
    if (!isClosed) {
      emit(ThemeState(themeMode: mode, isDark: isDark));
    }
  }

  Future<void> setThemeMode(ThemeMode mode) async {
    _generation++;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key, mode.name);
    await prefs.setBool(_legacyKey, _effectiveDark(mode));
    _apply(mode);
  }

  Future<void> setDark(bool isDark) =>
      setThemeMode(isDark ? ThemeMode.dark : ThemeMode.light);

  Future<void> toggleTheme() => setDark(!state.isDark);

  @override
  void didChangePlatformBrightness() {
    if (state.themeMode == ThemeMode.system) _apply(ThemeMode.system);
  }

  /// Delete-my-data: back to the first-run (dark) theme.
  void resetForDelete() {
    _generation++;
    _apply(ThemeMode.dark);
  }

  @override
  Future<void> close() {
    WidgetsBinding.instance.removeObserver(this);
    return super.close();
  }
}
