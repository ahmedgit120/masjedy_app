import 'package:flutter_test/flutter_test.dart';
import 'package:mosques_app/features/worship/worship_store.dart';

void main() {
  test('encode decode prune streak completion', () {
    final today = DateTime(2026, 12, 23);
    final data = {
      worshipDayKey(today): {'fajr', 'quran'},
      worshipDayKey(today.subtract(const Duration(days: 1))): {'fajr'},
      '2020-01-01': {'fajr'},
    };
    expect(
      WorshipStore.decode(WorshipStore.encode(data))[worshipDayKey(today)],
      {'fajr', 'quran'},
    );
    expect(WorshipStore.prune(data, today).containsKey('2020-01-01'), isFalse);
    expect(WorshipStore.streak(data, today), 2);
    expect(
      WorshipStore.completion(data, today, 365),
      closeTo(3 / (365 * 8), 1e-9),
    );
  });
  test('corrupt data safe', () {
    expect(WorshipStore.decode('nope'), isEmpty);
  });
}
