import '../../core/calendar/hijri_calendar.dart';

/// Phase 3 seasonal logic: Ramadan + Friday visibility/state.
///
/// Pure and clock-injected so every branch is unit-testable. The
/// Hijri side uses the app's single Umm al-Qura source
/// ([HijriCalendar]) with the user's display offset, matching the
/// Hijri label shown on the calendar screen. The offset only
/// relabels days for display here too: iftar/imsak instants always
/// come from the prayer calculation for the real Gregorian day and
/// are never shifted by it (see RamadanScreen).
///
/// Visibility rule (deliberate): the More entry and both sections
/// are ALWAYS reachable — hiding Ramadan/Friday outside their
/// season would make the content undiscoverable and untestable by
/// the user. Season only drives the highlight/badge and which
/// status line each section shows.
class SeasonalState {
  const SeasonalState({
    required this.today,
    required this.hijriToday,
    required this.isRamadan,
    required this.ramadanDay,
    required this.ramadanLength,
    required this.daysUntilRamadan,
    required this.nextRamadanStart,
    required this.isFriday,
    required this.isThursday,
    required this.daysUntilFriday,
  });

  /// Gregorian day (date fields only) the state was computed for.
  final DateTime today;

  /// Hijri label of [today] under the display offset; null outside
  /// the published Umm al-Qura range (1356–1500 AH).
  final HijriDateValue? hijriToday;

  final bool isRamadan;

  /// 1..30 during Ramadan, else null.
  final int? ramadanDay;

  /// 29 or 30 during Ramadan, else null.
  final int? ramadanLength;

  /// Whole days from [today] until the next 1 Ramadan label.
  /// 0 on the first day of Ramadan; null when out of range.
  final int? daysUntilRamadan;

  /// Gregorian day carrying the next 1 Ramadan label (today when
  /// Ramadan starts today, the current Ramadan's start is NOT
  /// returned once Ramadan has begun — see daysUntilRamadan).
  final DateTime? nextRamadanStart;

  final bool isFriday;
  final bool isThursday;

  /// 0 on Friday, 1 on Thursday, ... 6 on Saturday.
  final int daysUntilFriday;

  /// Days left in Ramadan including today (1 on the last day).
  int? get ramadanDaysRemaining => (ramadanDay == null || ramadanLength == null)
      ? null
      : ramadanLength! - ramadanDay! + 1;

  /// Last ten nights window (21 Ramadan onwards).
  bool get isLastTenNights => (ramadanDay ?? 0) >= 21;

  /// Odd night of the last ten (21/23/25/27/29): the nights Laylat
  /// al-Qadr is sought in. Label only; no date is asserted.
  bool get isOddLastTenNight => isLastTenNights && (ramadanDay! % 2 == 1);

  /// Al-Kahf highlight window: Thursday (from its evening in common
  /// practice; the app highlights the whole day rather than
  /// asserting a maghrib boundary it may not know without a
  /// location) and Friday.
  bool get kahfHighlighted => isThursday || isFriday;

  /// More-screen badge/highlight: in Ramadan, or Thu/Fri.
  bool get highlighted => isRamadan || kahfHighlighted;

  /// Ramadan is "near" for the countdown card: within 30 days.
  bool get ramadanNear =>
      !isRamadan && daysUntilRamadan != null && daysUntilRamadan! <= 30;
}

SeasonalState seasonalStateFor(DateTime day, {int hijriOffset = 0}) {
  final today = DateTime.utc(day.year, day.month, day.day);
  final hijri = HijriCalendar.fromGregorian(today, offset: hijriOffset);
  final isRamadan = hijri?.month == 9;

  int? daysUntil;
  DateTime? nextStart;
  if (hijri != null) {
    // Next 1 Ramadan strictly after today when already in Ramadan
    // past day 1; today itself when Ramadan starts today; the
    // coming Ramadan otherwise.
    final year = (hijri.month > 9 || (isRamadan && hijri.day > 1))
        ? hijri.year + 1
        : hijri.year;
    nextStart = HijriCalendar.toGregorian(
      HijriDateValue(year, 9, 1),
      offset: hijriOffset,
    );
    if (nextStart != null) {
      daysUntil = nextStart.difference(today).inDays;
    }
  }

  final weekday = today.weekday; // Mon=1 .. Fri=5, Thu=4
  return SeasonalState(
    today: today,
    hijriToday: hijri,
    isRamadan: isRamadan,
    ramadanDay: isRamadan ? hijri!.day : null,
    ramadanLength: isRamadan ? HijriCalendar.daysInMonth(hijri!.year, 9) : null,
    daysUntilRamadan: daysUntil,
    nextRamadanStart: nextStart,
    isFriday: weekday == DateTime.friday,
    isThursday: weekday == DateTime.thursday,
    daysUntilFriday: (DateTime.friday - weekday) % 7,
  );
}

/// Which fasting boundary comes next, for the Ramadan countdown.
enum FastingEvent { imsak, iftar }

class NextFastingEvent {
  const NextFastingEvent(this.event, this.at, this.isTomorrow);
  final FastingEvent event;

  /// Instant (UTC) of the boundary.
  final DateTime at;

  /// True when [at] belongs to tomorrow's calculation (next imsak
  /// after today's iftar).
  final bool isTomorrow;

  Duration remainingFrom(DateTime now) => at.difference(now);
}

/// Pure countdown decision: before today's Fajr -> imsak today;
/// Fajr..Maghrib -> iftar today; after Maghrib -> tomorrow's imsak
/// (null when tomorrow's Fajr was not calculated, e.g. polar edge).
/// Imsak is labelled as Fajr itself — the app invents no
/// minutes-before-Fajr offset.
NextFastingEvent? nextFastingEvent({
  required DateTime now,
  required DateTime fajrToday,
  required DateTime maghribToday,
  DateTime? fajrTomorrow,
}) {
  if (now.isBefore(fajrToday)) {
    return NextFastingEvent(FastingEvent.imsak, fajrToday, false);
  }
  if (now.isBefore(maghribToday)) {
    return NextFastingEvent(FastingEvent.iftar, maghribToday, false);
  }
  if (fajrTomorrow != null && now.isBefore(fajrTomorrow)) {
    return NextFastingEvent(FastingEvent.imsak, fajrTomorrow, true);
  }
  return null;
}

/// Friday sunan checklist items: short editorial labels only (no
/// quoted religious text — the dataset/Kahf carry the texts).
/// Ids are stable storage keys; order is the display order.
const List<String> kFridaySunanIds = [
  'ghusl',
  'miswak',
  'best_clothes',
  'perfume',
  'kahf',
  'salawat',
  'early_mosque',
  'dua_last_hour',
];

/// Storage key for one Friday's checklist: a new Friday starts
/// unchecked; last week's ticks never leak into this week.
/// [friday] is the Gregorian day of that Friday.
String fridayChecklistKey(DateTime friday) =>
    'friday_sunan_${friday.year.toString().padLeft(4, '0')}-'
    '${friday.month.toString().padLeft(2, '0')}-'
    '${friday.day.toString().padLeft(2, '0')}';

/// The Friday of the current week for [day] (today on Friday;
/// the coming Friday on Thu..Sat? No: Mon–Thu -> this week's
/// Friday ahead; Sat/Sun -> the Friday just passed is over, so
/// the NEXT Friday, letting users prepare; the checklist is
/// labelled with its date either way).
DateTime fridayOfWeek(DateTime day) {
  final today = DateTime.utc(day.year, day.month, day.day);
  final delta = (DateTime.friday - today.weekday) % 7;
  return today.add(Duration(days: delta));
}
