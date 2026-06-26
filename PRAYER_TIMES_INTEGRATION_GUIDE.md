# Integration Guide - Offline-First Prayer Times System

This guide shows how to integrate the new prayer times system with your existing app.

## Step 1: Update pubspec.yaml

Add JSON serialization support (if not already present):

```yaml
dev_dependencies:
  build_runner: ^2.4.0
  json_serializable: ^6.7.0
```

Then run:
```bash
flutter pub get
flutter pub run build_runner build
```

This generates the `.g.dart` files for the DTOs.

---

## Step 2: Register Hive Adapters

In `main.dart`, after `Hive.initFlutter()`:

```dart
import 'package:mosques_app/features/prayer_times/data/models/prayer_times_cache_model.dart';
import 'package:mosques_app/core/models/prayer_notification_config.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  
  // ... existing init code ...
  
  // Register Hive adapters
  Hive.registerAdapter(PrayerTimesCacheModelAdapter());
  Hive.registerAdapter(HivePrayerNotificationConfigAdapter());
  
  // Then continue with existing code
}
```

---

## Step 3: Initialize Prayer Times System

In `main.dart`, after all other initialization and BEFORE `runApp()`:

```dart
import 'package:mosques_app/core/services/prayer_times_service_locator.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // ... existing initialization code ...
  
  // Initialize prayer times system
  await PrayerTimesServiceLocator.setup();
  
  // Optionally trigger initial sync
  final syncService = PrayerTimesServiceLocator.get<PrayerSyncService>();
  
  // Get user location (from shared preferences or elsewhere)
  final userLocation = await _getUserLocation(); // Implement this
  
  await syncService.syncAndScheduleNotifications(
    country: userLocation.country,
    city: userLocation.city,
    latitude: userLocation.latitude,
    longitude: userLocation.longitude,
    timezone: userLocation.timezone,
    notificationConfig: PrayerNotificationConfig(
      notifyFajr: true,
      notifyDhuhr: true,
      notifyAsr: true,
      notifyMaghrib: true,
      notifyIsha: true,
      leadTimeMinutes: 0,
      useAzanAudio: true,
    ),
  );
  
  runApp(const MyApp());
}
```

---

## Step 4: Update Existing Prayer Times Feature

Replace the empty files with integration code:

### `lib/features/prayer_times/models/prayer_time_model.dart`

This can now be a simple mapper for converting between UI and domain entities:

```dart
import '../../prayer_times/domain/entities/prayer_times_entity.dart';
import '../../prayer_times/domain/entities/prayer_times_source.dart';

/// UI model wrapper around domain entity
/// Use for UI-specific transformations
class PrayerTimeUIModel {
  final PrayerTimesEntity entity;

  PrayerTimeUIModel(this.entity);

  // Computed properties for UI
  String get sourceIcon {
    return switch (entity.source) {
      PrayerTimesSource.api => '🌐',
      PrayerTimesSource.cache => '💾',
      PrayerTimesSource.adhan => '📱',
    };
  }

  String get sourceLabel => entity.source.displayName;

  bool get isReliable => entity.isFromReliableSource;
}
```

### `lib/features/prayer_times/repo/prayer_times_repo.dart`

This can now provide convenience methods for your UI:

```dart
import '../../../core/services/prayer_times_service_locator.dart';
import '../domain/repositories/prayer_times_repository.dart';
import '../domain/usecases/get_prayer_times_usecase.dart';
import '../domain/entities/prayer_times_entity.dart';

/// Convenience wrapper for prayer times operations
class PrayerTimesRepo {
  static final repository = PrayerTimesServiceLocator.get<PrayerTimesRepository>();
  static final getUseCase = PrayerTimesServiceLocator.get<GetPrayerTimesUseCase>();

  /// Get prayer times for today (convenience method)
  static Future<PrayerTimesEntity?> getTodayPrayerTimes({
    required String country,
    required String? city,
    required double? latitude,
    required double? longitude,
    required String timezone,
  }) async {
    final result = await getUseCase(
      date: DateTime.now(),
      country: country,
      city: city,
      latitude: latitude,
      longitude: longitude,
      timezone: timezone,
    );

    return result.fold(
      (_) => null,
      (entity) => entity,
    );
  }
}
```

---

## Step 5: Listen to Internet Changes (Optional but Recommended)

Add to your main app widget:

