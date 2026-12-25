import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_compass_plus/flutter_compass_plus.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:geolocator/geolocator.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/constants/app_colors.dart';
import '../../core/constants/app_style.dart';
import '../../core/routing/routes.dart';
import '../../core/services/background_reschedule_service.dart';
import '../../core/services/location_service.dart';
import '../../core/services/shared_location_service.dart';
import 'qibla_logic.dart';

/// Where the coordinates behind the bearing came from.
enum QiblaLocationSource { gps, manualCity, saved }

class QiblaLocation {
  const QiblaLocation({
    required this.latitude,
    required this.longitude,
    required this.source,
    this.placeLabel,
  });

  final double latitude;
  final double longitude;
  final QiblaLocationSource source;
  final String? placeLabel;
}

/// Thrown by the default loader when no usable location exists and
/// the user must act (grant permission / enable GPS / pick a city).
class QiblaLocationUnavailable implements Exception {
  const QiblaLocationUnavailable(this.reason);
  final String reason;
}

typedef QiblaLocationLoader = Future<QiblaLocation> Function();
typedef QiblaDeclinationLoader =
    Future<double?> Function(double latitude, double longitude);

/// Qibla compass.
///
/// Accuracy chain, end to end:
/// - Bearing: great-circle direction to the Kaaba from true north
///   ([QiblaLogic.bearing], adhan_dart).
/// - Heading: device compass. iOS reports true heading when
///   location permission is granted. Android reports magnetic
///   heading, corrected with the magnetic declination from
///   Android's GeomagneticField (WMM) via the system channel —
///   without that correction the needle would sit a few degrees
///   off across the Gulf/Egypt and much more elsewhere.
/// - The dial is smoothed on the circle (no 359°→0° swing), shows
///   the sensor's own accuracy estimate, and warns when the
///   platform says the compass needs figure-eight calibration.
///   A phone magnetometer is still a magnetometer: metal, magnets
///   and magnetic cases disturb it, and the screen says so.
class QiblaScreen extends StatefulWidget {
  const QiblaScreen({
    super.key,
    this.locationLoader,
    this.compassStream,
    this.declinationLoader,
    this.isAndroid,
  });

  /// Injectable for tests; defaults resolve the app's saved/manual
  /// location or a fresh GPS fix.
  final QiblaLocationLoader? locationLoader;
  final Stream<CompassEvent>? compassStream;
  final QiblaDeclinationLoader? declinationLoader;
  final bool? isAndroid;

  @override
  State<QiblaScreen> createState() => _QiblaScreenState();
}

class _QiblaScreenState extends State<QiblaScreen> with WidgetsBindingObserver {
  QiblaLocation? _location;
  Object? _locationError;
  bool _loadingLocation = true;
  double? _declination;
  double? _lastRawHeading;
  bool _iosMagneticOnly = false;

  StreamSubscription<CompassEvent>? _compassSub;
  final HeadingSmoother _smoother = HeadingSmoother();
  double? _heading;
  double? _accuracy;
  bool _needsCalibration = false;
  bool _compassMissing = false;
  bool _wasAligned = false;

