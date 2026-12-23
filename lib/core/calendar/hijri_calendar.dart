import 'package:hijri_core/hijri_core.dart' as hc;
import 'package:shared_preferences/shared_preferences.dart';

/// A Hijri (Umm al-Qura) calendar date. Own value type so the rest of
/// the app never depends on the conversion package's API directly.
class HijriDateValue implements Comparable<HijriDateValue> {
  final int year;
  final int month; // 1..12
  final int day; // 1..30

  const HijriDateValue(this.year, this.month, this.day);

  @override
  bool operator ==(Object other) =>
      other is HijriDateValue &&
      year == other.year &&
      month == other.month &&
      day == other.day;

  @override
  int get hashCode => Object.hash(year, month, day);

  @override
  int compareTo(HijriDateValue other) {
    if (year != other.year) return year.compareTo(other.year);
    if (month != other.month) return month.compareTo(other.month);
    return day.compareTo(other.day);
  }

  @override
  String toString() =>
      '$year-${month.toString().padLeft(2, '0')}-${day.toString().padLeft(2, '0')}';
}

/// The app's single Hijri conversion source: the Umm al-Qura calendar,
/// computed fully offline from a published month-length table
/// (package `hijri_core`, MIT; see docs/content-licenses.md).
///
/// Supported range is the official Umm al-Qura range 1356–1500 AH
/// (1937-03-13 .. 2077-11-16 CE), even though the underlying table
/// starts earlier. Conversions outside that range return null instead
/// of extrapolating a calendar nobody publishes.
///
/// Manual offset (-2..+2 days) is a DISPLAY LABEL adjustment only:
/// `fromGregorian(g, offset: 1)` labels Gregorian day `g` with the
/// Hijri date of `g + 1`. It must never change the Gregorian date a
/// prayer time is calculated for — adhan math always uses the real
/// Gregorian day, and [isRamadan] (which affects the Umm al-Qura Isha
/// interval) deliberately ignores the offset.
class HijriCalendar {
  HijriCalendar._();

  static const int minYear = 1356;
  static const int maxYear = 1500;
  static const int minOffset = -2;
  static const int maxOffset = 2;

  static const List<String> monthNamesAr = [
    'محرم',
    'صفر',
    'ربيع الأول',
    'ربيع الآخر',
    'جمادى الأولى',
    'جمادى الآخرة',
    'رجب',
    'شعبان',
    'رمضان',
    'شوال',
    'ذو القعدة',
    'ذو الحجة',
  ];

  static const List<String> monthNamesEn = [
    'Muharram',
    'Safar',
    'Rabi al-Awwal',
    'Rabi al-Thani',
    'Jumada al-Ula',
    'Jumada al-Akhirah',
    'Rajab',
    'Shaban',
    'Ramadan',
    'Shawwal',
    'Dhul-Qadah',
    'Dhul-Hijjah',
  ];

  static const List<String> gregorianMonthNamesAr = [
    'يناير',
    'فبراير',
    'مارس',
    'أبريل',
    'مايو',
    'يونيو',
    'يوليو',
    'أغسطس',
    'سبتمبر',
    'أكتوبر',
    'نوفمبر',
    'ديسمبر',
  ];

  static const List<String> gregorianMonthNamesEn = [
    'January',
    'February',
    'March',
    'April',
    'May',
    'June',
    'July',
    'August',
    'September',
    'October',
    'November',
    'December',
  ];

  static int clampOffset(int offset) => offset.clamp(minOffset, maxOffset);

  /// Gregorian bounds of the supported Umm al-Qura range.
  static final DateTime minGregorianDay = DateTime.utc(1937, 3, 13);
  static final DateTime maxGregorianDay = DateTime.utc(2077, 11, 16);

  /// Clamps a Gregorian day into [minGregorianDay]..[maxGregorianDay]
  /// (date fields only). Date pickers assert that initialDate lies
  /// inside first/lastDate, so a selected day at/past a boundary
  /// must be clamped before it is handed to one.
  static DateTime clampGregorianDay(DateTime day) {
    final d = DateTime.utc(day.year, day.month, day.day);
    if (d.isBefore(minGregorianDay)) return minGregorianDay;
    if (d.isAfter(maxGregorianDay)) return maxGregorianDay;
    return d;
  }

