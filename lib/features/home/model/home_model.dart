import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:mosques_app/core/services/adhan_prayer_service.dart';
import 'package:mosques_app/core/utils/timezone_resolver.dart';

class PrayerModel {
  final String name;
  final String time;
  final IconData icon;
  final bool isHighlighted;

  PrayerModel({
    required this.name,
    required this.time,
    required this.icon,
    this.isHighlighted = false,
  });
}

/// Prayer times model produced by offline adhan_dart calculations.
/// All time strings are converted from UTC to the prayer location's local
/// timezone using [TimezoneResolver], NOT the device's timezone.
class AladhanPrayerTimesModel {
  final String fajr;
  final String sunrise;
  final String dhuhr;
  final String asr;
  final String maghrib;
  final String isha;
  final double latitude;
  final double longitude;

  /// Legacy field, always 0: prayer times are calculated at sea
  /// level by decision (docs/prayer-accuracy.md). Kept so old
  /// caches/tests still parse; never populated from GPS, never
  /// persisted.
  final double altitude;
  final DateTime date;
  final String countryCode;
  final String methodName;
  final String methodId;
  final String settingsKey;
  final String ianaTimezone;
  final String source;
  final bool timezoneIsFallback;

  AladhanPrayerTimesModel({
    required this.fajr,
    required this.sunrise,
    required this.dhuhr,
    required this.asr,
    required this.maghrib,
    required this.isha,
    required this.latitude,
    required this.longitude,
    this.altitude = 0,
    required this.date,
    required this.countryCode,
    required this.methodName,
    this.methodId = '',
    this.settingsKey = '',
    required this.ianaTimezone,
    this.source = 'local',
    this.timezoneIsFallback = false,
  });

  factory AladhanPrayerTimesModel.fromPrayerCalculationResult({
    required PrayerCalculationResult result,
    required double latitude,
    required double longitude,
    required String countryCode,
    double altitude = 0,
    String source = 'local',
    DateTime? date,
    String settingsKey = '',
  }) {
    final tzName = result.ianaTimezone;
    final localDate = date ?? TimezoneResolver.nowAt(tzName);
    final fajr = TimezoneResolver.formatHhMm(result.prayerTimes.fajr, tzName);
    // Sunrise is the END of Fajr: floored, never ceiled (see
    // TimezoneResolver.formatHhMm) — except that when Fajr and
    // Sunrise instants are seconds apart (polar summer) the floor
    // can land a minute before the ceiled Fajr; display Sunrise
    // as the Fajr minute then, never before it.
    var sunrise = TimezoneResolver.formatHhMm(
      result.prayerTimes.sunrise,
      tzName,
      floor: true,
    );
    int mins(String t) =>
        int.parse(t.substring(0, 2)) * 60 + int.parse(t.substring(3, 5));
    if (mins(sunrise) < mins(fajr) && mins(fajr) - mins(sunrise) <= 1) {
      sunrise = fajr;
    }
    final dhuhr = TimezoneResolver.formatHhMm(result.prayerTimes.dhuhr, tzName);
    final asr = TimezoneResolver.formatHhMm(result.prayerTimes.asr, tzName);
    final maghrib = TimezoneResolver.formatHhMm(
      result.prayerTimes.maghrib,
      tzName,
    );
    final isha = TimezoneResolver.formatHhMm(result.prayerTimes.isha, tzName);
    // No string-level chronological validation here: the instants
    // were already guard-checked in AdhanPrayerService, and at
    // polar latitudes a legitimate day (Fajr late the previous
    // evening, Maghrib after midnight) can span >= 24 h of wall
    // clock and would be rejected by validateChronological.
    // That check still guards API responses and cached JSON,
    // where no instant-level proof exists.
    return AladhanPrayerTimesModel(
      fajr: fajr,
      sunrise: sunrise,
      dhuhr: dhuhr,
      asr: asr,
      maghrib: maghrib,
      isha: isha,
      latitude: latitude,
      longitude: longitude,
      altitude: altitude,
      date: DateTime.utc(localDate.year, localDate.month, localDate.day),
      countryCode: countryCode.toUpperCase(),
      methodName: result.methodName,
      methodId: result.methodId,
      settingsKey: settingsKey,
      ianaTimezone: tzName,
      source: source,
      timezoneIsFallback: result.timezoneIsFallback,
    );
  }

