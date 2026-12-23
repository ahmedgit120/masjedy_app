import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:mosques_app/core/cubit/location_permission_cubit.dart';
import 'package:mosques_app/core/cubit/location_permission_state.dart';

class FakeGateway implements LocationPermissionGateway {
  FakeGateway({
    this.serviceEnabled = true,
    this.current = LocationPermission.denied,
    this.afterRequest = LocationPermission.denied,
    this.throwOnCheck = false,
    this.throwOnRequest = false,
  });

  bool serviceEnabled;
  LocationPermission current;
  LocationPermission afterRequest;
  bool throwOnCheck;
  bool throwOnRequest;
  int checkCalls = 0;
  int requestCalls = 0;

  @override
  Future<bool> isLocationServiceEnabled() async => serviceEnabled;

  @override
  Future<LocationPermission> checkPermission() async {
    checkCalls++;
    if (throwOnCheck) throw Exception('platform error');
    return current;
  }

  @override
  Future<LocationPermission> requestPermission() async {
    requestCalls++;
    if (throwOnRequest) throw Exception('platform error');
    current = afterRequest;
    return afterRequest;
  }
}

void main() {
  group('ensurePermissionForAppOpen (every app open / resume)', () {
    test('whileInUse granted: no dialog', () async {
      final g = FakeGateway(current: LocationPermission.whileInUse);
      final cubit = LocationPermissionCubit(gateway: g);
      final s = await cubit.ensurePermissionForAppOpen();
      expect(s, isA<LocationPermissionGranted>());
      expect(g.requestCalls, 0);
      await cubit.close();
    });

    test('always granted: no dialog', () async {
      final g = FakeGateway(current: LocationPermission.always);
      final cubit = LocationPermissionCubit(gateway: g);
      expect(
        await cubit.ensurePermissionForAppOpen(),
        isA<LocationPermissionGranted>(),
      );
      expect(g.requestCalls, 0);
      await cubit.close();
    });

    test('allow-once expired (denied again): asks again this open, '
        'and again on the next open until lasting grant', () async {
      // Session 1: user picks "allow once" -> whileInUse for the session.
      final g = FakeGateway(
        current: LocationPermission.denied,
        afterRequest: LocationPermission.whileInUse,
      );
      var cubit = LocationPermissionCubit(gateway: g);
      expect(
        await cubit.ensurePermissionForAppOpen(),
        isA<LocationPermissionGranted>(),
      );
      expect(g.requestCalls, 1);
      await cubit.close();

      // Session 2: one-time grant lapsed, platform reports denied again.
      g.current = LocationPermission.denied;
      g.afterRequest = LocationPermission.denied;
      cubit = LocationPermissionCubit(gateway: g);
      expect(
        await cubit.ensurePermissionForAppOpen(),
        isA<LocationPermissionDenied>(),
      );
      expect(g.requestCalls, 2, reason: 'must re-ask on the new open');
      await cubit.close();

      // Session 3: still not granted -> asks yet again.
      cubit = LocationPermissionCubit(gateway: g);
      await cubit.ensurePermissionForAppOpen();
      expect(g.requestCalls, 3);
      await cubit.close();
    });

    test('denied then granted in dialog: granted', () async {
      final g = FakeGateway(
        current: LocationPermission.denied,
        afterRequest: LocationPermission.always,
      );
      final cubit = LocationPermissionCubit(gateway: g);
      expect(
        await cubit.ensurePermissionForAppOpen(),
        isA<LocationPermissionGranted>(),
      );
      expect(g.requestCalls, 1);
      await cubit.close();
    });

    test('unableToDetermine is askable', () async {
      final g = FakeGateway(
        current: LocationPermission.unableToDetermine,
        afterRequest: LocationPermission.whileInUse,
      );
      final cubit = LocationPermissionCubit(gateway: g);
      expect(
        await cubit.ensurePermissionForAppOpen(),
        isA<LocationPermissionGranted>(),
      );
      expect(g.requestCalls, 1);
      await cubit.close();
    });

    test('deniedForever: no request loop, settings state', () async {
      final g = FakeGateway(current: LocationPermission.deniedForever);
      final cubit = LocationPermissionCubit(gateway: g);
      expect(
        await cubit.ensurePermissionForAppOpen(),
        isA<LocationPermissionDeniedForever>(),
      );
      await cubit.ensurePermissionForAppOpen();
      await cubit.requestPermission();
      expect(g.requestCalls, 0);
      await cubit.close();
    });

    test('service disabled: no request, disabled state', () async {
      final g = FakeGateway(
        serviceEnabled: false,
        current: LocationPermission.whileInUse,
      );
      final cubit = LocationPermissionCubit(gateway: g);
      expect(
        await cubit.ensurePermissionForAppOpen(),
        isA<LocationServiceDisabled>(),
      );
      expect(g.requestCalls, 0);
      await cubit.close();
    });

    test('platform throws on check: treated as denied, then asks', () async {
      final g = FakeGateway(
        throwOnCheck: true,
        afterRequest: LocationPermission.whileInUse,
      );
      final cubit = LocationPermissionCubit(gateway: g);
      expect(
        await cubit.ensurePermissionForAppOpen(),
        isA<LocationPermissionGranted>(),
      );
      await cubit.close();
    });

    test('platform throws on request: denied, no crash', () async {
      final g = FakeGateway(throwOnRequest: true);
      final cubit = LocationPermissionCubit(gateway: g);
      expect(
        await cubit.ensurePermissionForAppOpen(),
        isA<LocationPermissionDenied>(),
      );
      await cubit.close();
    });

    test('checkPermission never shows dialog', () async {
      final g = FakeGateway(current: LocationPermission.denied);
      final cubit = LocationPermissionCubit(gateway: g);
      expect(await cubit.checkPermission(), isA<LocationPermissionDenied>());
      expect(g.requestCalls, 0);
      await cubit.close();
    });

    test('grant made in system settings is picked up on re-check', () async {
      final g = FakeGateway(current: LocationPermission.deniedForever);
      final cubit = LocationPermissionCubit(gateway: g);
      expect(
        await cubit.ensurePermissionForAppOpen(),
        isA<LocationPermissionDeniedForever>(),
      );
      g.current = LocationPermission.whileInUse; // user fixed it in settings
      expect(
        await cubit.ensurePermissionForAppOpen(),
        isA<LocationPermissionGranted>(),
      );
      expect(g.requestCalls, 0);
      await cubit.close();
    });
  });
}
