import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mosques_app/features/mushaf/mushaf_repository.dart';
import 'package:mosques_app/features/mushaf/views/mushaf_reader_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'screenshot_mosque_harness.dart';
void main(){
 TestWidgetsFlutterBinding.ensureInitialized();
 late List<MushafVerse> verses;
 setUpAll(() async { await setUpScreenshotHarness(); verses=await MushafRepository().loadSurah(19); });
 testWidgets('verse by verse',(t) async {
  SharedPreferences.setMockInitialValues({'mushaf_page_mode':false});
  t.view.physicalSize=const Size(780,1688); t.view.devicePixelRatio=2; addTearDown(t.view.reset);
  await t.pumpWidget(wrapScreenshot(MushafReaderScreen(surah:19,verses:verses,initialBookmarks:const [])));
  await t.runAsync(()=>Future<void>.delayed(const Duration(milliseconds:1200)));
  await t.pump(); await t.pump(const Duration(milliseconds:300));
  expect(t.takeException(),isNull);
  await expectLater(find.byType(MaterialApp),matchesGoldenFile('../../your_files/masjedy-mushaf-verses-2027-01-02/maryam-verses-390.png'));
 });
}
