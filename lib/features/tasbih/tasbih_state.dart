import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// One preset dhikr. [suggestedTarget] is applied when the user picks
/// it from the sheet (33 for the post-prayer sequence, 100 for the
/// rest); the user can still change the target afterwards.
class TasbihDhikr {
  const TasbihDhikr(this.id, this.suggestedTarget);
  final String id;
  final int suggestedTarget;
}

const List<TasbihDhikr> kTasbihPresets = [
  TasbihDhikr('subhan_allah', 33),
  TasbihDhikr('alhamdulillah', 33),
  TasbihDhikr('allahu_akbar', 33),
  TasbihDhikr('la_ilaha_illa_allah', 100),
  TasbihDhikr('astaghfirullah', 100),
  TasbihDhikr('salawat', 100),
];

/// Selectable round targets; 0 means free counting with no limit.
const List<int> kTasbihTargets = [33, 100, 500, 1000, 0];

/// How the bead ring represents a target. Drawing 500/1000 individual
/// beads would be an unreadable smear, so large targets group counts
/// per bead while keeping the ring dense and milestone-marked:
/// 33 → 33 beads ×1, 100 → 100 beads ×1 (like a real 99-bead tasbih),
/// 500 → 100 beads ×5, 1000 → 100 beads ×10, free → 33 beads cycling.
({int beads, int perBead, int milestoneEvery}) tasbihBeadLayout(int target) {
  switch (target) {
    case 100:
      return (beads: 100, perBead: 1, milestoneEvery: 33);
    case 500:
      return (beads: 100, perBead: 5, milestoneEvery: 100);
    case 1000:
      return (beads: 100, perBead: 10, milestoneEvery: 100);
    default: // 33 and free
      return (beads: 33, perBead: 1, milestoneEvery: 0);
  }
}

/// Immutable tasbih state, persisted on-device only. Delete-my-data
/// clears SharedPreferences wholesale, so this goes with it.
class TasbihState {
  const TasbihState({
    this.dhikrId = 'subhan_allah',
    this.customText = '',
    this.target = 33,
    this.count = 0,
    this.roundsToday = 0,
    this.totalToday = 0,
    this.dateKey = '',
    this.autoNext = false,
  });

  final String dhikrId;

  /// Used only when [dhikrId] is 'custom'.
  final String customText;

  /// 0 = free.
  final int target;
  final int count;
  final int roundsToday;
  final int totalToday;

  /// yyyy-mm-dd the daily stats belong to.
  final String dateKey;
  final bool autoNext;

  bool get isCustom => dhikrId == 'custom';
  bool get isFree => target == 0;
  bool get isComplete => !isFree && count >= target;
  double get progress =>
      isFree ? 0 : (count / target).clamp(0.0, 1.0).toDouble();

  TasbihState copyWith({
    String? dhikrId,
    String? customText,
    int? target,
    int? count,
    int? roundsToday,
    int? totalToday,
    String? dateKey,
    bool? autoNext,
  }) => TasbihState(
    dhikrId: dhikrId ?? this.dhikrId,
    customText: customText ?? this.customText,
    target: target ?? this.target,
    count: count ?? this.count,
    roundsToday: roundsToday ?? this.roundsToday,
    totalToday: totalToday ?? this.totalToday,
    dateKey: dateKey ?? this.dateKey,
    autoNext: autoNext ?? this.autoNext,
  );

  Map<String, Object?> toJson() => {
    'dhikrId': dhikrId,
    'customText': customText,
    'target': target,
    'count': count,
    'roundsToday': roundsToday,
    'totalToday': totalToday,
    'dateKey': dateKey,
    'autoNext': autoNext,
  };

  static TasbihState fromJson(Map<String, dynamic> json) {
    int asInt(Object? v, int fallback) =>
        v is num && v.isFinite && v >= 0 ? v.toInt() : fallback;
    final target = asInt(json['target'], 33);
    return TasbihState(
      dhikrId: json['dhikrId'] is String
          ? json['dhikrId'] as String
          : 'subhan_allah',
      customText: json['customText'] is String
          ? json['customText'] as String
          : '',
      target: kTasbihTargets.contains(target) ? target : 33,
      count: asInt(json['count'], 0),
      roundsToday: asInt(json['roundsToday'], 0),
      totalToday: asInt(json['totalToday'], 0),
      dateKey: json['dateKey'] is String ? json['dateKey'] as String : '',
      autoNext: json['autoNext'] == true,
    );
  }
}

String tasbihDateKey(DateTime now) =>
    '${now.year.toString().padLeft(4, '0')}-'
    '${now.month.toString().padLeft(2, '0')}-'
    '${now.day.toString().padLeft(2, '0')}';

/// Daily stats roll over at local midnight; the in-progress round,
/// dhikr and target survive so the user resumes where they left off.
TasbihState rollOverDay(TasbihState state, DateTime now) {
  final today = tasbihDateKey(now);
  if (state.dateKey == today) return state;
  return state.copyWith(dateKey: today, roundsToday: 0, totalToday: 0);
}

/// One tap. Returns the new state and whether this tap completed the
/// target (so the UI can fire the stronger haptic / completion view).
({TasbihState state, bool completedNow}) tasbihIncrement(
  TasbihState state,
  DateTime now,
) {
  var s = rollOverDay(state, now);
  if (s.isComplete) return (state: s, completedNow: false);
  s = s.copyWith(count: s.count + 1, totalToday: s.totalToday + 1);
  final completed = s.isComplete;
  if (completed) {
    s = s.copyWith(roundsToday: s.roundsToday + 1);
    if (s.autoNext) s = tasbihNextDhikr(s);
  }
  return (state: s, completedNow: completed);
}

/// Next preset in the sequence (wraps; custom goes to the first).
TasbihState tasbihNextDhikr(TasbihState state) {
  final index = kTasbihPresets.indexWhere((d) => d.id == state.dhikrId);
  final next = kTasbihPresets[(index + 1) % kTasbihPresets.length];
  return state.copyWith(
    dhikrId: next.id,
    target: next.suggestedTarget,
    count: 0,
  );
}

TasbihState tasbihSelectDhikr(TasbihState state, TasbihDhikr dhikr) =>
    state.copyWith(dhikrId: dhikr.id, target: dhikr.suggestedTarget, count: 0);

TasbihState tasbihSelectCustom(TasbihState state, String text) =>
    state.copyWith(dhikrId: 'custom', customText: text.trim(), count: 0);

/// Changing the target keeps the current count; if it already meets
/// the new target the round shows as complete rather than silently
/// discarding counted dhikr.
TasbihState tasbihSelectTarget(TasbihState state, int target) =>
    state.copyWith(target: target);

/// End the current round early (or finish a free round): counts as a
/// round today when something was counted, then resets the counter.
TasbihState tasbihFinishRound(TasbihState state) => state.copyWith(
  count: 0,
  roundsToday: state.count > 0 && !state.isComplete
      ? state.roundsToday + 1
      : state.roundsToday,
);

class TasbihStore {
  static const String kKey = 'tasbih_state_v1';

  static Future<TasbihState> load({DateTime? now}) async {
    final prefs = await SharedPreferences.getInstance();
    TasbihState state;
    try {
      final raw = prefs.getString(kKey);
      state = raw == null
          ? const TasbihState()
          : TasbihState.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      state = const TasbihState();
    }
    return rollOverDay(state, now ?? DateTime.now());
  }

  static Future<void> save(TasbihState state) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(kKey, jsonEncode(state.toJson()));
  }
}
