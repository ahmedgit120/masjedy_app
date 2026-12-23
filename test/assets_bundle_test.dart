import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

// Regression: the three brand images were missing from local copies
// (only .gitkeep under assets/images/) and, worse,
// assets/notification-logo.png existed in the repo but was not
// declared in pubspec.yaml, so rootBundle.load in
// notification_service.dart always threw and iOS notifications
// silently shipped without the attachment image. These loads fail
// if a file disappears OR its pubspec entry is removed.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const expected = <String, int>{
    // Onboarding logo + launcher-icon source.
    'assets/images/slogo.png': 178504,
    // Native splash source (flutter_native_splash).
    'assets/images/logo2.png': 804573,
    // iOS notification attachment.
    'assets/notification-logo.png': 64364,
  };

  for (final entry in expected.entries) {
    test('${entry.key} is bundled with expected size', () async {
      final data = await rootBundle.load(entry.key);
      expect(data.lengthInBytes, entry.value);
      // PNG signature.
      expect(data.getUint8(0), 0x89);
      expect(data.getUint8(1), 0x50); // P
      expect(data.getUint8(2), 0x4E); // N
      expect(data.getUint8(3), 0x47); // G
    });
  }
}
