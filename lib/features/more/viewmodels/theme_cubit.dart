import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../../core/constants/app_colors.dart';
import 'theme_state.dart';

/// Dark (default, original design) and light (cream/white, darkened
/// gold) themes. [AppColor.isDark] is kept in sync so every
/// AppColor call site follows the selected palette.
class ThemeCubit extends Cubit<ThemeState> {
  static const _key = 'theme_mode';
  int _generation = 0;

  ThemeCubit() : super(ThemeState.initial()) {
    _load();
  }

  Future<void> _load() async {
    final generation = _generation;
    final prefs = await SharedPreferences.getInstance();
    if (isClosed || generation != _generation) return;
    _apply(prefs.getBool(_key) ?? true);
  }

  void _apply(bool isDark) {
    AppColor.isDark = isDark;
    if (!isClosed) {
      emit(
        ThemeState(
          themeMode: isDark ? ThemeMode.dark : ThemeMode.light,
          isDark: isDark,
        ),
      );
    }
  }

  Future<void> setDark(bool isDark) async {
    _generation++;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_key, isDark);
    _apply(isDark);
  }

  Future<void> toggleTheme() => setDark(!state.isDark);

  /// Delete-my-data: back to the first-run (dark) theme.
  void resetForDelete() {
    _generation++;
    _apply(true);
  }
}