  bool get _isAndroid =>
      widget.isAndroid ?? defaultTargetPlatform == TargetPlatform.android;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _loadLocation();
    _listenCompass();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _compassSub?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Returning from system settings (permission/GPS just enabled)
    // must retry instead of leaving the gate looping.
    if (state == AppLifecycleState.resumed &&
        _locationError != null &&
        !_loadingLocation) {
      _loadLocation();
    }
  }

  Future<void> _loadLocation() async {
    setState(() {
      _loadingLocation = true;
      _locationError = null;
    });
    try {
      final location = await (widget.locationLoader ?? _defaultLocation)();
      if (!mounted) return;
      setState(() {
        _location = location;
        _loadingLocation = false;
      });
      await _loadDeclination(location);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _locationError = e;
        _loadingLocation = false;
      });
    }
  }

  /// Manual city wins and is never asked for GPS (standing rule).
  /// Otherwise a fresh fix when permission is already granted, then
  /// the saved location, then an explicit permission request from
  /// this screen's own button flow.
  Future<QiblaLocation> _defaultLocation() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload();
    final manual =
        prefs.getBool(BackgroundRescheduleService.prefsLocationManual) ?? false;
    final savedLat = prefs.getDouble(BackgroundRescheduleService.prefsLat);
    final savedLng = prefs.getDouble(BackgroundRescheduleService.prefsLng);
    if (manual && savedLat != null && savedLng != null) {
      // iOS heading is true north only with location permission;
      // a manual-city user is never asked, so flag the magnetic
      // fallback honestly instead of silently showing it as true.
      if (!_isAndroid && !await LocationService.hasPermission()) {
        _iosMagneticOnly = true;
      }
      return QiblaLocation(
        latitude: savedLat,
        longitude: savedLng,
        source: QiblaLocationSource.manualCity,
      );
    }
    if (await LocationService.hasPermission()) {
      try {
        final pos = await SharedLocationService.instance.getCurrentLocation();
        return QiblaLocation(
          latitude: pos.latitude,
          longitude: pos.longitude,
          source: QiblaLocationSource.gps,
        );
      } catch (_) {
        if (savedLat != null && savedLng != null) {
          return QiblaLocation(
            latitude: savedLat,
            longitude: savedLng,
            source: QiblaLocationSource.saved,
          );
        }
        rethrow;
      }
    }
    if (savedLat != null && savedLng != null && !manual) {
      // Saved GPS place but permission since revoked: do not reuse
      // it silently (same gate as home/calendar).
      throw const QiblaLocationUnavailable('permission');
    }
    throw const QiblaLocationUnavailable('permission');
  }

  Future<void> _requestPermissionAndLoad() async {
    final granted = await LocationService.requestPermission();
    if (!mounted) return;
    if (granted) {
      _iosMagneticOnly = false;
      await _loadLocation();
    } else {
      setState(() => _locationError = const QiblaLocationUnavailable('denied'));
    }
  }

  Future<void> _loadDeclination(QiblaLocation location) async {
    if (!_isAndroid) return;
    try {
      final loader = widget.declinationLoader ?? _platformDeclination;
      final value = await loader(location.latitude, location.longitude);
      if (!mounted) return;
      if (value != null && value.isFinite) {
        setState(() {
          _declination = value;
          // Readings that arrived before the declination were
          // magnetic; re-apply the correction to the latest one
          // immediately instead of waiting for the next reading
          // and the smoother to catch up.
          final raw = _lastRawHeading;
          if (raw != null) {
            _smoother.reset();
            _heading = _smoother.add(QiblaLogic.magneticToTrue(raw, value));
          }
        });
      }
      // Null/non-finite: _declination stays null, so the note
      // below honestly says magnetic north instead of claiming
      // true north.
    } catch (_) {
      // Same honest magnetic fallback; never crash the compass.
    }
  }

  static const _systemChannel = MethodChannel('com.example.mosques_app/system');

  Future<double?> _platformDeclination(double lat, double lng) =>
      _systemChannel.invokeMethod<double>('magneticDeclination', {
        'latitude': lat,
        'longitude': lng,
      });

  void _listenCompass() {
    final stream = widget.compassStream ?? FlutterCompass.events;
    if (stream == null) {
      _compassMissing = true;
      return;
    }
    _compassSub = stream.listen(
      (event) {
        if (!mounted) return;
        final raw = event.heading;
        setState(() {
          _accuracy = event.accuracy;
          _needsCalibration = event.needsCalibration;
          if (raw == null) {
            _compassMissing = true;
          } else {
            _compassMissing = false;
            _lastRawHeading = raw;
            final corrected = (_isAndroid && _declination != null)
                ? QiblaLogic.magneticToTrue(raw, _declination!)
                : raw;
            _heading = _smoother.add(corrected);
          }
        });
        _maybeHaptic();
      },
      onError: (_) {
        if (mounted) setState(() => _compassMissing = true);
      },
    );
  }

  void _maybeHaptic() {
    final location = _location;
    final heading = _heading;
    if (location == null || heading == null) return;
    final aligned = QiblaLogic.isAligned(
      heading,
      QiblaLogic.bearing(location.latitude, location.longitude),
    );
    if (aligned && !_wasAligned) {
      HapticFeedback.mediumImpact();
    }
    _wasAligned = aligned;
  }

  @override
  Widget build(BuildContext context) {
    final isAr = context.locale.languageCode == 'ar';
    return Scaffold(
      backgroundColor: AppColor.surfaceDim,
      appBar: AppBar(
        backgroundColor: AppColor.surfaceDim,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        leading: IconButton(
          icon: Icon(Icons.arrow_back, color: AppColor.primaryColor1),
          onPressed: () => Navigator.of(context).maybePop(),
        ),
        title: Text(
          'qibla'.tr(),
          style: TextStyle(
            color: AppColor.primaryColor1,
            fontSize: 22.sp,
            fontWeight: FontWeight.w700,
            fontFamily: 'IBMPlexSansArabic',
          ),
        ),
        centerTitle: true,
      ),
      body: SafeArea(
        child: _loadingLocation
            ? const Center(child: CircularProgressIndicator())
            : _locationError != null || _location == null
            ? _buildLocationGate(isAr)
            : _buildCompass(isAr),
      ),
    );
  }

  Widget _buildLocationGate(bool isAr) {
    return Padding(
      padding: EdgeInsets.all(24.w),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            Icons.explore_outlined,
            size: 64.sp,
            color: AppColor.primaryColor1,
          ),
          SizedBox(height: 16.h),
          Text(
            'qibla_no_location'.tr(),
            textAlign: TextAlign.center,
            style: AppStyle.regular16.copyWith(height: 1.6),
          ),
          SizedBox(height: 24.h),
          FilledButton(
            onPressed: _requestPermissionAndLoad,
            style: FilledButton.styleFrom(
              backgroundColor: AppColor.primaryColor1,
              foregroundColor: AppColor.onPrimary,
              padding: EdgeInsets.symmetric(horizontal: 28.w, vertical: 14.h),
            ),
            child: Text('qibla_allow_location'.tr()),
          ),
          SizedBox(height: 12.h),
          OutlinedButton(
            onPressed: _pickCityManually,
            child: Text('pick_city_manually'.tr()),
          ),
          SizedBox(height: 12.h),
          TextButton(
            onPressed: _openSettings,
            child: Text('qibla_open_settings'.tr()),
          ),
        ],
      ),
    );
  }

  Future<void> _pickCityManually() async {
    await Navigator.of(
      context,
      rootNavigator: true,
    ).pushNamed(Routes.changeLocation);
    if (mounted) _loadLocation();
  }

  Future<void> _openSettings() async {
    // GPS switched off needs location settings; a denied
    // permission needs app settings. Sending both to app
    // settings left the gate looping.
    final serviceEnabled = await Geolocator.isLocationServiceEnabled();
    if (serviceEnabled) {
      await Geolocator.openAppSettings();
    } else {
      await Geolocator.openLocationSettings();
    }
  }

  Widget _buildCompass(bool isAr) {
    final location = _location!;
    final bearing = QiblaLogic.bearing(location.latitude, location.longitude);
    final distance = QiblaLogic.distanceKm(
      location.latitude,
      location.longitude,
    );
    final heading = _heading;
    final delta = heading == null
        ? null
        : QiblaLogic.signedDelta(heading, bearing);
    final aligned = delta != null && delta.abs() <= 3;
    final cardinal = 'qibla_cardinal_${QiblaLogic.cardinalIndex(bearing)}'.tr();

    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(24.w, 8.h, 24.w, 32.h),
      child: Column(
        children: [
          Text(
            aligned
                ? 'qibla_aligned'.tr()
                : delta == null
                ? 'qibla_turn_hint'.tr()
                : delta > 0
                ? 'qibla_turn_right'.tr(
                    namedArgs: {'degrees': delta.abs().round().toString()},
                  )
                : 'qibla_turn_left'.tr(
                    namedArgs: {'degrees': delta.abs().round().toString()},
                  ),
            textAlign: TextAlign.center,
            style: AppStyle.bold20.copyWith(
              color: aligned ? AppColor.badgeGold : AppColor.onSurface,
            ),
          ),
          SizedBox(height: 20.h),
          Center(
            child: SizedBox(
              width: 300.w,
              height: 300.w,
              child: CustomPaint(
                painter: _QiblaDialPainter(
                  heading: heading ?? 0,
                  bearing: bearing,
                  aligned: aligned,
                  hasHeading: heading != null,
                  isDark: AppColor.isDark,
                ),
              ),
            ),
          ),
          SizedBox(height: 20.h),
          if (_compassMissing) ...[
            _noteCard(Icons.sensors_off_outlined, 'qibla_no_compass'.tr()),
            SizedBox(height: 12.h),
          ],
          if (_needsCalibration) ...[
            _noteCard(Icons.screen_rotation_outlined, 'qibla_calibrate'.tr()),
            SizedBox(height: 12.h),
          ],
          _infoCard([
            _infoRow(
              Icons.explore_outlined,
              'qibla_bearing'.tr(),
              '${QiblaLogic.displayDegrees(bearing)}° · $cardinal',
            ),
            _infoRow(
              Icons.straighten_outlined,
              'qibla_distance'.tr(),
              'qibla_distance_km'.tr(
                namedArgs: {'km': _formatKm(distance, isAr)},
              ),
            ),
            _infoRow(
              Icons.navigation_outlined,
              'qibla_heading'.tr(),
              heading == null ? '—' : '${QiblaLogic.displayDegrees(heading)}°',
            ),
            if (_accuracy != null)
              _infoRow(
                Icons.gps_fixed_outlined,
                'qibla_accuracy'.tr(),
                '±${_accuracy!.round()}°',
              ),
            _infoRow(
              Icons.place_outlined,
              'qibla_location_source'.tr(),
              switch (location.source) {
                QiblaLocationSource.gps => 'qibla_source_gps'.tr(),
                QiblaLocationSource.manualCity => 'qibla_source_manual'.tr(),
                QiblaLocationSource.saved => 'qibla_source_saved'.tr(),
              },
            ),
          ]),
          SizedBox(height: 12.h),
          Text(
            _iosMagneticOnly
                ? 'qibla_magnetic_note'.tr()
                : (_isAndroid && _declination == null)
                ? 'qibla_magnetic_note_android'.tr()
                : 'qibla_accuracy_note'.tr(),
            textAlign: TextAlign.center,
            style: AppStyle.regular12.copyWith(
              color: AppColor.onSurfaceVariant,
              height: 1.6,
            ),
          ),
        ],
      ),
    );
  }

  String _formatKm(double km, bool isAr) {
    final rounded = km.round().toString();
    final buffer = StringBuffer();
    for (var i = 0; i < rounded.length; i++) {
      if (i > 0 && (rounded.length - i) % 3 == 0) {
        buffer.write(isAr ? '٬' : ',');
      }
      buffer.write(rounded[i]);
    }
    return buffer.toString();
  }

  Widget _noteCard(IconData icon, String text) {
    return Container(
      width: double.infinity,
      padding: EdgeInsets.all(14.w),
      decoration: BoxDecoration(
        color: AppColor.primaryContainer.withValues(alpha: 0.25),
        borderRadius: BorderRadius.circular(12.r),
        border: Border.all(
          color: AppColor.primaryColor1.withValues(alpha: 0.5),
        ),
      ),
      child: Row(
        children: [
          Icon(icon, color: AppColor.badgeGold, size: 22.sp),
          SizedBox(width: 10.w),
          Expanded(
            child: Text(text, style: AppStyle.regular14.copyWith(height: 1.5)),
          ),
        ],
      ),
    );
  }

  Widget _infoCard(List<Widget> rows) {
    return Container(
      decoration: BoxDecoration(
        color: AppColor.surfaceContainer,
        borderRadius: BorderRadius.circular(12.r),
        border: Border.all(
          color: AppColor.outlineVariant.withValues(alpha: 0.15),
        ),
      ),
      padding: EdgeInsets.symmetric(horizontal: 16.w, vertical: 6.h),
      child: Column(children: rows),
    );
  }

  Widget _infoRow(IconData icon, String label, String value) {
    return Padding(
      padding: EdgeInsets.symmetric(vertical: 10.h),
      child: Row(
        children: [
          Icon(icon, color: AppColor.primaryColor1, size: 20.sp),
          SizedBox(width: 12.w),
          Expanded(child: Text(label, style: AppStyle.regular14)),
          Text(
            value,
            style: AppStyle.semiBold16.copyWith(color: AppColor.onSurface),
          ),
        ],
      ),
    );
  }
}

