# Offline-First Prayer Times & Notification System

## Architecture Overview

This system implements a **production-ready offline-first prayer times engine** with multi-day notification scheduling. It's designed to work seamlessly whether the user has internet or not, and doesn't require the app to be opened every day.

### Core Principles

1. **Offline-First**: Always has a fallback strategy
2. **Source-Aware**: Tracks where data came from (API, cache, calculation)
3. **Multi-Day Strategy**: Schedules notifications for 30+ days ahead
4. **Resilient**: Recovers gracefully from network failures
5. **Efficient**: Minimizes API calls through caching and intelligent refresh

---

## Data Flow

### Case A: Device is Online

```
App Start / Refresh Request
    ↓
Check Internet → Connected
    ↓
Fetch from Aladhan API (30 days)
    ↓
Save to Hive Cache
    ↓
Schedule Notifications (30 days)
    ↓
Return Prayer Times (source: API)
```

### Case B: Device is Offline

```
App Start / Refresh Request
    ↓
Check Internet → Disconnected
    ↓
Attempt Local Cache Retrieval
    ↓
Is Cache Valid?
    ├─ YES → Use Cache
    │        ↓
    │    Schedule Notifications from Cache
    │        ↓
    │    Return Prayer Times (source: Cache)
    │
    └─ NO (invalid/expired/location-changed)
             ↓
         Calculate Locally (adhan_dart)
             ↓
         Save to Cache (for future use)
             ↓
         Schedule Notifications
             ↓
         Return Prayer Times (source: Adhan)
```

---

## Folder Structure

```
lib/
├── core/
│   ├── models/
│   │   └── prayer_notification_config.dart    # Config + metadata models
│   └── services/
│       ├── prayer_notification_scheduler.dart # Schedules 30+ days ahead
│       ├── prayer_sync_service.dart           # Orchestrates sync/prefetch
│       └── prayer_times_service_locator.dart  # Dependency injection setup
│
└── features/
    └── prayer_times/
        ├── data/
        │   ├── datasources/
        │   │   ├── prayer_remote_datasource.dart      # Aladhan API
        │   │   ├── prayer_local_datasource.dart       # Hive cache
        │   │   └── prayer_calculation_datasource.dart # adhan_dart
        │   ├── models/
        │   │   ├── prayer_times_dto.dart              # API response DTOs
        │   │   ├── prayer_times_cache_model.dart      # Hive models
        │   │   ├── prayer_calculation_params.dart     # Calc params
        │   │   └── prayer_cache_validation.dart       # Validation logic
        │   └── repositories/
        │       └── prayer_times_repository_impl.dart  # Offline-first logic
        ├── domain/
        │   ├── entities/
        │   │   ├── prayer_times_entity.dart           # Core domain model
        │   │   ├── prayer_times_source.dart           # Source enum
        │   ├── repositories/
        │   │   └── prayer_times_repository.dart       # Repository contract
        │   └── usecases/
        │       ├── get_prayer_times_usecase.dart
        │       ├── prefetch_upcoming_prayer_times_usecase.dart
        │       ├── sync_prayer_times_usecase.dart
        │       ├── schedule_prayer_notifications_usecase.dart
        │       └── refresh_prayer_notifications_usecase.dart
        └── presentation/
            ├── cubits/
            │   ├── prayer_times_cubit.dart
            │   └── prayer_times_state.dart
            └── pages/
                └── [Your UI pages]
```

---

## Key Components

### 1. **Domain Layer**

#### `PrayerTimesEntity`
Central domain model with source tracking:
```dart
class PrayerTimesEntity {
  final DateTime date;
  final String country;
  final String? city;
  final double? latitude;
  final double? longitude;
  final String timezone;
  final DateTime fajr, dhuhr, asr, maghrib, isha;
  final PrayerTimesSource source;  // ← API, Cache, or Adhan
  final String calculationMethod;
  final String madhab;
  final DateTime cachedAt;
  // ... more fields
}
```

#### `PrayerTimesSource`
Enum tracking data source:
```dart
enum PrayerTimesSource {
  api,      // From Aladhan API (most reliable)
  cache,    // From local cache (fallback when offline)
  adhan,    // From adhan_dart calculation (last resort)
}
```

#### Repository Contract
```dart
abstract class PrayerTimesRepository {
  // Single day with offline-first flow
  Future<Either<Failure, PrayerTimesEntity>> getPrayerTimesForDate(...);
  
  // Multiple days (for prefetching strategy)
  Future<Either<Failure, List<PrayerTimesEntity>>> getPrayerTimesForDateRange(...);
  
  // Sync from API when online
  Future<Either<Failure, List<PrayerTimesEntity>>> syncPrayerTimesFromAPI(...);
  
  // Cache management
  Future<Either<Failure, void>> clearOldCache({required Duration olderThan});
  Future<Either<Failure, bool>> validateCacheFor({...});
}
```

