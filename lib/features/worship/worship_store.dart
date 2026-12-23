import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';

const worshipTasks = [
  'fajr',
  'dhuhr',
  'asr',
  'maghrib',
  'isha',
  'morning_adhkar',
  'evening_adhkar',
  'quran',
];
String worshipDayKey(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

class WorshipStore {
  static const prefsKey = 'worship_tracking_v1';
  static Map<String, Set<String>> decode(String? raw) {
    if (raw == null || raw.isEmpty) return {};
    try {
      final m = jsonDecode(raw) as Map<String, dynamic>;
      return m.map(
        (k, v) => MapEntry(
          k,
          (v as List).map((e) => '$e').where(worshipTasks.contains).toSet(),
        ),
      );
    } catch (_) {
      return {};
    }
  }

  static String encode(Map<String, Set<String>> data) {
    // keep last 365 days from newest entry/today handled by prune
    return jsonEncode(data.map((k, v) => MapEntry(k, v.toList()..sort())));
  }

  static Map<String, Set<String>> prune(
    Map<String, Set<String>> data,
    DateTime today,
  ) {
    final cutoff = DateTime(
      today.year,
      today.month,
      today.day,
    ).subtract(const Duration(days: 364));
    return Map.fromEntries(
      data.entries.where((e) {
        final d = DateTime.tryParse(e.key);
        return d != null && !d.isBefore(cutoff);
      }),
    );
  }

  static Future<Map<String, Set<String>>> load() async {
    final p = await SharedPreferences.getInstance();
    return prune(decode(p.getString(prefsKey)), DateTime.now());
  }

  static Future<void> save(Map<String, Set<String>> data) async {
    final p = await SharedPreferences.getInstance();
    await p.setString(prefsKey, encode(prune(data, DateTime.now())));
  }

  static int streak(Map<String, Set<String>> data, DateTime today) {
    var d = DateTime(today.year, today.month, today.day);
    if ((data[worshipDayKey(d)] ?? {}).isEmpty) {
      d = d.subtract(const Duration(days: 1));
    }
    var n = 0;
    while ((data[worshipDayKey(d)] ?? {}).isNotEmpty) {
      n++;
      d = d.subtract(const Duration(days: 1));
    }
    return n;
  }

  static double completion(
    Map<String, Set<String>> data,
    DateTime end,
    int days,
  ) {
    var done = 0;
    for (var i = 0; i < days; i++) {
      final d = DateTime(
        end.year,
        end.month,
        end.day,
      ).subtract(Duration(days: i));
      done += (data[worshipDayKey(d)] ?? {}).length;
    }
    return days == 0 ? 0 : done / (days * worshipTasks.length);
  }
}
