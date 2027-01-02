import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Full Mushaf (Phase 6): all 114 surahs, Tanzil Quran Text
/// (Uthmani, Version 1.1) bundled VERBATIM as downloaded — see
/// tools/build_mushaf_asset.py and docs/content-licenses.md.
/// License: Creative Commons Attribution 3.0 with Tanzil's terms
/// (verbatim copies only, changing the text is not allowed,
/// source indicated with a link to tanzil.net, copyright notice
/// included). The asset is the complete downloaded file,
/// including Tanzil's trailing copyright block; the reader shows
/// the attribution (kTanzilAttribution, shared with the Phase 3
/// Al-Kahf reader) with tappable tanzil.net / CC BY 3.0 links.
/// Fully offline: no request is ever sent to Tanzil at runtime.
/// No audio in this phase (Phase 7).
const String kMushafAssetPath = 'assets/data/quran_tanzil_uthmani_v1.1.txt';

const int kMushafSurahCount = 114;
const int kMushafVerseCount = 6236;

class SurahMeta {
  const SurahMeta(
    this.number,
    this.nameAr,
    this.nameEn,
    this.verseCount,
    this.isMakki,
  );

  final int number;

  /// Common Arabic surah name (editorial metadata, not Quran text).
  final String nameAr;

  /// Common transliterated name (editorial metadata).
  final String nameEn;

  /// Verse count; verified against the bundled asset in tests —
  /// the parser refuses an asset whose counts differ.
  final int verseCount;

  /// Revelation place per the commonly published classification
  /// (as in Tanzil's metadata). A few surahs are disputed among
  /// scholars (e.g. Ar-Ra'd, Al-Hajj, Ar-Rahman); this is display
  /// metadata only and never affects the text.
  final bool isMakki;

  String name(bool isAr) => isAr ? nameAr : nameEn;
}

