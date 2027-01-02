import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:mosques_app/core/services/adhan_sound_settings.dart';

void main() {
  test('eleven named voices, freely licensed, attributed, bundled', () {
    expect(kAdhanVoices.map((v) => v.id), [
      'adhan_makkah',
      'adhan_makkah_maghrib',
      'adhan_madinah',
      'adhan_beautiful',
      'adhan_azeez',
      'adhan_malmo',
      'adhan_azan',
      'adhan_hassan',
      'adhan_istanbul',
      'adhan_konya',
      'adhan_isfahan',
    ]);
    // Ahmed 2027-01-02: picker shows the adhan name only, simple.
    expect(kAdhanVoices.map((v) => v.nameAr), [
      'أذان مكة',
      'أذان مكة (المغرب)',
      'أذان المدينة',
      'أذان هادئ',
      'أذان عاقب عزيز',
      'أذان مالمو',
      'أذان كلاسيكي',
      'أذان الحسن الثاني',
      'أذان إسطنبول',
      'أذان قونية',
      'أذان أصفهان',
    ]);
    for (final v in kAdhanVoices) {
      expect(v.nameAr, isNotEmpty);
      expect(v.attribution, contains('Wikimedia Commons'));
      expect(
        v.attribution!.contains('CC0') ||
            v.attribution!.contains('CC BY 3.0') ||
            v.attribution!.contains('CC BY-SA 4.0'),
        isTrue,
        reason: v.id,
      );
      expect(
        File('android/app/src/main/res/raw/${v.id}.mp3').lengthSync(),
        greaterThan(100000),
      );
      expect(
        File('ios/Runner/${v.id}_ios.mp3').lengthSync(),
        greaterThan(100000),
      );
      expect(adhanSoundById(v.id), v);
    }
  });
}
