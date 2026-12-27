import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app_logger.dart';
import 'data_epoch.dart';
import 'prayer_notification_config.dart';

/// Cross-isolate delete-my-data tombstone.
///
/// The foreground [DataEpoch] is invisible to the background
/// isolate, and `onboarding_done` alone is not a tombstone: it is
/// only wiped by the final `prefs.clear()`, so a maintenance run
/// that started before the delete could pass every gate, finish
/// after the clear, and resurrect notifications / widget payload
/// / native lock schedules. This durable marker fixes that:
///
/// - Delete writes `deleted:<token>` FIRST, before cancelling
///   anything, and re-writes the same value after `prefs.clear()`
///   (the clear would otherwise erase the tombstone itself).
/// - A background run captures the raw value when it starts and
///   re-checks it after [SharedPreferences.reload] before every
///   write / native op / schedule. It may proceed only while the
///   value is unchanged AND not a `deleted:` value (a run that
///   starts mid-delete captures `deleted:` and is refused), and
///   onboarding is still done.
/// - Re-onboarding rotates the marker to a fresh `active:<token>`
///   (see BackgroundRescheduleService.registerTasks). A pre-delete
///   run that somehow survives until after re-onboarding therefore
///   still sees a changed value and is refused, instead of
///   resurrecting the old place's horizon over the new setup.
/// - The value is also handed to the iOS App Group through the
///   existing home_widget channel (`setDeleteTombstone` /
///   `clearDeleteTombstone`) so extensions can refuse stale work
///   too. Native handlers for those two methods are still needed;
///   until they land the channel call fails soft and the prefs
///   tombstone above is the enforced gate for Dart isolates.
///
/// Lives in this file because it is the lowest common import of
/// every gated path (notification, background, app-lock, delete)
/// without an import cycle.
class DeleteTombstone {
  DeleteTombstone._();

  static const String prefsKey = 'delete_my_data_tombstone_v1';
  static const String _deletedPrefix = 'deleted:';
  static const String _activePrefix = 'active:';

  static int _counter = 0;

  static String _newToken() =>
      '${DateTime.now().microsecondsSinceEpoch}-${_counter++}';

  static bool isDeletedValue(String? value) =>
      value != null && value.startsWith(_deletedPrefix);

  /// Pure gate decision (unit-tested): [captured] is the raw value
  /// the run saw at start, [current] the value after a fresh
  /// reload. Legacy installs have no marker at all (null == null
  /// is allowed while onboarding is done).
  static DeleteGateState evaluate({
    required String? captured,
    required String? current,
    required bool onboardingDone,
  }) {
    if (isDeletedValue(current) || !onboardingDone) {
      return DeleteGateState.deleted;
    }
    if (current != captured || isDeletedValue(captured)) {
      // Marker rotated (delete + re-onboard, or first activation)
      // since this run started: a newer owner has the horizon.
      // Abort, but do NOT self-cancel — the new setup's schedules
      // are not this run's to remove.
      return DeleteGateState.superseded;
    }
    return DeleteGateState.allowed;
  }

  /// Captures the current marker after a reload. Call once at the
  /// start of a background run and pass the capture to every
  /// gated step of that run.
  static Future<DeleteTombstoneCapture> capture(SharedPreferences prefs) async {
    await prefs.reload();
    return DeleteTombstoneCapture(prefs.getString(prefsKey));
  }

  /// Reloads and evaluates the gate for a run that captured
  /// [capture] at its start. A null [capture] means the caller
  /// did not capture at run start; the marker is then read now
  /// and used as its own capture, which still refuses a
  /// `deleted:` marker / wiped onboarding, just without the
  /// re-onboarding rotation protection.
  static Future<DeleteGateState> check(
    SharedPreferences prefs, {
    DeleteTombstoneCapture? capture,
  }) async {
    await prefs.reload();
    final current = prefs.getString(prefsKey);
    return evaluate(
      // NOT `capture?.value ?? current`: a captured null (legacy
      // install, no marker at run start) is a real capture and
      // must stay null, or a pre-delete run would compare the
      // rotated `active:` marker against itself and be allowed
      // to resurrect the old setup after re-onboarding.
      captured: capture == null ? current : capture.value,
      current: current,
      onboardingDone: prefs.getBool('onboarding_done') ?? false,
    );
  }

  static Future<bool> allows(
    SharedPreferences prefs, {
    DeleteTombstoneCapture? capture,
  }) async => await check(prefs, capture: capture) == DeleteGateState.allowed;