/// Surah metadata in Mushaf order. Verse counts sum to 6236 and
/// are cross-checked against the verbatim asset by
/// [MushafRepository.parse] and by tests.
const List<SurahMeta> kSurahs = [
  SurahMeta(1, 'الفاتحة', 'Al-Fatiha', 7, true),
  SurahMeta(2, 'البقرة', 'Al-Baqarah', 286, false),
  SurahMeta(3, 'آل عمران', 'Aal-e-Imran', 200, false),
  SurahMeta(4, 'النساء', 'An-Nisa', 176, false),
  SurahMeta(5, 'المائدة', 'Al-Ma\'idah', 120, false),
  SurahMeta(6, 'الأنعام', 'Al-An\'am', 165, true),
  SurahMeta(7, 'الأعراف', 'Al-A\'raf', 206, true),
  SurahMeta(8, 'الأنفال', 'Al-Anfal', 75, false),
  SurahMeta(9, 'التوبة', 'At-Tawbah', 129, false),
  SurahMeta(10, 'يونس', 'Yunus', 109, true),
  SurahMeta(11, 'هود', 'Hud', 123, true),
  SurahMeta(12, 'يوسف', 'Yusuf', 111, true),
  SurahMeta(13, 'الرعد', 'Ar-Ra\'d', 43, false),
  SurahMeta(14, 'إبراهيم', 'Ibrahim', 52, true),
  SurahMeta(15, 'الحجر', 'Al-Hijr', 99, true),
  SurahMeta(16, 'النحل', 'An-Nahl', 128, true),
  SurahMeta(17, 'الإسراء', 'Al-Isra', 111, true),
  SurahMeta(18, 'الكهف', 'Al-Kahf', 110, true),
  SurahMeta(19, 'مريم', 'Maryam', 98, true),
  SurahMeta(20, 'طه', 'Taha', 135, true),
  SurahMeta(21, 'الأنبياء', 'Al-Anbiya', 112, true),
  SurahMeta(22, 'الحج', 'Al-Hajj', 78, false),
  SurahMeta(23, 'المؤمنون', 'Al-Mu\'minun', 118, true),
  SurahMeta(24, 'النور', 'An-Nur', 64, false),
  SurahMeta(25, 'الفرقان', 'Al-Furqan', 77, true),
  SurahMeta(26, 'الشعراء', 'Ash-Shu\'ara', 227, true),
  SurahMeta(27, 'النمل', 'An-Naml', 93, true),
  SurahMeta(28, 'القصص', 'Al-Qasas', 88, true),
  SurahMeta(29, 'العنكبوت', 'Al-Ankabut', 69, true),
  SurahMeta(30, 'الروم', 'Ar-Rum', 60, true),
  SurahMeta(31, 'لقمان', 'Luqman', 34, true),
  SurahMeta(32, 'السجدة', 'As-Sajdah', 30, true),
  SurahMeta(33, 'الأحزاب', 'Al-Ahzab', 73, false),
  SurahMeta(34, 'سبأ', 'Saba', 54, true),
  SurahMeta(35, 'فاطر', 'Fatir', 45, true),
  SurahMeta(36, 'يس', 'Ya-Sin', 83, true),
  SurahMeta(37, 'الصافات', 'As-Saffat', 182, true),
  SurahMeta(38, 'ص', 'Sad', 88, true),
  SurahMeta(39, 'الزمر', 'Az-Zumar', 75, true),
  SurahMeta(40, 'غافر', 'Ghafir', 85, true),
  SurahMeta(41, 'فصلت', 'Fussilat', 54, true),
  SurahMeta(42, 'الشورى', 'Ash-Shura', 53, true),
  SurahMeta(43, 'الزخرف', 'Az-Zukhruf', 89, true),
  SurahMeta(44, 'الدخان', 'Ad-Dukhan', 59, true),
  SurahMeta(45, 'الجاثية', 'Al-Jathiyah', 37, true),
  SurahMeta(46, 'الأحقاف', 'Al-Ahqaf', 35, true),
  SurahMeta(47, 'محمد', 'Muhammad', 38, false),
  SurahMeta(48, 'الفتح', 'Al-Fath', 29, false),
  SurahMeta(49, 'الحجرات', 'Al-Hujurat', 18, false),
  SurahMeta(50, 'ق', 'Qaf', 45, true),
  SurahMeta(51, 'الذاريات', 'Adh-Dhariyat', 60, true),
  SurahMeta(52, 'الطور', 'At-Tur', 49, true),
  SurahMeta(53, 'النجم', 'An-Najm', 62, true),
  SurahMeta(54, 'القمر', 'Al-Qamar', 55, true),
  SurahMeta(55, 'الرحمن', 'Ar-Rahman', 78, false),
  SurahMeta(56, 'الواقعة', 'Al-Waqi\'ah', 96, true),
  SurahMeta(57, 'الحديد', 'Al-Hadid', 29, false),
  SurahMeta(58, 'المجادلة', 'Al-Mujadila', 22, false),
  SurahMeta(59, 'الحشر', 'Al-Hashr', 24, false),
  SurahMeta(60, 'الممتحنة', 'Al-Mumtahanah', 13, false),
  SurahMeta(61, 'الصف', 'As-Saff', 14, false),
  SurahMeta(62, 'الجمعة', 'Al-Jumu\'ah', 11, false),
  SurahMeta(63, 'المنافقون', 'Al-Munafiqun', 11, false),
  SurahMeta(64, 'التغابن', 'At-Taghabun', 18, false),
  SurahMeta(65, 'الطلاق', 'At-Talaq', 12, false),
  SurahMeta(66, 'التحريم', 'At-Tahrim', 12, false),
  SurahMeta(67, 'الملك', 'Al-Mulk', 30, true),
  SurahMeta(68, 'القلم', 'Al-Qalam', 52, true),
  SurahMeta(69, 'الحاقة', 'Al-Haqqah', 52, true),
  SurahMeta(70, 'المعارج', 'Al-Ma\'arij', 44, true),
  SurahMeta(71, 'نوح', 'Nuh', 28, true),
  SurahMeta(72, 'الجن', 'Al-Jinn', 28, true),
  SurahMeta(73, 'المزمل', 'Al-Muzzammil', 20, true),
  SurahMeta(74, 'المدثر', 'Al-Muddaththir', 56, true),
  SurahMeta(75, 'القيامة', 'Al-Qiyamah', 40, true),
  SurahMeta(76, 'الإنسان', 'Al-Insan', 31, false),
  SurahMeta(77, 'المرسلات', 'Al-Mursalat', 50, true),
  SurahMeta(78, 'النبأ', 'An-Naba', 40, true),
  SurahMeta(79, 'النازعات', 'An-Nazi\'at', 46, true),
  SurahMeta(80, 'عبس', 'Abasa', 42, true),
  SurahMeta(81, 'التكوير', 'At-Takwir', 29, true),
  SurahMeta(82, 'الانفطار', 'Al-Infitar', 19, true),
  SurahMeta(83, 'المطففين', 'Al-Mutaffifin', 36, true),
  SurahMeta(84, 'الانشقاق', 'Al-Inshiqaq', 25, true),
  SurahMeta(85, 'البروج', 'Al-Buruj', 22, true),
  SurahMeta(86, 'الطارق', 'At-Tariq', 17, true),
  SurahMeta(87, 'الأعلى', 'Al-A\'la', 19, true),
  SurahMeta(88, 'الغاشية', 'Al-Ghashiyah', 26, true),
  SurahMeta(89, 'الفجر', 'Al-Fajr', 30, true),
  SurahMeta(90, 'البلد', 'Al-Balad', 20, true),
  SurahMeta(91, 'الشمس', 'Ash-Shams', 15, true),
  SurahMeta(92, 'الليل', 'Al-Layl', 21, true),
  SurahMeta(93, 'الضحى', 'Ad-Duha', 11, true),
  SurahMeta(94, 'الشرح', 'Ash-Sharh', 8, true),
  SurahMeta(95, 'التين', 'At-Tin', 8, true),
  SurahMeta(96, 'العلق', 'Al-Alaq', 19, true),
  SurahMeta(97, 'القدر', 'Al-Qadr', 5, true),
  SurahMeta(98, 'البينة', 'Al-Bayyinah', 8, false),
  SurahMeta(99, 'الزلزلة', 'Az-Zalzalah', 8, false),
  SurahMeta(100, 'العاديات', 'Al-Adiyat', 11, true),
  SurahMeta(101, 'القارعة', 'Al-Qari\'ah', 11, true),
  SurahMeta(102, 'التكاثر', 'At-Takathur', 8, true),
  SurahMeta(103, 'العصر', 'Al-Asr', 3, true),
  SurahMeta(104, 'الهمزة', 'Al-Humazah', 9, true),
  SurahMeta(105, 'الفيل', 'Al-Fil', 5, true),
  SurahMeta(106, 'قريش', 'Quraysh', 4, true),
  SurahMeta(107, 'الماعون', 'Al-Ma\'un', 7, true),
  SurahMeta(108, 'الكوثر', 'Al-Kawthar', 3, true),
  SurahMeta(109, 'الكافرون', 'Al-Kafirun', 6, true),
  SurahMeta(110, 'النصر', 'An-Nasr', 3, false),
  SurahMeta(111, 'المسد', 'Al-Masad', 5, true),
  SurahMeta(112, 'الإخلاص', 'Al-Ikhlas', 4, true),
  SurahMeta(113, 'الفلق', 'Al-Falaq', 5, true),
  SurahMeta(114, 'الناس', 'An-Nas', 6, true),
];

