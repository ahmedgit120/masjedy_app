import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:mosques_app/features/mosque_search/viewmodels/mosque_search_cubit.dart';
import 'package:mosques_app/features/mosque_search/views/mosque_search_screen.dart';

import 'screenshot_mosque_harness.dart';

// Local screenshot capture only (golden rendering, not a real device).
// Run with:
//   flutter test --update-goldens test/screenshot_mosque_permission_test.dart
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(setUpScreenshotHarness);

  testWidgets('mosque permission denied screenshot', (tester) async {
    final cubit = MosqueSearchCubit(
      permissionChecker: () async => LocationPermission.denied,
    );
    await cubit.loadMosques();
    await captureScreenshot(
      tester,
      BlocProvider.value(value: cubit, child: const MosqueSearchScreen()),
      'goldens/masjedy-mosque-permission.png',
    );
    await cubit.close();
  });
}