/// Compass dial: the ring (cardinals + ticks + Qibla marker) rotates
/// against the heading so the gold Kaaba marker always points at
/// the Qibla in the real world; the fixed triangle at the top is
/// where the phone itself points. Aligned = marker under triangle.
class _QiblaDialPainter extends CustomPainter {
  const _QiblaDialPainter({
    required this.heading,
    required this.bearing,
    required this.aligned,
    required this.hasHeading,
    required this.isDark,
  });

  final double heading;
  final double bearing;
  final bool aligned;
  final bool hasHeading;
  final bool isDark;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.width / 2;
    final gold = AppColor.primaryColor1;
    final ringColor = aligned ? AppColor.badgeGold : AppColor.outlineVariant;

    canvas.drawCircle(
      center,
      radius - 2,
      Paint()
        ..color = AppColor.surfaceContainer
        ..style = PaintingStyle.fill,
    );
    canvas.drawCircle(
      center,
      radius - 2,
      Paint()
        ..color = ringColor.withValues(alpha: aligned ? 1 : 0.6)
        ..style = PaintingStyle.stroke
        ..strokeWidth = aligned ? 3.5 : 1.5,
    );

    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.rotate(-heading * math.pi / 180);

    // Ticks every 15°, longer at cardinals.
    final tickPaint = Paint()
      ..color = AppColor.onSurfaceVariant.withValues(alpha: 0.55)
      ..strokeWidth = 1.5;
    for (var deg = 0; deg < 360; deg += 15) {
      final major = deg % 90 == 0;
      final a = deg * math.pi / 180;
      final outer = radius - 10;
      final inner = outer - (major ? 16 : 9);
      canvas.drawLine(
        Offset(math.sin(a) * inner, -math.cos(a) * inner),
        Offset(math.sin(a) * outer, -math.cos(a) * outer),
        tickPaint,
      );
    }