SurahMeta surahMeta(int number) => kSurahs[number - 1];

/// 1-based global verse index (1..6236) of [surah]:[verse],
/// used for khatmah progress.
int globalVerseIndex(int surah, int verse) {
  var sum = verse;
  for (var i = 0; i < surah - 1; i++) {
    sum += kSurahs[i].verseCount;
  }
  return sum;
}

class MushafVerse {
  const MushafVerse(this.surah, this.number, this.text);
  final int surah;
  final int number;

  /// Verbatim Tanzil text, exactly as downloaded (the basmala at
  /// the start of most surahs' first verse stays, as Tanzil
  /// publishes it — nothing is stripped or normalized).
  final String text;
}

class MushafRepository {
  MushafRepository({AssetBundle? bundle}) : _bundle = bundle ?? rootBundle;

  final AssetBundle _bundle;
  static List<List<MushafVerse>>? _cached;

  /// All surahs in order; index 0 = Al-Fatiha. Parsed once and
  /// cached for the app session (6236 short strings).
  Future<List<List<MushafVerse>>> load() async {
    final cached = _cached;
    if (cached != null) return cached;
    final raw = await _bundle.loadString(kMushafAssetPath);
    return _cached = parse(raw);
  }

  Future<List<MushafVerse>> loadSurah(int surah) async =>
      (await load())[surah - 1];

