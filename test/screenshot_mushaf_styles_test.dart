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
 Future<void> shot(WidgetTester t,String style,String name) async {
  SharedPreferences.setMockInitialValues({'mushaf_page_style':style,'mushaf_page_mode':true});
  t.view.physicalSize=const Size(780,1688); t.view.devicePixelRatio=2; addTearDown(t.view.reset);
  await t.pumpWidget(wrapScreenshot(MushafReaderScreen(surah:19,verses:verses,initialBookmarks:const [])));
  await t.runAsync(()=>Future<void>.delayed(const Duration(milliseconds:1200)));
  await t.pump(); await t.pump(const Duration(milliseconds:300));
  expect(t.takeException(),isNull);
  await expectLater(find.byType(MaterialApp),matchesGoldenFile('../../your_files/masjedy-mushaf-styles-2027-01-01/$name.png'));
 }
 testWidgets('app theme',(t)=>shot(t,'appTheme','maryam-app-theme-390'));
 testWidgets('black gold',(t)=>shot(t,'blackGold','maryam-black-gold-390'));
 testWidgets('cream',(t)=>shot(t,'cream','maryam-cream-390'));
 test('style persists',() async {
  SharedPreferences.setMockInitialValues({});
  expect(await MushafStore.loadPageStyle(),MushafPageStyle.blackGold);
  await MushafStore.savePageStyle(MushafPageStyle.appTheme);
  expect(await MushafStore.loadPageStyle(),MushafPageStyle.appTheme);
  await MushafStore.savePageStyle(MushafPageStyle.cream);
  expect(await MushafStore.loadPageStyle(),MushafPageStyle.cream);
 });
}