```dart
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:mosques_app/core/services/prayer_sync_service.dart';
import 'package:mosques_app/core/services/prayer_times_service_locator.dart';

class MyApp extends StatefulWidget {
  const MyApp({Key? key}) : super(key: key);

  @override
  State<MyApp> createState() => _MyAppState();
}

class _MyAppState extends State<MyApp> {
  late StreamSubscription<ConnectivityResult> _connectivitySubscription;

  @override
  void initState() {
    super.initState();
    _setupConnectivityListener();
  }

  void _setupConnectivityListener() {
    _connectivitySubscription =
        Connectivity().onConnectivityChanged.listen((result) async {
      if (result == ConnectivityResult.wifi ||
          result == ConnectivityResult.mobile) {
        // Internet is back, trigger prayer times sync
        final syncService =
            PrayerTimesServiceLocator.get<PrayerSyncService>();

        // Get current user location
        final location = await _getCurrentUserLocation();

        await syncService.onInternetConnected(
          country: location.country,
          city: location.city,
          latitude: location.latitude,
          longitude: location.longitude,
          timezone: location.timezone,
          notificationConfig: _getUserNotificationConfig(),
        );
      }
    });
  }

  @override
  void dispose() {
    _connectivitySubscription.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // ... your app widget ...
  }
}
```

---

## Step 6: Setup Background Sync (Optional)

If you want the app to sync prayer times even when not in foreground:

```dart
import 'package:workmanager/workmanager.dart';

// In main.dart, add workmanager setup
void main() async {
  // ... existing code ...

  // Initialize workmanager
  await Workmanager().initialize(callbackDispatcher);
  
  // Schedule periodic prayer times sync
  await Workmanager().registerPeriodicTask(
    'prayerTimesSync',
    'prayer_times_sync_task',
    frequency: const Duration(hours: 6),
    constraints: Constraints(
      networkType: NetworkType.any,
      requiresBatteryNotLow: false,
      requiresCharging: false,
      requiresDeviceIdle: false,
      requiresStorageNotLow: false,
    ),
  );

  runApp(const MyApp());
}

@pragma('vm:entry-point')
void callbackDispatcher() {
  Workmanager().executeTask((task, inputData) async {
    try {
      final syncService =
          PrayerTimesServiceLocator.get<PrayerSyncService>();

      // Get stored user location
      final prefs = await SharedPreferences.getInstance();
      final country = prefs.getString('prayer_country') ?? 'SA';
      final city = prefs.getString('prayer_city') ?? 'Riyadh';
      final latitude = prefs.getDouble('prayer_latitude') ?? 24.7136;
      final longitude = prefs.getDouble('prayer_longitude') ?? 46.6753;
      final timezone = prefs.getString('prayer_timezone') ?? 'Asia/Riyadh';

      await syncService.syncAndScheduleNotifications(
        country: country,
        city: city,
        latitude: latitude,
        longitude: longitude,
        timezone: timezone,
        notificationConfig: _getStoredNotificationConfig(prefs),
      );

      return true;
    } catch (e) {
      return false;
    }
  });
}
```

---

## Step 7: Update Location-Based Features

When user changes location, trigger a re-sync:

```dart
// In your location/mosque details page
Future<void> onLocationSelected(MosqueLocation location) async {
  final syncService = PrayerTimesServiceLocator.get<PrayerSyncService>();
  final notificationScheduler =
      PrayerTimesServiceLocator.get<PrayerNotificationScheduler>();

  // Cancel old location's notifications
  await notificationScheduler.cancelForLocation('${oldLocation.country}:${oldLocation.city}');

  // Save new location
  await _saveUserLocation(location);

  // Sync for new location
  await syncService.syncAndScheduleNotifications(
    country: location.country,
    city: location.city,
    latitude: location.latitude,
    longitude: location.longitude,
    timezone: location.timezone,
    notificationConfig: _getUserNotificationConfig(),
    forceSync: true,
  );

  // Show feedback
  ScaffoldMessenger.of(context).showSnackBar(
    const SnackBar(content: Text('Prayer times updated for new location')),
  );
}
```

---

## Step 8: Create UI Widgets

Example widget showing prayer times with source indicator:

