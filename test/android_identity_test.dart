import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Guards the final Android identity approved 2026-12-31:
/// applicationId/namespace/Kotlin package/channels are
/// com.masjedy.app, and the template com.example ID is gone
/// from shipped code.
void main() {
  test('android identity is com.masjedy.app everywhere', () {
    final gradle = File('android/app/build.gradle.kts').readAsStringSync();
    expect(gradle, contains('namespace = "com.masjedy.app"'));
    expect(gradle, contains('applicationId = "com.masjedy.app"'));

    final mainActivity = File(
      'android/app/src/main/kotlin/com/masjedy/app/MainActivity.kt',
    );
    expect(mainActivity.existsSync(), isTrue);
    expect(
      mainActivity.readAsStringSync(),
      contains('package com.masjedy.app'),
    );

    for (final dir in ['android/app/src', 'lib', 'ios/Runner']) {
      for (final entity in Directory(dir).listSync(recursive: true)) {
        if (entity is File &&
            (entity.path.endsWith('.kt') ||
                entity.path.endsWith('.xml') ||
                entity.path.endsWith('.dart') ||
                entity.path.endsWith('.swift'))) {
          expect(
            entity.readAsStringSync(),
            isNot(contains('com.example.mosques_app')),
            reason: 'template ID left in ${entity.path}',
          );
        }
      }
    }
  });

  test('release signing reads git-ignored key.properties only', () {
    final gradle = File('android/app/build.gradle.kts').readAsStringSync();
    expect(gradle, contains('key.properties'));
    expect(File('android/key.properties.example').existsSync(), isTrue);
    final androidGitignore = File('android/.gitignore').readAsStringSync();
    expect(androidGitignore, contains('key.properties'));
    expect(androidGitignore, contains('*.jks'));
  });

  test('app name is Masjedy everywhere, never Masjidy', () {
    final manifest =
        File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
    expect(manifest, contains('android:label="@string/app_name"'));
    final plist = File('ios/Runner/Info.plist').readAsStringSync();
    expect(plist, contains('<string>Masjedy</string>'));
    for (final dir in ['android/app/src', 'lib', 'assets', 'ios']) {
      for (final entity in Directory(dir).listSync(recursive: true)) {
        if (entity is File &&
            (entity.path.endsWith('.kt') ||
                entity.path.endsWith('.java') ||
                entity.path.endsWith('.xml') ||
                entity.path.endsWith('.dart') ||
                entity.path.endsWith('.swift') ||
                entity.path.endsWith('.json') ||
                entity.path.endsWith('.plist'))) {
          expect(
            entity.readAsStringSync(),
            isNot(contains('Masjidy')),
            reason: 'old spelling left in ${entity.path}',
          );
          expect(
            entity.readAsStringSync(),
            isNot(contains('masjidy')),
            reason: 'old spelling left in ${entity.path}',
          );
        }
      }
    }
  });
}
