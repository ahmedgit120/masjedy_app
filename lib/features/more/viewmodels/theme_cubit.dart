import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'theme_state.dart';

/// Dark-only for now: the light theme is broken (screens hard-code
/// the dark navy/gold [AppColor] palette regardless of [ThemeData],
/// so light mode renders light text on dark surfaces). Until a real
/// light palette exists the toggle is disabled here at the source:
/// a stored light preference is migrated back to dark and
/// [toggleTheme] is a no-op, so no caller can enable light mode.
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
    // Migrate any stored light preference back to dark.
    if (prefs.getBool(_key) == false) {
      await prefs.setBool(_key, true);
      if (isClosed || generation != _generation) return;
    }
    emit(ThemeState.initial());
  }

  /// Delete-my-data: back to the first-run theme.
  void resetForDelete() {
    _generation++;
    if (!isClosed) emit(ThemeState.initial());
  }

  /// Disabled while light theme is broken (see class doc): stays
  /// dark and persists dark, whatever the caller intended.
  Future<void> toggleTheme() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_key, true);
    if (!isClosed) emit(ThemeState.initial());
  }
}
