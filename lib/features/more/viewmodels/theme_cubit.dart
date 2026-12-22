import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'theme_state.dart';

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
    final isDark = prefs.getBool(_key) ?? true;
    emit(
      ThemeState(
        themeMode: isDark ? ThemeMode.dark : ThemeMode.light,
        isDark: isDark,
      ),
    );
  }

  /// Delete-my-data: back to the first-run theme.
  void resetForDelete() {
    _generation++;
    if (!isClosed) emit(ThemeState.initial());
  }

  Future<void> toggleTheme() async {
    final newIsDark = !state.isDark;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_key, newIsDark);
    emit(
      ThemeState(
        themeMode: newIsDark ? ThemeMode.dark : ThemeMode.light,
        isDark: newIsDark,
      ),
    );
  }
}
