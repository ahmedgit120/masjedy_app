import 'package:flutter_test/flutter_test.dart';
import 'package:mosques_app/features/tasbih/tasbih_state.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  final now = DateTime(2026, 12, 25, 22);

  test('targets include 1000 and free', () {
    expect(kTasbihTargets, [33, 100, 500, 1000, 0]);
    final state = tasbihSelectTarget(const TasbihState(), 1000);
    expect(state.target, 1000);
    expect(state.isFree, isFalse);
    expect(tasbihSelectTarget(state, 0).isFree, isTrue);
  });

  test('bead ring layout adapts to 33/100/500/1000/free', () {
    expect(tasbihBeadLayout(33), (beads: 33, perBead: 1, milestoneEvery: 0));
    expect(
      tasbihBeadLayout(100),
      (beads: 100, perBead: 1, milestoneEvery: 33),
    );
    expect(
      tasbihBeadLayout(500),
      (beads: 100, perBead: 5, milestoneEvery: 100),
    );
    expect(
      tasbihBeadLayout(1000),
      (beads: 100, perBead: 10, milestoneEvery: 100),
    );
    expect(tasbihBeadLayout(0).beads, 33);
    // Every grouped layout exactly covers its target.
    for (final target in [100, 500, 1000]) {
      final layout = tasbihBeadLayout(target);
      expect(layout.beads * layout.perBead, target);
    }
  });

  test('increment counts, totals, and completes exactly at target', () {
    var state = TasbihState(
      target: 33,
      count: 32,
      totalToday: 45,
      roundsToday: 1,
      dateKey: tasbihDateKey(now),
    );
    final result = tasbihIncrement(state, now);
    state = result.state;
    expect(result.completedNow, isTrue);
    expect(state.count, 33);
    expect(state.totalToday, 46);
    expect(state.roundsToday, 2);
    expect(state.isComplete, isTrue);
    // Further taps do not over-count a completed round.
    final again = tasbihIncrement(state, now);
    expect(again.completedNow, isFalse);
    expect(again.state.count, 33);
    expect(again.state.totalToday, 46);
  });

  test('free counting never completes', () {
    final state = TasbihState(
      target: 0,
      count: 9999,
      dateKey: tasbihDateKey(now),
    );
    final result = tasbihIncrement(state, now);
    expect(result.completedNow, isFalse);
    expect(result.state.count, 10000);
  });

  test('auto-next moves to next dhikr with its suggested target', () {
    final state = TasbihState(
      target: 33,
      count: 32,
      autoNext: true,
      dateKey: tasbihDateKey(now),
    );
    final result = tasbihIncrement(state, now);
    expect(result.completedNow, isTrue);
    expect(result.state.dhikrId, 'alhamdulillah');
    expect(result.state.target, 33);
    expect(result.state.count, 0);
    expect(result.state.roundsToday, 1);
  });

  test('next dhikr wraps and custom goes to first preset', () {
    expect(
      tasbihNextDhikr(const TasbihState(dhikrId: 'salawat')).dhikrId,
      'subhan_allah',
    );
    expect(
      tasbihNextDhikr(
        const TasbihState(dhikrId: 'custom', customText: 'يا حي يا قيوم'),
      ).dhikrId,
      'subhan_allah',
    );
  });

  test('selecting dhikr/custom resets count and applies suggestion', () {
    final state = tasbihSelectDhikr(
      const TasbihState(count: 20),
      kTasbihPresets[3],
    );
    expect(state.dhikrId, 'la_ilaha_illa_allah');
    expect(state.target, 100);
    expect(state.count, 0);
    final custom = tasbihSelectCustom(state, '  يا حي يا قيوم  ');
    expect(custom.isCustom, isTrue);
    expect(custom.customText, 'يا حي يا قيوم');
    expect(custom.count, 0);
  });

  test('finish round counts a round only when counted and incomplete', () {
    expect(tasbihFinishRound(const TasbihState()).roundsToday, 0);
    final finished = tasbihFinishRound(
      const TasbihState(count: 13, roundsToday: 1),
    );
    expect(finished.count, 0);
    expect(finished.roundsToday, 2);
    final complete = tasbihFinishRound(
      const TasbihState(count: 33, target: 33, roundsToday: 2),
    );
    expect(complete.roundsToday, 2);
  });

  test('daily stats roll over, round survives', () {
    final state = TasbihState(
      count: 13,
      roundsToday: 2,
      totalToday: 79,
      dateKey: '2026-12-24',
    );
    final rolled = rollOverDay(state, now);
    expect(rolled.dateKey, '2026-12-25');
    expect(rolled.roundsToday, 0);
    expect(rolled.totalToday, 0);
    expect(rolled.count, 13);
  });

  test('state survives save/load round-trip incl 1000 target', () async {
    SharedPreferences.setMockInitialValues({});
    final state = TasbihState(
      dhikrId: 'custom',
      customText: 'يا حي يا قيوم',
      target: 1000,
      count: 512,
      roundsToday: 3,
      totalToday: 1500,
      dateKey: tasbihDateKey(now),
      autoNext: true,
    );
    await TasbihStore.save(state);
    final loaded = await TasbihStore.load(now: now);
    expect(loaded.dhikrId, 'custom');
    expect(loaded.customText, 'يا حي يا قيوم');
    expect(loaded.target, 1000);
    expect(loaded.count, 512);
    expect(loaded.roundsToday, 3);
    expect(loaded.totalToday, 1500);
    expect(loaded.autoNext, isTrue);
  });

  test('corrupt stored state falls back to defaults', () async {
    SharedPreferences.setMockInitialValues({TasbihStore.kKey: 'not json'});
    final loaded = await TasbihStore.load(now: now);
    expect(loaded.dhikrId, 'subhan_allah');
    expect(loaded.target, 33);
    expect(loaded.count, 0);
  });
}
