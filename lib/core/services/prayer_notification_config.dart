class PrayerNotificationConfig {
  final String callChannelId;
  final String azanChannelId;
  final String channelName;
  final String channelDescription;
  final String callSound; // raw resource name, e.g. 'fajr_call'
  final String azanSound; // raw resource name, e.g. 'fajr_azan'
  // True for prayers that have no Azan (e.g. Sunrise) — always uses callSound.
  final bool alwaysCallOnly;

  const PrayerNotificationConfig({
    required this.callChannelId,
    required this.azanChannelId,
    required this.channelName,
    required this.channelDescription,
    required this.callSound,
    required this.azanSound,
    this.alwaysCallOnly = false,
  });

  String channelId({required bool azanEnabled}) =>
      (!alwaysCallOnly && azanEnabled) ? azanChannelId : callChannelId;

  String channelDisplayName({required bool azanEnabled}) =>
      (!alwaysCallOnly && azanEnabled) ? '$channelName + Azan' : channelName;

  String sound({required bool azanEnabled}) =>
      (!alwaysCallOnly && azanEnabled) ? azanSound : callSound;
}

// ── Shared constants ──────────────────────────────────────────────────────────

const kPreAlertChannelId = 'prayer_pre_alert_v2';
const kPreAlertChannelName = 'Prayer Pre-Alert';
const kPreAlertChannelDesc = 'Notifies 15 minutes before each prayer';

/// Channels from previous architectures that must be deleted on first run
/// so Android can recreate them with the correct (new) settings.
const kLegacyChannelIds = <String>[
  'prayer_times_channel',
  'prayer_at_time_v2',
  'prayer_fajr_v2',
  'prayer_sunrise_v2',
  'prayer_dhuhr_v2',
  'prayer_asr_v2',
  'prayer_maghrib_v2',
  'prayer_isha_v2',
  'prayer_azan_v2', // old shared azan channel
];

// ── Per-prayer configs ────────────────────────────────────────────────────────

const kPrayerConfigs = <String, PrayerNotificationConfig>{
  'Sunrise': PrayerNotificationConfig(
    callChannelId: 'prayer_sunrise_call_v1',
    azanChannelId: 'prayer_sunrise_call_v1',
    channelName: 'Sunrise Time',
    channelDescription: 'Notification for Sunrise time',
    callSound: 'fajr_call',
    azanSound: 'fajr_call',
    alwaysCallOnly: true,
  ),
  'Fajr': PrayerNotificationConfig(
    callChannelId: 'prayer_fajr_call_v1',
    azanChannelId: 'prayer_fajr_azan_v1',
    channelName: 'Fajr Prayer Time',
    channelDescription: 'Notification for Fajr prayer time',
    callSound: 'fajr_call',
    azanSound: 'fajr_azan',
  ),
  'Dhuhr': PrayerNotificationConfig(
    callChannelId: 'prayer_dhuhr_call_v1',
    azanChannelId: 'prayer_dhuhr_azan_v1',
    channelName: 'Dhuhr Prayer Time',
    channelDescription: 'Notification for Dhuhr prayer time',
    callSound: 'dhuhr_call',
    azanSound: 'dhuhr_azan',
  ),
  'Asr': PrayerNotificationConfig(
    callChannelId: 'prayer_asr_call_v1',
    azanChannelId: 'prayer_asr_azan_v1',
    channelName: 'Asr Prayer Time',
    channelDescription: 'Notification for Asr prayer time',
    callSound: 'asr_call',
    azanSound: 'asr_azan',
  ),
  'Maghrib': PrayerNotificationConfig(
    callChannelId: 'prayer_maghrib_call_v1',
    azanChannelId: 'prayer_maghrib_azan_v1',
    channelName: 'Maghrib Prayer Time',
    channelDescription: 'Notification for Maghrib prayer time',
    callSound: 'maghrib_call',
    azanSound: 'maghrib_azan',
  ),
  'Isha': PrayerNotificationConfig(
    callChannelId: 'prayer_isha_call_v1',
    azanChannelId: 'prayer_isha_azan_v1',
    channelName: 'Isha Prayer Time',
    channelDescription: 'Notification for Isha prayer time',
    callSound: 'isha_call',
    azanSound: 'isha_azan',
  ),
};

/// Fallback used when a prayer name doesn't match (e.g. test notifications).
const kFallbackPrayerConfig = PrayerNotificationConfig(
  callChannelId: 'prayer_fajr_call_v1',
  azanChannelId: 'prayer_fajr_azan_v1',
  channelName: 'Fajr Prayer Time',
  channelDescription: 'Notification for Fajr prayer time',
  callSound: 'fajr_call',
  azanSound: 'fajr_azan',
);

/// How far ahead notifications are pre-scheduled, per platform.
///
/// The horizon is the real guarantee when the app is not opened:
/// background maintenance (WorkManager/BGTask) is best-effort and can
/// be deferred or killed, so coverage must not depend on it running.
///
/// - Android has no 64-notification cap: 30 days x 6 prayers x
///   (15-min pre-alert + at-time) = 360 exact alarm-clock alarms.
///   Opening the app once covers a month of absence.
/// - iOS keeps only the soonest 64 pending notifications, so the
///   at-time adhan is prioritised over the pre-alert: at-time for
///   8 days (48) + pre-alerts for the nearest 2 days (12) = 60,
///   safely under 64. Opening the app once covers a week of absence
///   with adhan intact; pre-alerts resume on the next open/background
///   refresh.
class NotificationHorizonPolicy {
  final int atTimeDays;
  final int preAlertDays;

