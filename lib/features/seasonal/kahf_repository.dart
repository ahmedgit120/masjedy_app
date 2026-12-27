import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Surah Al-Kahf (18), Tanzil Quran Text (Uthmani, Version 1.1),
/// bundled verbatim — see tools/build_kahf_asset.py and
/// docs/content-licenses.md. License: Creative Commons
/// Attribution 3.0 with Tanzil's terms (verbatim copies only,
/// changing the text is not allowed, source indicated with a link
/// to tanzil.net, copyright notice included). The asset keeps
/// Tanzil's full copyright block after the verses; the reader
/// shows the attribution below with a tappable tanzil.net link.
const String kKahfAssetPath = 'assets/data/kahf_tanzil_uthmani_v1.1.txt';

/// Verbatim Tanzil copyright notice (as published in the
/// downloaded text). Do not shorten or paraphrase.
const String kTanzilAttribution =
    'Tanzil Quran Text (Uthmani, Version 1.1)\n'
    'Copyright (C) 2007-2026 Tanzil Project\n'
    'License: Creative Commons Attribution 3.0\n\n'
    'This copy of the Quran text is carefully produced, highly '
    'verified and continuously monitored by a group of specialists '
    'at Tanzil Project.\n\n'
    'TERMS OF USE:\n'
    '- Permission is granted to copy and distribute verbatim copies '
    'of this text, but CHANGING IT IS NOT ALLOWED.\n'
    '- This Quran text can be used in any website or application, '
    'provided that its source (Tanzil Project) is clearly indicated, '
    'and a link is made to tanzil.net to enable users to keep '
    'track of changes.\n'
    '- This copyright notice shall be included in all verbatim copies '
    'of the text, and shall be reproduced appropriately in all files '
    'derived from or containing substantial portion of this text.\n\n'
    'Please check updates at: http://tanzil.net/updates/';

class KahfVerse {
  const KahfVerse(this.number, this.text);
  final int number;

  /// Verbatim Tanzil text, exactly as downloaded (18:1 includes
  /// the basmala, as Tanzil publishes it — nothing is stripped).
  final String text;
}

class KahfRepository {
  KahfRepository({AssetBundle? bundle}) : _bundle = bundle ?? rootBundle;

  final AssetBundle _bundle;
  List<KahfVerse>? _cached;

  Future<List<KahfVerse>> load() async {
    final cached = _cached;
    if (cached != null) return cached;
    final raw = await _bundle.loadString(kKahfAssetPath);
    return _cached = parse(raw);
  }

  /// Parses `18|<verse>|<text>` lines; '#' copyright lines and
  /// blanks are skipped. Throws [FormatException] unless exactly
  /// verses 1..110 of surah 18 are present in order — a corrupted
  /// or edited asset must fail loudly, never render silently.
  static List<KahfVerse> parse(String raw) {
    final verses = <KahfVerse>[];
    for (final line in raw.split('\n')) {
      if (line.isEmpty || line.startsWith('#')) continue;
      final first = line.indexOf('|');
      final second = first < 0 ? -1 : line.indexOf('|', first + 1);
      if (first < 0 || second < 0) {
        throw FormatException('Malformed Kahf asset line', line);
      }
      final surah = int.tryParse(line.substring(0, first));
      final number = int.tryParse(line.substring(first + 1, second));
      final text = line.substring(second + 1);
      if (surah != 18 || number == null || text.trim().isEmpty) {
        throw FormatException('Malformed Kahf asset line', line);
      }
      verses.add(KahfVerse(number, text));
    }
    if (verses.length != 110) {
      throw FormatException(
        'Al-Kahf asset must hold 110 verses, found ${verses.length}',
      );
    }
    for (var i = 0; i < verses.length; i++) {
      if (verses[i].number != i + 1) {
        throw FormatException(
          'Al-Kahf verses out of order at index $i: ${verses[i].number}',
        );
      }
    }
    return verses;
  }
}

/// Reader preferences, on-device only (cleared by delete-my-data's
/// SharedPreferences wipe): last verse read + font scale.
class KahfPreferences {
  static const String kLastVerseKey = 'kahf_last_verse';
  static const String kFontScaleKey = 'kahf_font_scale';

  /// Null when nothing was ever marked read, so the reader does
  /// not show a bookmark on verse 1 by default.
  static Future<int?> loadLastVerse() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getInt(kLastVerseKey)?.clamp(1, 110);
    } catch (_) {
      return null;
    }
  }

  static Future<void> saveLastVerse(int verse) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(kLastVerseKey, verse.clamp(1, 110));
    } catch (_) {
      // Bookmark is a convenience; never crash the reader.
    }
  }

  static Future<double> loadFontScale() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return (prefs.getDouble(kFontScaleKey) ?? 1.0).clamp(0.8, 1.6);
    } catch (_) {
      return 1.0;
    }
  }

  static Future<void> saveFontScale(double scale) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setDouble(kFontScaleKey, scale.clamp(0.8, 1.6));
    } catch (_) {}
  }
}