  /// Parses `<surah>|<verse>|<text>` lines; '#' copyright lines
  /// and blanks are skipped. Throws [FormatException] unless the
  /// asset holds exactly 114 surahs / 6236 verses, in order, with
  /// per-surah counts matching [kSurahs] and the Tanzil copyright
  /// block present — a corrupted or edited asset must fail
  /// loudly, never render silently.
  static List<List<MushafVerse>> parse(String raw) {
    final surahs = List.generate(kMushafSurahCount, (_) => <MushafVerse>[]);
    var sawCopyright = false;
    for (final line in raw.split('\n')) {
      if (line.isEmpty) continue;
      if (line.startsWith('#')) {
        if (line.contains('Tanzil Quran Text (Uthmani, Version 1.1)')) {
          sawCopyright = true;
        }
        continue;
      }
      final first = line.indexOf('|');
      final second = first < 0 ? -1 : line.indexOf('|', first + 1);
      if (first < 0 || second < 0) {
        throw FormatException('Malformed Mushaf asset line', line);
      }
      final surah = int.tryParse(line.substring(0, first));
      final number = int.tryParse(line.substring(first + 1, second));
      final text = line.substring(second + 1);
      if (surah == null ||
          surah < 1 ||
          surah > kMushafSurahCount ||
          number == null ||
          text.trim().isEmpty) {
        throw FormatException('Malformed Mushaf asset line', line);
      }
      final verses = surahs[surah - 1];
      if (number != verses.length + 1) {
        throw FormatException('Mushaf verses out of order at $surah:$number');
      }
      verses.add(MushafVerse(surah, number, text));
    }
    if (!sawCopyright) {
      throw const FormatException('Mushaf asset missing Tanzil copyright');
    }
    var total = 0;
    for (var i = 0; i < kMushafSurahCount; i++) {
      if (surahs[i].length != kSurahs[i].verseCount) {
        throw FormatException(
          'Surah ${i + 1} must hold ${kSurahs[i].verseCount} verses, '
          'found ${surahs[i].length}',
        );
      }
      total += surahs[i].length;
    }
    if (total != kMushafVerseCount) {
      throw FormatException('Mushaf must hold $kMushafVerseCount verses');
    }
    return surahs;
  }
}

/// Normalizes a search query / surah name for matching: strips
/// Arabic diacritics and tatweel, folds alef/ya/ta-marbuta
/// variants, drops a leading "ال"/"al-", lowercases Latin and
/// removes punctuation/spaces. Search-only; never applied to
/// Quran text.
String normalizeSurahSearch(String input) {
  var s = input.trim().toLowerCase();
  s = s.replaceAll(RegExp(r'[\u064B-\u0652\u0670\u0640]'), '');
  s = s
      .replaceAll(RegExp(r'[إأآٱ]'), 'ا')
      .replaceAll('ى', 'ي')
      .replaceAll('ة', 'ه')
      .replaceAll('ؤ', 'و')
      .replaceAll('ئ', 'ي');
  s = s.replaceAll(RegExp(r"[\s\-'’]"), '');
  if (s.startsWith('ال')) s = s.substring(2);
  if (s.startsWith('al')) s = s.substring(2);
  return s;
}

/// Surahs matching [query] by Arabic name, transliterated name,
/// or number. Empty query returns all 114.
List<SurahMeta> searchSurahs(String query) {
  final q = normalizeSurahSearch(query);
  if (q.isEmpty) return kSurahs;
  return [
    for (final s in kSurahs)
      if (normalizeSurahSearch(s.nameAr).contains(q) ||
          normalizeSurahSearch(s.nameEn).contains(q) ||
          '${s.number}' == query.trim())
        s,
  ];
}

/// A saved reading position (bookmark or last-read).
class MushafPosition {
  const MushafPosition(this.surah, this.verse);
  final int surah;
  final int verse;

  String get key => '$surah:$verse';

  static MushafPosition? tryParse(String raw) {
    final parts = raw.split(':');
    if (parts.length != 2) return null;
    final surah = int.tryParse(parts[0]);
    final verse = int.tryParse(parts[1]);
    if (surah == null || verse == null) return null;
    if (surah < 1 || surah > kMushafSurahCount) return null;
    if (verse < 1 || verse > surahMeta(surah).verseCount) return null;
    return MushafPosition(surah, verse);
  }

  @override
  bool operator ==(Object other) =>
      other is MushafPosition && other.surah == surah && other.verse == verse;

  @override
  int get hashCode => Object.hash(surah, verse);
}

enum MushafPageStyle { appTheme, blackGold, cream }