  factory AladhanPrayerTimesModel.fromApiResponse({
    required double latitude,
    required double longitude,
    required double altitude,
    required DateTime date,
    required String ianaTimezone,
    required String countryCode,
    required String methodName,
    required String source,
    required Map<String, String> timings,
    String methodId = '',
    String settingsKey = '',
  }) {
    // Strict validation: a missing or malformed prayer must reject the
    // whole response, never become a silent '00:00' that gets cached
    // and scheduled.
    String require(String key) {
      final v = _stripTimeString(timings[key]);
      if (!RegExp(r'^([01]\d|2[0-3]):[0-5]\d$').hasMatch(v)) {
        throw FormatException('Invalid or missing $key time: ${timings[key]}');
      }
      return v;
    }

    final fajr = require('Fajr');
    final sunrise = require('Sunrise');
    final dhuhr = require('Dhuhr');
    final asr = require('Asr');
    final maghrib = require('Maghrib');
    final isha = require('Isha');
    validateChronological(
      fajr: fajr,
      sunrise: sunrise,
      dhuhr: dhuhr,
      asr: asr,
      maghrib: maghrib,
      isha: isha,
    );
    return AladhanPrayerTimesModel(
      fajr: fajr,
      sunrise: sunrise,
      dhuhr: dhuhr,
      asr: asr,
      maghrib: maghrib,
      isha: isha,
      latitude: latitude,
      longitude: longitude,
      altitude: altitude,
      date: DateTime.utc(date.year, date.month, date.day),
      countryCode: countryCode.toUpperCase(),
      methodName: methodName,
      methodId: methodId,
      settingsKey: settingsKey,
      ianaTimezone: ianaTimezone,
      source: source,
    );
  }

  /// Clock times must be chronological once post-midnight entries
  /// are unwrapped: at high latitudes Maghrib and/or Isha can fall
  /// after midnight (e.g. Maghrib 00:27, Isha 00:32 in Tromso in
  /// June), so each entry earlier than its predecessor is read as
  /// belonging to the following night. Equal adjacent minutes are
  /// accepted: at polar latitudes two real instants seconds apart
  /// can display as the same HH:mm, and rejecting the day would
  /// leave the user with no times while notifications (instant-
  /// based) schedule fine. The unwrapped sequence must finish
  /// before the next Fajr — anything else (daytime Isha, Asr after
  /// Maghrib, ...) is corrupt.
  static void validateChronological({
    required String fajr,
    required String sunrise,
    required String dhuhr,
    required String asr,
    required String maghrib,
    required String isha,
  }) {
    int mins(String t) =>
        int.parse(t.substring(0, 2)) * 60 + int.parse(t.substring(3, 5));
    final raw = [fajr, sunrise, dhuhr, asr, maghrib, isha].map(mins).toList();
    final unwrapped = <int>[raw.first];
    for (var i = 1; i < raw.length; i++) {
      var v = raw[i];
      // A 1-minute display inversion (floored Sunrise vs ceiled
      // Fajr seconds apart at polar latitudes) is rounding, not
      // corruption: read it as equal instead of unwrapping a day.
      if (v < unwrapped.last &&
          unwrapped.last - v <= 1 &&
          unwrapped.last < 24 * 60) {
        v = unwrapped.last;
      }
      while (v < unwrapped.last) {
        v += 24 * 60;
      }
      unwrapped.add(v);
    }
    // The whole unwrapped day must span less than 24 h (end
    // before the next Fajr). Fajr/Sunrise may legitimately fall
    // late the previous evening at high latitude in summer
    // (23:47/23:52 with Dhuhr 11:45), which unwraps the daytime
    // prayers past 24:00 — span, not absolute position, is the
    // corruption check. Degenerate API polar sets span >24 h and
    // are still rejected.
    if (unwrapped.last - unwrapped.first >= 24 * 60) {
      throw const FormatException('Prayer times are not chronological');
    }
    // Sane per-gap caps: span alone accepted e.g. Maghrib 18:00
    // with Isha 03:59 the following night (a 9h59 gap, span still
    // <24h) — a corrupt set that would schedule a wrong adhan.
    // Caps are set from a latitude/date/method scan of the local
    // calculation up to 78° (Longyearbyen): observed maxima were
    // Fajr->Sunrise 6h54, Sunrise->Dhuhr 11h55, Dhuhr->Asr 6h21,
    // Asr->Maghrib 6h53, Maghrib->Isha 6h37, each cap adds margin
    // (and room for user minute adjustments in cached sets).
    // Beyond ~78° a legitimate set may exceed a cap; rejecting it
    // here is safe — API sets fall back to the local calculation
    // and cached sets are simply recalculated, never shown wrong.
    const maxGapMinutes = <int>[
      7 * 60 + 30, // Fajr -> Sunrise
      12 * 60 + 30, // Sunrise -> Dhuhr (polar morning)
      7 * 60, // Dhuhr -> Asr
      7 * 60 + 30, // Asr -> Maghrib
      7 * 60, // Maghrib -> Isha
    ];
    for (var i = 0; i < maxGapMinutes.length; i++) {
      if (unwrapped[i + 1] - unwrapped[i] > maxGapMinutes[i]) {
        throw const FormatException('Prayer times are not chronological');
      }
    }
  }