```dart
class PrayerTimesCard extends StatelessWidget {
  final PrayerTimesEntity prayerTimes;

  const PrayerTimesCard({
    Key? key,
    required this.prayerTimes,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final sourceIcon = switch (prayerTimes.source) {
      PrayerTimesSource.api => '🌐',
      PrayerTimesSource.cache => '💾',
      PrayerTimesSource.adhan => '📱',
    };

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text('Prayer Times - ${prayerTimes.date.toString().split(' ')[0]}'),
                const Spacer(),
                Tooltip(
                  message: prayerTimes.source.displayName,
                  child: Text(sourceIcon),
                ),
              ],
            ),
            const SizedBox(height: 16),
            _prayerTile('Fajr', prayerTimes.fajr),
            _prayerTile('Dhuhr', prayerTimes.dhuhr),
            _prayerTile('Asr', prayerTimes.asr),
            _prayerTile('Maghrib', prayerTimes.maghrib),
            _prayerTile('Isha', prayerTimes.isha),
          ],
        ),
      ),
    );
  }

  Widget _prayerTile(String name, DateTime time) {
    final timeStr = '${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}';
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8.0),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(name),
          Text(timeStr),
        ],
      ),
    );
  }
}
```

---

## Step 9: Testing

Create tests to verify the system works:

```dart
void main() {
  group('Prayer Times System Integration', () {
    test('System initializes without errors', () async {
      await PrayerTimesServiceLocator.setup();
      
      final cubit = PrayerTimesServiceLocator.get<PrayerTimesCubit>();
      expect(cubit, isNotNull);
    });

    test('Fetch prayer times for today', () async {
      final cubit = PrayerTimesServiceLocator.get<PrayerTimesCubit>();
      
      cubit.fetchTodaysPrayerTimes(
        date: DateTime.now(),
        country: 'SA',
        city: 'Riyadh',
        latitude: 24.7136,
        longitude: 46.6753,
        timezone: 'Asia/Riyadh',
      );

      await Future.delayed(const Duration(seconds: 2));

      final state = cubit.state;
      expect(state, isA<PrayerTimesSuccess>());
    });
  });
}
```

---

## Troubleshooting

### Issue: Hive adapters not generated

**Solution:**
```bash
flutter clean
flutter pub get
flutter pub run build_runner build --delete-conflicting-outputs
```

### Issue: Notifications not scheduling

**Solution:**
1. Verify `NotificationService.init()` was called in main.dart
2. Check notification permissions on device
3. Verify timezone is initialized

### Issue: Cache not working offline

**Solution:**
1. Verify Hive was properly initialized
2. Check cache age hasn't exceeded 30 days
3. Verify location/method/madhab haven't changed
4. Check Hive box name matches: `'prayer_times_cache'`

### Issue: API calls failing

**Solution:**
1. Verify Dio is properly initialized
2. Check API key/authentication if needed
3. Verify coordinates are valid
4. Check internet connectivity

---

## File Checklist

After implementation, verify these files exist:

- ✅ `lib/core/models/prayer_notification_config.dart`
- ✅ `lib/core/services/prayer_notification_scheduler.dart`
- ✅ `lib/core/services/prayer_sync_service.dart`
- ✅ `lib/core/services/prayer_times_service_locator.dart`
- ✅ `lib/features/prayer_times/domain/entities/prayer_times_source.dart`
- ✅ `lib/features/prayer_times/domain/entities/prayer_times_entity.dart`
- ✅ `lib/features/prayer_times/domain/repositories/prayer_times_repository.dart`
- ✅ `lib/features/prayer_times/domain/usecases/get_prayer_times_usecase.dart`
- ✅ `lib/features/prayer_times/domain/usecases/prefetch_upcoming_prayer_times_usecase.dart`
- ✅ `lib/features/prayer_times/domain/usecases/sync_prayer_times_usecase.dart`
- ✅ `lib/features/prayer_times/data/datasources/prayer_remote_datasource.dart`
- ✅ `lib/features/prayer_times/data/datasources/prayer_local_datasource.dart`
- ✅ `lib/features/prayer_times/data/datasources/prayer_calculation_datasource.dart`
- ✅ `lib/features/prayer_times/data/models/prayer_times_dto.dart`
- ✅ `lib/features/prayer_times/data/models/prayer_times_cache_model.dart`
- ✅ `lib/features/prayer_times/data/models/prayer_calculation_params.dart`
- ✅ `lib/features/prayer_times/data/models/prayer_cache_validation.dart`
- ✅ `lib/features/prayer_times/data/repositories/prayer_times_repository_impl.dart`
- ✅ `lib/features/prayer_times/presentation/cubits/prayer_times_cubit.dart`
- ✅ `lib/features/prayer_times/presentation/cubits/prayer_times_state.dart`