### 2. **Data Layer**

#### `PrayerRemoteDataSource` - Aladhan API
- Fetches single day or month of prayer times
- Handles API errors gracefully
- Validates responses

#### `PrayerLocalDataSource` - Hive Cache
- Stores/retrieves prayer times from device storage
- Validates cache against location/method changes
- Manages cache lifecycle (cleanup old entries)

**Cache Validation Rules:**
- Age: Must be younger than 30 days
- Location: Coordinates within 5km (lat/lng tolerance)
- Method: Calculation method must match
- Madhab: School must match
- Timezone: Timezone must match
- Country/City: Must match

#### `PrayerCalculationDataSource` - adhan_dart
- Calculates prayer times locally
- Used when offline + cache invalid
- Supports multi-day calculation

#### `PrayerTimesRepositoryImpl` - Core Logic
Implements complete offline-first flow:
```dart
// Simplified pseudocode
getPrayerTimesForDate() {
  if (hasInternet) {
    return _fetchFromAPIAndCache(date, location);
  }
  
  final cached = _tryGetValidCache(date, location);
  if (cached != null) {
    return cached;  // Source: Cache
  }
  
  return _calculateLocally(date, location);  // Source: Adhan
}
```

### 3. **Notification System**

#### `PrayerNotificationScheduler`
Multi-day scheduling service:
- Schedules notifications for 30 days ahead
- Prevents duplicates (stable ID generation)
- Respects quiet hours
- Tracks scheduled notifications in Hive
- Handles timezone conversion correctly

**Key Features:**
```dart
// Schedule multiple days at once
await scheduler.scheduleMultipleDays(
  prayerTimesList: 30DaysOfPrayers,
  config: userConfig,
  locationKey: 'SA:Riyadh',
);

// Cancel all for location (when location changes)
await scheduler.cancelForLocation('SA:Riyadh');
```

#### `PrayerSyncService`
Orchestrates syncing and scheduling:
- Throttles API calls (min 6 hours between syncs)
- Detects location changes
- Prefetches 30 days when online
- Falls back to calculation when offline
- Merges API data with cached data
- Triggers notification scheduling

**Integration Points:**
```dart
// When internet is detected
await syncService.onInternetConnected(...);

// On app startup
await syncService.syncAndScheduleNotifications(...);

// When user changes prayer settings
await syncService.refreshNotificationsOnly(...);
```

### 4. **State Management (Cubit)**

#### `PrayerTimesCubit`
Presentation layer state:
```dart
class PrayerTimesSuccess extends PrayerTimesState {
  final PrayerTimesEntity prayerTimes;        // Today's times
  final PrayerTimesSource source;             // Where it came from
  final List<PrayerTimesEntity> upcoming;     // Next 30 days
  final bool isScheduled;                     // Notifications scheduled?
  final bool isSynced;                        // Fresh from API?
}
```

---

## Usage Examples

### 1. App Initialization (main.dart)

```dart
void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  
  // ... existing init code ...
  
  // Initialize prayer times system
  await PrayerTimesServiceLocator.setup();
  
  // Optional: Trigger initial sync
  final syncService = PrayerTimesServiceLocator.get<PrayerSyncService>();
  await syncService.syncAndScheduleNotifications(
    country: 'SA',
    city: 'Riyadh',
    latitude: 24.7136,
    longitude: 46.6753,
    timezone: 'Asia/Riyadh',
    notificationConfig: PrayerNotificationConfig(
      notifyFajr: true,
      notifyDhuhr: true,
      // ...
    ),
  );
  
  runApp(const MyApp());
}
```

### 2. Fetch Prayer Times in Widget

```dart
class PrayerTimesPage extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      create: (_) => PrayerTimesServiceLocator.get<PrayerTimesCubit>()
        ..fetchTodaysPrayerTimes(
          date: DateTime.now(),
          country: 'SA',
          city: 'Riyadh',
          latitude: 24.7136,
          longitude: 46.6753,
          timezone: 'Asia/Riyadh',
        ),
      child: BlocBuilder<PrayerTimesCubit, PrayerTimesState>(
        builder: (context, state) {
          if (state is PrayerTimesLoading) {
            return const LoadingWidget();
          }
          
          if (state is PrayerTimesSuccess) {
            return Column(
              children: [
                Text('Source: ${state.source.displayName}'),
                Text('Fajr: ${state.prayerTimes.fajr}'),
                Text('Dhuhr: ${state.prayerTimes.dhuhr}'),
                // ... more prayers
                if (!state.isScheduled)
                  ElevatedButton(
                    onPressed: () {
                      // Schedule notifications
                      final scheduler = PrayerTimesServiceLocator
                          .get<PrayerNotificationScheduler>();
                      scheduler.scheduleForDay(
                        prayerTimes: state.prayerTimes,
                        config: myConfig,
                        locationKey: 'SA:Riyadh',
                      );
                    },
                    child: const Text('Schedule Notifications'),
                  ),
              ],
            );
          }
          
          if (state is PrayerTimesError) {
            return Text('Error: ${state.message}');
          }
          
          return const SizedBox.shrink();
        },
      ),
    );
  }
}
```