  /// Writes the durable `deleted:` marker. Delete-my-data calls
  /// this before anything else and again (same [value]) after
  /// `prefs.clear()`. Returns the stored value, or null when the
  /// prefs write itself failed (the wipe must then report a
  /// partial failure, never claim the gate was armed).
  static Future<String?> writeDeleted({
    String? value,
    SharedPreferences? prefsOverride,
    Future<void> Function(String method, String payload)? channelOverride,
  }) async {
    final stored = value ?? '$_deletedPrefix${_newToken()}';
    try {
      final prefs = prefsOverride ?? await SharedPreferences.getInstance();
      final ok = await prefs.setString(prefsKey, stored);
      if (!ok) return null;
      await prefs.reload();
      if (prefs.getString(prefsKey) != stored) return null;
    } catch (e) {
      AppLogger.exception('DeleteTombstone.writeDeleted', e);
      return null;
    }
    // App Group copy for extensions (native handler in AppDelegate;
    // monitor refuses stale work while it is present). Best-effort: prefs above is the Dart gate.
    await HomeWidgetService._invoke(
      'setDeleteTombstone',
      stored,
      channelOverride,
    );
    return stored;
  }

  /// Rotates a `deleted:` (or absent legacy) marker to a fresh
  /// `active:` value once onboarding is done again, so new
  /// background runs are allowed and pre-delete runs stay refused
  /// by the value change. No-op while onboarding is not done or
  /// an `active:` marker already exists (rotating on every launch
  /// would needlessly abort in-flight maintenance).
  static Future<void> activateIfOnboarded({
    SharedPreferences? prefsOverride,
    Future<void> Function(String method, String payload)? channelOverride,
  }) async {
    try {
      final prefs = prefsOverride ?? await SharedPreferences.getInstance();
      await prefs.reload();
      if (!(prefs.getBool('onboarding_done') ?? false)) return;
      final current = prefs.getString(prefsKey);
      if (current != null && current.startsWith(_activePrefix)) return;
      await prefs.setString(prefsKey, '$_activePrefix${_newToken()}');
      await HomeWidgetService._invoke(
        'clearDeleteTombstone',
        '',
        channelOverride,
      );
    } catch (e) {
      AppLogger.exception('DeleteTombstone.activate', e);
    }
  }
}

/// Outcome of a [DeleteTombstone] gate check.
enum DeleteGateState {
  /// Unchanged marker, onboarding done: proceed.
  allowed,

  /// Delete in progress/done (or onboarding wiped): stop, and
  /// self-cancel anything this run already scheduled/wrote.
  deleted,

  /// Marker rotated since the run started (re-onboarding): stop,
  /// but leave the new setup's schedules alone.
  superseded,
}

/// Raw tombstone value captured at the start of a background run.
/// Wrapped so "captured null" (legacy, no marker) is distinct
/// from "did not capture".
class DeleteTombstoneCapture {
  const DeleteTombstoneCapture(this.value);
  final String? value;
}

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
  static const String appGroupId = 'group.com.masjedy.app';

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
    int? epoch,
    bool requireOnboardingGate = false,
    DeleteTombstoneCapture? tombstoneCapture,
  }) {
    final startEpoch = epoch ?? DataEpoch.current;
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
        if (!DataEpoch.isCurrent(startEpoch)) return false;
        // Cross-isolate tombstone: a background publish racing
        // delete-my-data re-reads the durable marker after reload
        // and must not resurrect the payload (prefs or App Group).
        if (requireOnboardingGate &&
            !await DeleteTombstone.allows(prefs, capture: tombstoneCapture)) {
          return false;
        }
        if (generation != _generation || !DataEpoch.isCurrent(startEpoch)) {
          return false;
        }
        await prefs.setString(payloadKey, encoded);
        // Re-check AFTER the write, before the native App Group
        // update: delete landing during the write must remove
        // what we just wrote and never reach the channel.
        final gateAfterWrite = requireOnboardingGate
            ? await DeleteTombstone.check(prefs, capture: tombstoneCapture)
            : DeleteGateState.allowed;
        if (!DataEpoch.isCurrent(startEpoch) ||
            gateAfterWrite != DeleteGateState.allowed) {
          await prefs.remove(payloadKey);
          if (gateAfterWrite == DeleteGateState.deleted ||
              !DataEpoch.isCurrent(startEpoch)) {
            // Also drop any earlier App Group copy: the delete's
            // own clear may already have run before this publish.
            await _invoke('clear', '', channelOverride);
          }
          return false;
        }
        await _invoke('update', encoded, channelOverride);
        // Final check: delete landing during the channel update
        // (its clear ran before our update landed) must not leave
        // the deleted place on the widget.
        if (requireOnboardingGate &&
            await DeleteTombstone.check(prefs, capture: tombstoneCapture) ==
                DeleteGateState.deleted) {
          await prefs.remove(payloadKey);
          await _invoke('clear', '', channelOverride);
          return false;
        }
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