  const NotificationHorizonPolicy({
    required this.atTimeDays,
    required this.preAlertDays,
  });

  static const android = NotificationHorizonPolicy(
    atTimeDays: 30,
    preAlertDays: 30,
  );
  static const ios = NotificationHorizonPolicy(atTimeDays: 8, preAlertDays: 2);

  factory NotificationHorizonPolicy.forPlatform({required bool isIOS}) =>
      isIOS ? ios : android;

  /// Supported horizon bounds. The production policies above and
  /// the test-seam policies (2/2, 3/3) are inside them; anything
  /// outside (zero/negative days, a horizon longer than the
  /// legacy-ID recognition window, or more pre-alert days than
  /// at-time days) is a caller bug and is rejected at the
  /// scheduling entry point instead of silently scheduling an
  /// unbounded or empty horizon.
  bool get isWithinSupportedBounds =>
      atTimeDays >= 1 &&
      atTimeDays <= kMaxHorizonDays &&
      preAlertDays >= 0 &&
      preAlertDays <= atTimeDays;

  /// Worst-case pending notifications (full future days).
  int get maxPending => kMaxPrayers * (atTimeDays + preAlertDays);
}

/// Legacy relative-day notification IDs. The old scheme assigned
/// `base + dayIndex * kMaxPrayers + prayerIndex`, where dayIndex was
/// relative to the day the horizon was (re)scheduled: the same ID
/// meant a different calendar day after every roll-forward, so each
/// new day invalidated every stored signature and recreated the
/// whole horizon. These bases are kept ONLY so pending notifications
/// from that scheme (and the even older pre 100-129 / at-time
/// 200-229 / azan 300-305 5-day scheme) are recognised as ours and
/// cancelled during migration. Never schedule with them again.
const kPreAlertBaseId = 1000;
const kAtTimeBaseId = 2000;
const kMaxPrayers = 6;
const kMaxHorizonDays = 30;

/// Absolute epoch-day notification IDs (current scheme).
///
/// `id = kNotificationIdBase + epochDay * 12 + slot`, where epochDay
/// is whole days since 1970-01-01 for the prayer's calendar date in
/// the prayer location's timezone, and slot is prayerIndex (0-5) for
/// the at-time notification or prayerIndex + 6 for its pre-alert.
/// The same prayer on the same calendar date therefore keeps the
/// same ID no matter which day the horizon is rolled forward from,
/// and different dates/prayers/kinds can never collide. IDs stay
/// far inside the signed 32-bit range Android requires
/// (epochDay ~21000 in 2027 gives ids around 1.25M).
const kNotificationIdBase = 1000000;
const kNotificationSlotsPerDay = 2 * kMaxPrayers;

/// Whole days from 1970-01-01 to the given calendar date.
int epochDayForDate(int year, int month, int day) =>
    DateTime.utc(year, month, day).difference(DateTime.utc(1970)).inDays;

/// Absolute notification ID for one prayer on one calendar date.
int notificationIdForEpochDay({
  required int epochDay,
  required int prayerIndex,
  required bool isPreAlert,
}) {
  assert(epochDay >= 0);
  assert(prayerIndex >= 0 && prayerIndex < kMaxPrayers);
  return kNotificationIdBase +
      epochDay * kNotificationSlotsPerDay +
      (isPreAlert ? kMaxPrayers : 0) +
      prayerIndex;
}

/// True for IDs in the current epoch-day scheme.
bool isEpochDayNotificationId(int id) =>
    id >= kNotificationIdBase && id <= 0x7fffffff;

/// Canonical scheduling order; IDs are assigned in this order every time,
/// regardless of map iteration order at call sites.
const kPrayerOrder = <String>[
  'Fajr',
  'Sunrise',
  'Dhuhr',
  'Asr',
  'Maghrib',
  'Isha',
];

/// Arabic prayer names for notification titles.
const kArabicNames = <String, String>{
  'Fajr': 'الفجر',
  'Sunrise': 'الشروق',
  'Dhuhr': 'الظهر',
  'Asr': 'العصر',
  'Maghrib': 'المغرب',
  'Isha': 'العشاء',
  'Test': 'اختبار',
};

/// Phase 8 Fajr alarm IDs: one per calendar day,
/// `kFajrAlarmIdBase + epochDay`. Distinct from the epoch-day
/// prayer scheme (which reaches this range only in ~170 years)
/// and recognised as managed so delete-my-data and stale-diff
/// cancellation always clean alarms up.
const kFajrAlarmIdBase = 2000000;

int fajrAlarmIdForEpochDay(int epochDay) => kFajrAlarmIdBase + epochDay;

bool isFajrAlarmNotificationId(int id) =>
    id >= kFajrAlarmIdBase && id < kFajrAlarmIdBase + 100000;
