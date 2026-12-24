import 'dart:async';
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
    final Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } catch (_) {
      return {};
    }
    if (decoded is! Map) return {};
    // Per-entry salvage: one corrupt day (wrong type, bad key)
    // must not wipe a year of tracking — skip only that entry.
    final out = <String, Set<String>>{};
    for (final e in decoded.entries) {
      final key = '${e.key}';
      if (!_isDayKey(key) || e.value is! List) continue;
      out[key] = {
        for (final task in e.value as List)
          if (task is String && worshipTasks.contains(task)) task,
      };
    }
    return out;
  }

  static bool _isDayKey(String key) {
    if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(key)) return false;
    final d = DateTime.tryParse(key);
    // Reject overflow dates DateTime would normalise (2026-02-31).
    return d != null && worshipDayKey(d) == key;
  }

  static String encode(Map<String, Set<String>> data) {
    // keep last 365 days from newest entry/today handled by prune
    return jsonEncode(data.map((k, v) => MapEntry(k, v.toList()..sort())));
  }

  static Map<String, Set<String>> prune(
    Map<String, Set<String>> data,
    DateTime today,
  ) {
    final todayDate = DateTime(today.year, today.month, today.day);
    final cutoff = todayDate.subtract(const Duration(days: 364));
    return Map.fromEntries(
      data.entries.where((e) {
        if (!_isDayKey(e.key)) return false;
        final d = DateTime.parse(e.key);
        // Future entries (clock moved back / corrupt data) are
        // pruned too: they would otherwise inflate streaks and
        // survive every save forever.
        return !d.isBefore(cutoff) && !d.isAfter(todayDate);
      }),
    );
  }

  static Future<Map<String, Set<String>>> load() async {
    final p = await SharedPreferences.getInstance();
    return prune(decode(p.getString(prefsKey)), DateTime.now());
  }

  /// Serialized saves: rapid toggles must land in order, never
  /// with an older snapshot overwriting a newer one.
  static Future<void> _saveQueue = Future<void>.value();

  static Future<void> save(Map<String, Set<String>> data) {
    // Snapshot now: the caller may mutate/replace its map before
    // this queued write runs.
    final snapshot = {
      for (final e in data.entries) e.key: {...e.value},
    };
    final run = _saveQueue.then((_) async {
      final p = await SharedPreferences.getInstance();
      await p.setString(prefsKey, encode(prune(snapshot, DateTime.now())));
    });
    _saveQueue = run.catchError((Object _) {});
    return run;
  }

  /// Backfill window guard: a day may be edited only within the
  /// tracked last-365-days window and never in the future.
  static bool isEditableDay(DateTime day, DateTime today) {
    final d = DateTime(day.year, day.month, day.day);
    final t = DateTime(today.year, today.month, today.day);
    return !d.isAfter(t) && !d.isBefore(t.subtract(const Duration(days: 364)));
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