  /// Gregorian calendar day (time-of-day ignored; the y/m/d fields are
  /// taken as-is, so pass a UTC-midnight or location-local date) to its
  /// Hijri label. Null outside 1356–1500 AH.
  static HijriDateValue? fromGregorian(
    DateTime gregorianDay, {
    int offset = 0,
  }) {
    final shifted = DateTime.utc(
      gregorianDay.year,
      gregorianDay.month,
      gregorianDay.day + clampOffset(offset),
    );
    final h = hc.toHijri(shifted);
    if (h == null || h.hy < minYear || h.hy > maxYear) return null;
    return HijriDateValue(h.hy, h.hm, h.hd);
  }

  /// Inverse of [fromGregorian]: the Gregorian day (UTC midnight) that
  /// carries the given Hijri label under [offset]. Null when the Hijri
  /// date is invalid (e.g. day 30 of a 29-day month) or out of range.
  static DateTime? toGregorian(HijriDateValue hijri, {int offset = 0}) {
    if (!isValid(hijri.year, hijri.month, hijri.day)) return null;
    final g = hc.toGregorian(hijri.year, hijri.month, hijri.day);
    if (g == null) return null;
    return DateTime.utc(g.year, g.month, g.day - clampOffset(offset));
  }

  static bool isValid(int year, int month, int day) {
    if (year < minYear || year > maxYear) return false;
    return hc.isValidHijriDate(year, month, day);
  }

  /// 29 or 30. Throws [RangeError] outside the supported range.
  static int daysInMonth(int year, int month) {
    if (year < minYear || year > maxYear || month < 1 || month > 12) {
      throw RangeError('Hijri month $year-$month outside $minYear-$maxYear AH');
    }
    return hc.daysInHijriMonth(year, month);
  }

  static int daysInGregorianMonth(int year, int month) =>
      DateTime.utc(year, month + 1, 0).day;

  /// True when the Gregorian day falls in Ramadan per Umm al-Qura,
  /// WITHOUT the user's display offset. This is the one Ramadan
  /// definition used by prayer calculation (Umm al-Qura method Isha
  /// interval) and by every Hijri label in the app.
  static bool isRamadan(DateTime gregorianDay) =>
      fromGregorian(gregorianDay)?.month == 9;

  /// Gregorian days (UTC midnights) whose Hijri label under [offset]
  /// falls inside the given Hijri month, in order. The prayer times
  /// for these rows are still calculated for the Gregorian day itself.
  static List<DateTime> gregorianDaysOfHijriMonth(
    int year,
    int month, {
    int offset = 0,
  }) {
    final first = toGregorian(HijriDateValue(year, month, 1), offset: offset);
    if (first == null) return const [];
    final count = daysInMonth(year, month);
    return [
      for (var i = 0; i < count; i++)
        DateTime.utc(first.year, first.month, first.day + i),
    ];
  }

  static List<DateTime> gregorianDaysOfGregorianMonth(int year, int month) {
    final count = daysInGregorianMonth(year, month);
    return [for (var d = 1; d <= count; d++) DateTime.utc(year, month, d)];
  }
}

/// Persisted manual Hijri display offset (-2..+2 days), on-device only.
/// Cleared by delete-my-data (SharedPreferences wipe + [invalidateCache]).
class HijriOffsetService {
  HijriOffsetService._();

  static const prefsKey = 'hijri_offset_days';
  static int? _cached;
  static Future<void> _saveChain = Future<void>.value();

  static Future<int> load() async {
    if (_cached != null) return _cached!;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getInt(prefsKey);
      return _cached = HijriCalendar.clampOffset(raw ?? 0);
    } catch (_) {
      return _cached = 0;
    }
  }

  /// Saves are serialised in call order: rapid chip taps (+1 then
  /// -1) must persist the LAST choice, never whichever platform
  /// write happens to finish last.
  static Future<void> save(int offset) {
    final clamped = HijriCalendar.clampOffset(offset);
    final run = _saveChain.then((_) async {
      final prefs = await SharedPreferences.getInstance();
      final ok = await prefs.setInt(prefsKey, clamped);
      if (!ok) throw StateError('Failed to persist Hijri offset');
      _cached = clamped;
    });
    // A failed save must not poison the chain for the next tap,
    // while still reporting the failure to its own caller.
    _saveChain = run.catchError((_) {});
    return run;
  }

  static void invalidateCache() {
    _cached = null;
    _saveChain = Future<void>.value();
  }
}