### 3. Background Sync (workmanager)

```dart
// In your workmanager callback
void callbackDispatcher() {
  Workmanager().executeTask((task, inputData) async {
    try {
      final syncService = PrayerTimesServiceLocator
          .get<PrayerSyncService>();
      
      await syncService.syncAndScheduleNotifications(
        country: 'SA',
        city: 'Riyadh',
        latitude: 24.7136,
        longitude: 46.6753,
        timezone: 'Asia/Riyadh',
        notificationConfig: userConfig,
        forceSync: false,
      );
      
      return true;
    } catch (e) {
      return false;
    }
  });
}

// Schedule periodic sync (e.g., every 6 hours)
await Workmanager().registerPeriodicTask(
  'prayerSync',
  'prayerSyncTask',
  frequency: const Duration(hours: 6),
);
```

### 4. Handle Location Changes

```dart
// When user changes location
Future<void> onLocationChanged(String newCountry, String newCity) async {
  final syncService = PrayerTimesServiceLocator
      .get<PrayerSyncService>();
  
  // Cancel old notifications
  await syncService.notificationScheduler.cancelForLocation('SA:Riyadh');
  
  // Sync for new location
  await syncService.syncAndScheduleNotifications(
    country: newCountry,
    city: newCity,
    latitude: newLat,
    longitude: newLng,
    timezone: newTz,
    notificationConfig: userConfig,
    forceSync: true,
  );
}
```

### 5. Handle Internet Connection

```dart
// Use connectivity_plus or similar
StreamSubscription<ConnectivityResult> subscription =
    Connectivity().onConnectivityChanged.listen((result) async {
  if (result == ConnectivityResult.wifi ||
      result == ConnectivityResult.mobile) {
    // Internet is back, trigger sync
    final syncService = PrayerTimesServiceLocator
        .get<PrayerSyncService>();
    
    await syncService.onInternetConnected(
      country: 'SA',
      city: 'Riyadh',
      latitude: 24.7136,
      longitude: 46.6753,
      timezone: 'Asia/Riyadh',
      notificationConfig: userConfig,
    );
  }
});
```

---

## Edge Cases Handled

### 1. Date Changed After Midnight ✅
- Scheduled notifications automatically become invalid
- Next app open or background task will schedule new day
- Old notifications don't fire (already passed)

### 2. User Changed Location ✅
- Cache validation fails on new coordinates
- Falls back to calculation or new API fetch
- Old notifications canceled via `cancelForLocation()`

### 3. User Changed Madhab/Method ✅
- Cache validation detects method/madhab mismatch
- Cache invalidated, fallback to calculation
- Fresh API call on next internet connection

### 4. API Returns Partial Data ✅
- Repository continues with remaining dates
- Partial results returned to caller
- Cache not corrupted

### 5. Device Offline for Multiple Days ✅
- Cached dates still used if valid
- Future dates calculated locally
- When internet returns, older dates refreshed

### 6. App Restarted ✅
- Scheduled notification metadata persisted in Hive
- Can recover which notifications were scheduled
- Can prevent duplicates

### 7. Timezone Issues ✅
- All times stored in UTC, converted at schedule time
- Uses `timezone` package for DST handling
- `zonedSchedule` ensures correct wall-clock time

### 8. Duplicate Notifications ✅
- Stable ID generation: `hash(prayerName:date:location)`
- Same prayer/date/location always gets same ID
- Rescheduling overwrites previous

### 9. Past Prayer Times ✅
- Filtered out before scheduling
- Not scheduled if already passed

### 10. Quiet Hours ✅
- Configured per user
- Checked before scheduling
- Respects user preferences

---

## Testing

### Unit Tests
```dart
test('Cache validation detects location change', () async {
  // Create cache for Riyadh
  // Then try to validate for Jeddah
  // Should fail validation
});

test('Offline fallback uses adhan_dart', () async {
  // Mock dio.hasConnectivity() → false
  // Mock no cache
  // Should return source: Adhan
});

test('Multi-day scheduling creates 30 notifications', () async {
  // Pass 30 days of prayer times
  // Verify 30*5=150 notifications scheduled
});
```

