import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app_logger.dart';
import 'prayer_notification_config.dart';

/// Phase 9 home-screen widgets (Android App Widgets + iOS WidgetKit).
///
/// Data sharing, no new package:
/// - Dart publishes one JSON payload (below) into SharedPreferences
///   under [payloadKey] on EVERY successful prayer schedule — the
///   same call that (re)schedules notifications, so foreground load,
///   settings changes, language change (via home reload) and the
///   background maintenance reschedule all refresh the widgets with
///   exactly the times the notifications use. There is no second
///   calculation path that could disagree with the adhan.
/// - Android: the widget providers read the payload straight from
///   the `FlutterSharedPreferences` file (key `flutter.` +
///   [payloadKey], shared_preferences' on-disk format). A method
///   channel broadcast asks the launcher to redraw immediately when
///   the app process is in the foreground; from the background
///   isolate the channel is not registered, so the payload lands
///   silently and the launcher's 30-minute `updatePeriodMillis`
///   (the platform minimum) redraws it. The countdown itself is a
///   Chronometer, so it ticks every second between redraws.
/// - iOS: the same channel hands the payload to AppDelegate, which
///   writes it into the App Group suite [appGroupId] and reloads
///   WidgetKit timelines. The extension target itself still has to
///   be created in Xcode on a Mac — see docs/phase9-widgets.md;
///   nothing here claims an iOS build was verified.
/// - Delete-my-data: [clear] runs from
///   NotificationService.cancelAllPrayerNotifications, so the
///   payload (which contains prayer times for the saved place, but
///   no coordinates) is removed with everything else, including the
///   iOS App Group copy that prefs.clear() cannot reach.
///
/// Payload v1:
/// {
///   "v": 1,
///   "language": "ar" | "en",
///   "timezone": "IANA zone of the prayer place",
///   "updatedAtEpochMs": 0,
///   "days": [ { "date": "yyyy-MM-dd",
///               "prayers": [ {"name": "Fajr", "epochMs": 0}, ... ] },
///             ... up to 30 days ]
/// }
/// Times are absolute instants; native code formats them in
/// [timezone] so a manually picked city in another zone shows its
/// own wall-clock times, matching the app screen.
class HomeWidgetService {
  HomeWidgetService._();

  static const String payloadKey = 'widget_payload_v1';
  static const String channelName = 'com.example.mosques_app/home_widget';

  /// Must match Runner.entitlements, the widget extension's
  /// entitlements and the App Group registered for the bundle id.
  static const String appGroupId = 'group.com.example.mosquesApp';

  /// 30 days = the full Android notification horizon, so the
  /// widget never goes stale while adhan is still scheduled
  /// (iOS publishes only its 8-day horizon, so its timeline is
  /// unaffected). Size-checked: a 30-day payload encodes to
  /// ~8.5 KB of JSON — trivial for SharedPreferences/App Group.
  static const int maxDays = 30;

  static const MethodChannel _channel = MethodChannel(channelName);

  /// Pure payload builder (unit-tested). Only complete days (all six
  /// canonical entries) are kept, in canonical order regardless of
  /// map iteration order; returns null when no complete day exists,
  /// so a broken/empty schedule can never blank a working widget.
  static Map<String, dynamic>? buildPayload(
    List<Map<String, DateTime>> prayerDays, {
    required String languageCode,
    required String? ianaTimezone,
    required DateTime updatedAt,
  }) {
    final days = <Map<String, dynamic>>[];
    for (final day in prayerDays) {
      if (days.length >= maxDays) break;
      if (!kPrayerOrder.every(day.containsKey)) continue;
      final first = day[kPrayerOrder.first]!;
      days.add({
        'date':
            '${first.year.toString().padLeft(4, '0')}-'
            '${first.month.toString().padLeft(2, '0')}-'
            '${first.day.toString().padLeft(2, '0')}',
        'prayers': [
          for (final name in kPrayerOrder)
            {'name': name, 'epochMs': day[name]!.millisecondsSinceEpoch},
        ],
      });
    }
    if (days.isEmpty) return null;
    return {
      'v': 1,
      'language': languageCode == 'ar' ? 'ar' : 'en',
      'timezone': ianaTimezone ?? '',
      'updatedAtEpochMs': updatedAt.millisecondsSinceEpoch,
      'days': days,
    };
  }

