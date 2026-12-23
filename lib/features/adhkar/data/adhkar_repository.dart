import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/adhkar_models.dart';

/// Loads the bundled OpenDua dataset asset. Fully offline: the
/// dataset is shipped with the app (see docs/content-licenses.md),
/// never fetched from api.opendua.org at runtime.
class AdhkarRepository {
  AdhkarRepository({AssetBundle? bundle}) : _bundle = bundle ?? rootBundle;

  final AssetBundle _bundle;
  AdhkarDataset? _cached;

  Future<AdhkarDataset> load() async {
    final cached = _cached;
    if (cached != null) return cached;
    final raw = await _bundle.loadString(kAdhkarAssetPath);
    final dataset = AdhkarDataset.fromJson(
      jsonDecode(raw) as Map<String, dynamic>,
    );
    _cached = dataset;
    return dataset;
  }

  static AdhkarDataset parse(String raw) =>
      AdhkarDataset.fromJson(jsonDecode(raw) as Map<String, dynamic>);
}

/// Favorite entry ids + display toggles, stored on-device only.
/// Delete-my-data clears SharedPreferences wholesale, so these go
/// with it; nothing here leaves the device.
class AdhkarPreferences {
  static const String kFavoritesKey = 'adhkar_favorite_entry_ids';
  static const String kShowTransliterationKey = 'adhkar_show_transliteration';
  static const String kShowTranslationKey = 'adhkar_show_translation';

  static Future<Set<String>> loadFavorites() async {
    final prefs = await SharedPreferences.getInstance();
    try {
      return (prefs.getStringList(kFavoritesKey) ?? const []).toSet();
    } catch (_) {
      return {};
    }
  }

  static Future<void> saveFavorites(Set<String> ids) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(kFavoritesKey, ids.toList()..sort());
  }

  static Future<bool?> loadBool(String key) async {
    final prefs = await SharedPreferences.getInstance();
    try {
      return prefs.getBool(key);
    } catch (_) {
      return null;
    }
  }

  static Future<void> saveBool(String key, {required bool value}) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(key, value);
  }
}

/// Arabic-insensitive normalization for search: strips vowel marks
/// and tatweel, unifies alef/ya/ta-marbuta forms, lowercases Latin.
String normalizeAdhkarSearch(String input) {
  final buffer = StringBuffer();
  for (final rune in input.runes) {
    // Arabic diacritics (fathatan..sukun, superscript alef) + tatweel.
    if ((rune >= 0x064B && rune <= 0x0652) || rune == 0x0670) continue;
    if (rune == 0x0640) continue;
    var char = String.fromCharCode(rune);
    char = switch (char) {
      'إ' || 'أ' || 'آ' || 'ٱ' => 'ا',
      'ى' => 'ي',
      'ة' => 'ه',
      'ؤ' => 'و',
      'ئ' => 'ي',
      _ => char,
    };
    buffer.write(char);
  }
  return buffer.toString().toLowerCase().trim();
}

/// Searches chapter titles (AR/EN), entry titles, Arabic text,
/// transliteration and English translation. Empty query -> no
/// results (the caller shows categories instead).
List<AdhkarEntry> searchAdhkar(AdhkarDataset dataset, String query) {
  final needle = normalizeAdhkarSearch(query);
  if (needle.isEmpty) return const [];
  final chapterTitles = {
    for (final chapter in dataset.chapters)
      chapter.id:
          '${normalizeAdhkarSearch(chapter.titleAr)} '
          '${normalizeAdhkarSearch(chapter.titleEn)}',
  };
  final results = <AdhkarEntry>[];
  for (final entry in dataset.entries) {
    if (chapterTitles[entry.chapterId]!.contains(needle) ||
        normalizeAdhkarSearch(entry.titleEn).contains(needle)) {
      results.add(entry);
      continue;
    }
    var matched = false;
    for (final variation in entry.variations) {
      for (final block in variation.blocks) {
        for (final field in [
          block.arabic,
          block.transliteration,
          block.translation,
          block.textEn,
        ]) {
          if (field != null && normalizeAdhkarSearch(field).contains(needle)) {
            matched = true;
            break;
          }
        }
        if (matched) break;
      }
      if (matched) break;
    }
    if (matched) results.add(entry);
  }
  return results;
}

List<AdhkarChapter> searchAdhkarChapters(AdhkarDataset dataset, String query) {
  final needle = normalizeAdhkarSearch(query);
  if (needle.isEmpty) return const [];
  return dataset.chapters
      .where(
        (chapter) =>
            normalizeAdhkarSearch(chapter.titleAr).contains(needle) ||
            normalizeAdhkarSearch(chapter.titleEn).contains(needle),
      )
      .toList();
}