  Map<String, dynamic> toJson() => {
    'fajr': fajr,
    'sunrise': sunrise,
    'dhuhr': dhuhr,
    'asr': asr,
    'maghrib': maghrib,
    'isha': isha,
    // Cache only ~100 m precision, like the mosque/background
    // caches: exact coordinates never need to sit in storage.
    'latitude': (latitude * 1000).round() / 1000,
    'longitude': (longitude * 1000).round() / 1000,
    // Altitude is not persisted: sea-level convention, and the
    // exact GPS altitude has no business sitting in the cache.
    'date': date.toIso8601String(),
    'countryCode': countryCode,
    'methodName': methodName,
    'methodId': methodId,
    'settingsKey': settingsKey,
    'ianaTimezone': ianaTimezone,
    'source': source,
    'timezoneIsFallback': timezoneIsFallback,
  };

  factory AladhanPrayerTimesModel.fromJson(Map<String, dynamic> json) {
    String reqTime(String key) {
      final v = json[key];
      if (v is! String || !RegExp(r'^([01]\d|2[0-3]):[0-5]\d$').hasMatch(v)) {
        throw FormatException('Corrupt cached $key: $v');
      }
      return v;
    }

    final fajr = reqTime('fajr');
    final sunrise = reqTime('sunrise');
    final dhuhr = reqTime('dhuhr');
    final asr = reqTime('asr');
    final maghrib = reqTime('maghrib');
    final isha = reqTime('isha');
    // A cached set that is not chronological is corrupt, not usable.
    validateChronological(
      fajr: fajr,
      sunrise: sunrise,
      dhuhr: dhuhr,
      asr: asr,
      maghrib: maghrib,
      isha: isha,
    );
    return AladhanPrayerTimesModel(
      fajr: fajr,
      sunrise: sunrise,
      dhuhr: dhuhr,
      asr: asr,
      maghrib: maghrib,
      isha: isha,
      latitude: _reqNum(json, 'latitude'),
      longitude: _reqNum(json, 'longitude'),
      altitude: json['altitude'] is num
          ? (json['altitude'] as num).toDouble()
          : 0.0,
      date: DateTime.parse(_reqString(json, 'date')).toUtc(),
      countryCode:
          (json['countryCode'] is String ? json['countryCode'] as String : '')
              .toUpperCase(),
      methodName: json['methodName'] is String
          ? json['methodName'] as String
          : '',
      methodId: json['methodId'] is String ? json['methodId'] as String : '',
      settingsKey: json['settingsKey'] is String
          ? json['settingsKey'] as String
          : '',
      ianaTimezone: _reqString(json, 'ianaTimezone'),
      source: json['source'] is String ? json['source'] as String : 'local',
      timezoneIsFallback: json['timezoneIsFallback'] == true,
    );
  }

  static double _reqNum(Map<String, dynamic> json, String key) {
    final v = json[key];
    if (v is! num) throw FormatException('Corrupt cached $key: $v');
    return v.toDouble();
  }

  static String _reqString(Map<String, dynamic> json, String key) {
    final v = json[key];
    if (v is! String || v.isEmpty) {
      throw FormatException('Corrupt cached $key: $v');
    }
    return v;
  }

  static String _stripTimeString(String? raw) {
    if (raw == null) return '';
    return raw.split(' ').first.trim();
  }

  List<PrayerModel> toHousePrayerModels(String? currentPrayer) => [
    PrayerModel(
      name: 'fajr'.tr(),
      time: fajr,
      icon: Icons.wb_twilight,
      isHighlighted: currentPrayer == 'fajr'.tr(),
    ),
    PrayerModel(
      name: 'sunrise'.tr(),
      time: sunrise,
      icon: Icons.wb_sunny,
      isHighlighted: currentPrayer == 'sunrise'.tr(),
    ),
    PrayerModel(
      name: 'dhuhr'.tr(),
      time: dhuhr,
      icon: Icons.wb_sunny,
      isHighlighted: currentPrayer == 'dhuhr'.tr(),
    ),
    PrayerModel(
      name: 'asr'.tr(),
      time: asr,
      icon: Icons.wb_sunny,
      isHighlighted: currentPrayer == 'asr'.tr(),
    ),
    PrayerModel(
      name: 'maghrib'.tr(),
      time: maghrib,
      icon: Icons.wb_twilight,
      isHighlighted: currentPrayer == 'maghrib'.tr(),
    ),
    PrayerModel(
      name: 'isha'.tr(),
      time: isha,
      icon: Icons.nights_stay,
      isHighlighted: currentPrayer == 'isha'.tr(),
    ),
  ];

  @override
  String toString() =>
      'AladhanPrayerTimesModel(fajr: $fajr, dhuhr: $dhuhr, asr: $asr, '
      'maghrib: $maghrib, isha: $isha, method: $methodName, '
      'lat: $latitude, lng: $longitude, tz: $ianaTimezone)';
}