  /// Parses a stored payload; null on anything malformed (corrupt
  /// prefs must show the widget's "open the app" state, not crash).
  static Map<String, dynamic>? parsePayload(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic> || decoded['v'] != 1) return null;
      final days = decoded['days'];
      if (days is! List || days.isEmpty) return null;
      for (final day in days) {
        if (day is! Map || day['prayers'] is! List) return null;
        for (final p in day['prayers'] as List) {
          if (p is! Map || p['name'] is! String || p['epochMs'] is! int) {
            return null;
          }
        }
      }
      return decoded;
    } catch (_) {
      return null;
    }
  }

  /// All prayer instants in the payload, chronological.
  static List<({String name, int epochMs})> flatPrayers(
    Map<String, dynamic> payload,
  ) {
    final out = <({String name, int epochMs})>[];
    for (final day in payload['days'] as List) {
      for (final p in (day as Map)['prayers'] as List) {
        final m = p as Map;
        out.add((name: m['name'] as String, epochMs: m['epochMs'] as int));
      }
    }
    out.sort((a, b) => a.epochMs.compareTo(b.epochMs));
    return out;
  }

  /// Next prayer strictly after [nowMs], or null when the payload
  /// has run out (app not opened/rescheduled for >30 days): widgets
  /// then show the stale/open-app state instead of a wrong time.
  static ({String name, int epochMs})? nextPrayer(
    Map<String, dynamic> payload,
    int nowMs,
  ) {
    for (final p in flatPrayers(payload)) {
      if (p.epochMs > nowMs) return p;
    }
    return null;
  }

  static String localizedName(String name, String languageCode) =>
      languageCode == 'ar' ? (kArabicNames[name] ?? name) : name;

  /// True when the prayer at [epochMs] belongs to a later payload
  /// day than "today" at [nowMs] — i.e. after Isha, the next
  /// Fajr and the table the widget rolls to are TOMORROW's and
  /// must be labelled as such, not presented as today's. Pure
  /// mirror of the Kotlin/Swift logic (which compares calendar
  /// dates in the payload timezone; payload days are consecutive
  /// calendar days, so day-index comparison is equivalent).
  static bool isTomorrow(Map<String, dynamic> payload, int epochMs, int nowMs) {
    final target = _dayIndexOf(payload, epochMs);
    if (target <= 0) return false;
    // Today's index: the day containing now, else the day of the
    // most recent past prayer (after Isha), else -1 (before the
    // first payload day's Fajr: that day IS today).
    var today = -1;
    final days = payload['days'] as List;
    for (var i = 0; i < days.length; i++) {
      final prayers = (days[i] as Map)['prayers'] as List;
      if (prayers.isEmpty) continue;
      final first = (prayers.first as Map)['epochMs'] as int;
      final last = (prayers.last as Map)['epochMs'] as int;
      if (nowMs >= first && nowMs <= last) today = i;
      if (last <= nowMs) today = i;
    }
    return target > today && today >= 0;
  }

  static int _dayIndexOf(Map<String, dynamic> payload, int epochMs) {
    final days = payload['days'] as List;
    for (var i = 0; i < days.length; i++) {
      final prayers = (days[i] as Map)['prayers'] as List;
      if (prayers.any((p) => (p as Map)['epochMs'] == epochMs)) return i;
    }
    return -1;
  }

  static String tomorrowLabel(String languageCode) =>
      languageCode == 'ar' ? 'غدًا' : 'Tomorrow';

  /// Publish/clear are serialized through one queue with a
  /// generation counter: a clear (delete-my-data) invalidates any
  /// publish still in flight, and a stale publish can never land
  /// after a newer one and resurrect old times on the widget.
  static Future<void> _queue = Future<void>.value();
  static int _generation = 0;

  /// Publishes [prayerDays] to the widgets. Best-effort by design:
  /// a widget failure must never fail notification scheduling, so
  /// every error is logged and swallowed. Returns true when a
  /// payload was stored.
  static Future<bool> publish(
    List<Map<String, DateTime>> prayerDays, {
    required String languageCode,
    required String? ianaTimezone,
    SharedPreferences? prefsOverride,
    Future<void> Function(String method, String payload)? channelOverride,
  }) {
    final generation = _generation;
    final run = _queue.then((_) async {
      if (generation != _generation) return false; // cleared meanwhile
      try {
        final payload = buildPayload(
          prayerDays,
          languageCode: languageCode,
          ianaTimezone: ianaTimezone,
          updatedAt: DateTime.now(),
        );
        if (payload == null) return false;
        final encoded = jsonEncode(payload);
        final prefs = prefsOverride ?? await SharedPreferences.getInstance();
        if (generation != _generation) return false;
        await prefs.setString(payloadKey, encoded);
        await _invoke('update', encoded, channelOverride);
        return true;
      } catch (e) {
        AppLogger.exception('HomeWidgetService.publish', e);
        return false;
      }
    });
    _queue = run.then((_) {}, onError: (Object _) {});
    return run;
  }

  /// Removes the payload everywhere Dart can reach (prefs + iOS App
  /// Group via channel) and asks launchers to redraw to the empty
  /// state. Best-effort, like [publish]. Bumps the generation so
  /// no in-flight or queued publish can resurrect the payload.
  static Future<void> clear({
    SharedPreferences? prefsOverride,
    Future<void> Function(String method, String payload)? channelOverride,
  }) {
    _generation++;
    final run = _queue.then((_) async {
      try {
        final prefs = prefsOverride ?? await SharedPreferences.getInstance();
        await prefs.remove(payloadKey);
      } catch (e) {
        AppLogger.exception('HomeWidgetService.clear.prefs', e);
      }
      await _invoke('clear', '', channelOverride);
    });
    _queue = run.then((_) {}, onError: (Object _) {});
    return run;
  }

  static Future<void> _invoke(
    String method,
    String payload,
    Future<void> Function(String method, String payload)? override,
  ) async {
    try {
      if (override != null) {
        await override(method, payload);
      } else {
        await _channel.invokeMethod<void>(method, {'payload': payload});
      }
    } on MissingPluginException {
      // Background isolate / tests / desktop: payload is already in
      // prefs; Android redraws on its update period, iOS on next
      // foreground publish. Not an error.
    } catch (e) {
      AppLogger.exception('HomeWidgetService.channel.$method', e);
    }
  }
}