    // Cardinal letters.
    const cardinals = ['N', 'E', 'S', 'W'];
    for (var i = 0; i < 4; i++) {
      final a = i * math.pi / 2;
      final pos = Offset(
        math.sin(a) * (radius - 42),
        -math.cos(a) * (radius - 42),
      );
      // Counter-rotate so letters stay upright while dial turns.
      canvas.save();
      canvas.translate(pos.dx, pos.dy);
      canvas.rotate(heading * math.pi / 180);
      _drawText(
        canvas,
        cardinals[i],
        Offset.zero,
        TextStyle(
          color: i == 0 ? gold : AppColor.onSurfaceVariant,
          fontSize: 17,
          fontWeight: FontWeight.w800,
          fontFamily: 'IBMPlexSansArabic',
        ),
      );
      canvas.restore();
    }

    // Qibla marker: gold needle + Kaaba square at the bearing.
    final b = bearing * math.pi / 180;
    final dir = Offset(math.sin(b), -math.cos(b));
    canvas.drawLine(
      dir * 18,
      dir * (radius - 58),
      Paint()
        ..color = gold
        ..strokeWidth = 4
        ..strokeCap = StrokeCap.round,
    );
    final kaabaCenter = dir * (radius - 42);
    canvas.save();
    canvas.translate(kaabaCenter.dx, kaabaCenter.dy);
    canvas.rotate(b);
    final kaabaRect = Rect.fromCenter(
      center: Offset.zero,
      width: 22,
      height: 22,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(kaabaRect, const Radius.circular(3)),
      Paint()..color = const Color(0xFF111111),
    );
    canvas.drawRect(Rect.fromLTWH(-11, -7, 22, 5), Paint()..color = gold);
    canvas.restore();

    canvas.restore();

    // Fixed top marker: where the phone points.
    final marker = Path()
      ..moveTo(center.dx, 0)
      ..lineTo(center.dx - 10, 18)
      ..lineTo(center.dx + 10, 18)
      ..close();
    canvas.drawPath(
      marker,
      Paint()..color = aligned ? AppColor.badgeGold : AppColor.onSurface,
    );

    // Center hub.
    canvas.drawCircle(center, 7, Paint()..color = gold);
    canvas.drawCircle(center, 3, Paint()..color = AppColor.surfaceContainer);

    if (!hasHeading) {
      _drawText(
        canvas,
        '—',
        center + const Offset(0, 34),
        TextStyle(color: AppColor.onSurfaceVariant, fontSize: 16),
      );
    }
  }

  void _drawText(Canvas canvas, String text, Offset center, TextStyle style) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: ui.TextDirection.ltr,
    )..layout();
    painter.paint(
      canvas,
      center - Offset(painter.width / 2, painter.height / 2),
    );
  }

  @override
  bool shouldRepaint(_QiblaDialPainter old) =>
      old.heading != heading ||
      old.bearing != bearing ||
      old.aligned != aligned ||
      old.hasHeading != hasHeading ||
      old.isDark != isDark;
}
