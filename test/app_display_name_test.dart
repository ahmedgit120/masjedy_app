import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
void main(){test('localized app display name',(){
 expect(File('android/app/src/main/AndroidManifest.xml').readAsStringSync(),contains('android:label="@string/app_name"'));
 expect(File('android/app/src/main/res/values/strings.xml').readAsStringSync(),contains('<string name="app_name">مسجدي - Masjedy</string>'));
 expect(File('android/app/src/main/res/values-ar/strings.xml').readAsStringSync(),contains('<string name="app_name">مسجدي - Masjedy</string>'));
 expect(File('ios/Runner/en.lproj/InfoPlist.strings').readAsStringSync(),contains('CFBundleDisplayName = "مسجدي - Masjedy"'));
 expect(File('ios/Runner/ar.lproj/InfoPlist.strings').readAsStringSync(),contains('CFBundleDisplayName = "مسجدي - Masjedy"'));
 expect(File('ios/Runner.xcodeproj/project.pbxproj').readAsStringSync(),contains('InfoPlist.strings in Resources'));
});}