/// Reader state, on-device only in SharedPreferences (so
/// delete-my-data's prefs wipe clears all of it): last-read
/// position, bookmarks, khatmah progress, font scale.
class MushafStore {
  static const String kLastReadKey = 'mushaf_last_read';
  static const String kBookmarksKey = 'mushaf_bookmarks';
  static const String kKhatmahFurthestKey = 'mushaf_khatmah_furthest';
  static const String kKhatmahCompletedKey = 'mushaf_khatmah_completed';
  static const String kFontScaleKey = 'mushaf_font_scale';
  static const String kPageModeKey = 'mushaf_page_mode';
  static const String kPageStyleKey = 'mushaf_page_style';

  static Future<MushafPosition?> loadLastRead() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(kLastReadKey);
      return raw == null ? null : MushafPosition.tryParse(raw);
    } catch (_) {
      return null;
    }
  }

  /// Marks [pos] as last-read and advances khatmah progress if
  /// it is the furthest verse reached in this khatmah.
  static Future<void> markRead(MushafPosition pos) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(kLastReadKey, pos.key);
      final furthest = prefs.getInt(kKhatmahFurthestKey) ?? 0;
      final index = globalVerseIndex(pos.surah, pos.verse);
      if (index > furthest) {
        await prefs.setInt(kKhatmahFurthestKey, index);
      }
    } catch (_) {
      // Reading state is a convenience; never crash the reader.
    }
  }

  static Future<List<MushafPosition>> loadBookmarks() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getStringList(kBookmarksKey) ?? const [];
      final parsed = [
        for (final r in raw)
          if (MushafPosition.tryParse(r) != null) MushafPosition.tryParse(r)!,
      ];
      parsed.sort(
        (a, b) => globalVerseIndex(
          a.surah,
          a.verse,
        ).compareTo(globalVerseIndex(b.surah, b.verse)),
      );
      return parsed;
    } catch (_) {
      return const [];
    }
  }

  /// Toggles a bookmark; returns the updated list.
  static Future<List<MushafPosition>> toggleBookmark(MushafPosition pos) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final current = await loadBookmarks();
      final next = current.contains(pos)
          ? current.where((p) => p != pos).toList()
          : [...current, pos];
      await prefs.setStringList(kBookmarksKey, [for (final p in next) p.key]);
      return loadBookmarks();
    } catch (_) {
      return loadBookmarks();
    }
  }

  /// Furthest global verse index reached in the current khatmah
  /// (0 = not started, 6236 = complete).
  static Future<int> loadKhatmahFurthest() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return (prefs.getInt(kKhatmahFurthestKey) ?? 0).clamp(
        0,
        kMushafVerseCount,
      );
    } catch (_) {
      return 0;
    }
  }

  static Future<int> loadKhatmahCompleted() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getInt(kKhatmahCompletedKey) ?? 0;
    } catch (_) {
      return 0;
    }
  }

  /// Starts a new khatmah: if the current one reached the last
  /// verse it counts as completed; progress resets to 0.
  /// Last-read and bookmarks are kept.
  static Future<void> startNewKhatmah() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final furthest = prefs.getInt(kKhatmahFurthestKey) ?? 0;
      if (furthest >= kMushafVerseCount) {
        await prefs.setInt(
          kKhatmahCompletedKey,
          (prefs.getInt(kKhatmahCompletedKey) ?? 0) + 1,
        );
      }
      await prefs.setInt(kKhatmahFurthestKey, 0);
    } catch (_) {}
  }

  static Future<double> loadFontScale() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return (prefs.getDouble(kFontScaleKey) ?? 1.0).clamp(0.8, 1.6);
    } catch (_) {
      return 1.0;
    }
  }

  static Future<bool> loadPageMode() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getBool(kPageModeKey) ?? true;
    } catch (_) {
      return true;
    }
  }

  static Future<void> savePageMode(bool pageMode) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(kPageModeKey, pageMode);
    } catch (_) {}
  }

  static Future<MushafPageStyle> loadPageStyle() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return MushafPageStyle.values.firstWhere(
        (e) => e.name == prefs.getString(kPageStyleKey),
        orElse: () => MushafPageStyle.blackGold,
      );
    } catch (_) {
      return MushafPageStyle.blackGold;
    }
  }

  static Future<void> savePageStyle(MushafPageStyle style) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(kPageStyleKey, style.name);
    } catch (_) {}
  }

  static Future<void> saveFontScale(double scale) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setDouble(kFontScaleKey, scale.clamp(0.8, 1.6));
    } catch (_) {}
  }
}
