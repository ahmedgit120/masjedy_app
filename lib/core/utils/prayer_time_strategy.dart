abstract class PrayerTimeStrategy {
  /// Returns a formatted DateTime for display only.
  DateTime format(DateTime time, String prayerName, {String? countryCode});
}

class ScientificStrategy implements PrayerTimeStrategy {
  @override
  DateTime format(DateTime time, String prayerName, {String? countryCode}) =>
      time;
}

class MosqueStrategy implements PrayerTimeStrategy {
  /// Country-based minute offsets. Values are in minutes applied to the
  /// raw API time for display only. These offsets must NOT be applied to
  /// notifications, scheduling, or cached values.
  static const Map<String, Map<String, int>> _offsets = {
    'KW': {'fajr': 3, 'dhuhr': 1, 'maghrib': 1, 'isha': 1},
    // Add other country overrides here.
  };

  @override
  DateTime format(DateTime time, String prayerName, {String? countryCode}) {
    if (countryCode == null) return time;
    final map = _offsets[countryCode.toUpperCase()];
    if (map == null) return time;
    final key = prayerName.toLowerCase();
    final minutes = map[key];
    if (minutes == null || minutes == 0) return time;
    return time.add(Duration(minutes: minutes));
  }
}
