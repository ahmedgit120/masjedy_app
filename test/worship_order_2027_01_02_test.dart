import 'package:flutter_test/flutter_test.dart';
import 'package:mosques_app/features/worship/worship_store.dart';

void main() {
  test('tracking order: 5 prayers, adhkar, Quran; prayers counted', () {
    expect(worshipTasks, [
      'fajr', 'dhuhr', 'asr', 'maghrib', 'isha',
      'morning_adhkar', 'evening_adhkar', 'quran',
    ]);
    final today = {'fajr', 'dhuhr', 'quran'};
    expect(today.where(worshipPrayerTasks.contains).length, 2);
    expect(today.length, 3); // prayers inside day total
  });
}