### Integration Tests
```dart
test('Full offline-first flow', () async {
  // 1. Go online, fetch API
  // 2. Verify source: API
  // 3. Go offline
  // 4. Verify source: Cache
  // 5. Clear cache
  // 6. Verify source: Adhan
});
```

---

## Performance Considerations

### API Calls
- **Throttled**: Minimum 6 hours between syncs
- **Prefetch**: 30 days in one call (if API supports)
- **Smart Merge**: Only update changed dates

### Storage
- **Hive Cache**: ~100KB for 1 year of data
- **Notifications Metadata**: ~50KB for 30 scheduled
- **Cleanup**: Auto-remove entries >30 days old

### Battery
- **Efficient**: Background task every 6 hours (not continuous)
- **Exact Alarms**: Scheduled accurately to minute
- **No Polling**: No wake-locks except at notification time

---

## Next Steps

1. **Generate Hive TypeAdapters**
   ```bash
   flutter pub run build_runner build
   ```

2. **Add to Pubspec** (if needed)
   ```yaml
   dependencies:
     get_it: ^7.0.0
     build_runner: ^2.0.0  # Dev only
   ```

3. **Customize Notification Content** in `prayer_notification_scheduler.dart`:
   ```dart
   String _generateTitle(String prayerName) {
     // Add custom translations, emojis, etc.
   }
   ```

4. **Add Connectivity Monitoring** (workmanager + connectivity_plus)

5. **UI Integration** - Create custom widgets for prayer cards showing source

---

## Architecture Diagram

```
┌─────────────────────────────────────────────────────────────┐
│                    Presentation Layer                        │
│  ┌──────────────────────────────────────────────────────┐  │
│  │ PrayerTimesCubit (State Management)                   │  │
│  └────────────────────┬─────────────────────────────────┘  │
└─────────────────────────────────────────────────────────────┘
                       │
┌─────────────────────┴──────────────────────────────────────┐
│                    Domain Layer                             │
│  ┌──────────────────────────────────────────────────────┐  │
│  │ Use Cases:                                           │  │
│  │ • GetPrayerTimesUseCase                              │  │
│  │ • PrefetchUpcomingPrayerTimesUseCase                 │  │
│  │ • SyncPrayerTimesUseCase                             │  │
│  └────────────────────┬─────────────────────────────────┘  │
│                                                              │
│  ┌──────────────────────────────────────────────────────┐  │
│  │ Repository (Abstract)                                │  │
│  └────────────────────┬─────────────────────────────────┘  │
└─────────────────────────────────────────────────────────────┘
                       │
┌─────────────────────┴──────────────────────────────────────┐
│                    Data Layer                               │
│  ┌──────────────────────────────────────────────────────┐  │
│  │ RepositoryImpl (Offline-First Logic)                  │  │
│  │ • Orchestrates three data sources                    │  │
│  │ • Implements fallback strategy                       │  │
│  └────────────────┬──────────────────┬───────────────┬──┘  │
├────────────────────┼──────────────────┼───────────────┼─────┤
│                    │                  │               │     │
│  ┌────────────┐   │   ┌─────────┐   │   ┌────────┐   │    │
│  │ Remote DS  │   │   │ Local DS │   │   │Calc DS │   │    │
│  │(Aladhan)   │   │   │ (Hive)  │   │   │(adhan)│   │    │
│  └────────────┘   │   └─────────┘   │   └────────┘   │    │
│                    │                  │               │     │
│                   API              SQLite/NoSQL    Calculate │
└─────────────────────────────────────────────────────────────┘

┌─────────────────────────────────────────────────────────────┐
│                    Services (Core)                           │
│  ┌──────────────────────────────────────────────────────┐  │
│  │ PrayerNotificationScheduler (Multi-day strategy)     │  │
│  │ PrayerSyncService (Sync orchestration)               │  │
│  └──────────────────────────────────────────────────────┘  │
└─────────────────────────────────────────────────────────────┘
```

---

## Summary

This system provides:

✅ **Complete offline-first architecture**
✅ **Multi-day notification scheduling (30+ days)**
✅ **No need to open app daily**
✅ **Source-aware data models**
✅ **Intelligent cache validation**
✅ **Fallback to local calculation**
✅ **Production-ready error handling**
✅ **Timezone-aware scheduling**
✅ **Background sync support**
✅ **Scalable and maintainable**

All edge cases are handled, and the system gracefully degrades when internet is unavailable.
