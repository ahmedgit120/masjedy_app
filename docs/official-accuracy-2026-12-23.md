# Masjedy — official-reference prayer-time accuracy + cold-start proxies (2026-12-23)

Isolated copy `~/workspace/masjedy-tz-finder`. No lib code edited, nothing pushed.
Network worked: Aladhan API reached directly (free, no key).

## Bottom line

- Solar math agrees with Aladhan's official-method implementations to **within 1 minute for 38/42 prayer times** on both tested dates; the only larger gaps are **Dubai Asr +4 / Sunrise −3** and systematic **Dhuhr +2** in Cairo/Kuala Lumpur (preset adjustments, explained below — not solar-math errors).
- Local times run **systematically late (mean ≈ +0.6 min)**: the app rounds display times **up** to the next minute (`TimezoneResolver.formatHhMm`), and several adhan_dart presets add Dhuhr +1 that Aladhan's offsets do not.
- **London and Kuala Lumpur do not use the task-named method by default**: GB auto = Moonsighting Committee (not MWL), MY auto = Singapore preset (no JAKIM preset exists). KL is functionally fine (identical Aladhan timings for methods 11 and 17 on both dates); London differs from MWL by up to 56 min in summer — a method-choice decision for Ahmed, not a bug found here.
- Because the silent API swap accepts differences up to 10 min (`maxApiDifferenceMinutes`), **all** gaps below swap in when the API call succeeds: online the user sees Aladhan times, offline the local times, with jumps up to 6 min (London Dhuhr) / 4 min (Dubai Asr).
- **Not verified:** the authorities' own published timetables (Egyptian Authority, IACAD Dubai, Diyanet, JAKIM e-Solat). Aladhan is the proxy; it labels its Dubai and Turkey methods "(experimental)". Ramadan Umm al-Qura Isha (+120) was not exercised — both dates are outside Ramadan (14 Rajab / 6 Muharram 1448 per API).

## Method

- Local: the app's own path — `AdhanPrayerService.calculatePrayerTimesSync` (default `PrayerSettings`, auto method/madhab/high-latitude) + `formatHhMm` display rounding — run via a generated flutter-test file in `/tmp` (`flutter test --no-pub`), so `lib/` was untouched. London MWL local via explicit `methodId: 'muslimWorldLeague'` override, since auto is Moonsighting.
- API: `GET https://api.aladhan.com/v1/timings/DD-MM-YYYY` with the same query shape the app sends (coords rounded to 3 dp, `method`, `school`, `timezonestring`, `latitudeAdjustmentMethod`; London latitudeAdjustmentMethod=2 OneSeventh per app rule >48°, others 1; Istanbul school=1 Hanafi per app auto, others 0).
- Coordinates are the app's own `cities_data.dart` values: Cairo 30.0444,31.2357 · Makkah 21.3891,39.8579 · Kuwait City 29.3759,47.9774 · Dubai 25.2048,55.2708 · Istanbul 41.0082,28.9784 · London 51.5074,−0.1278 · Kuala Lumpur 3.1390,101.6869.
- Diff = local displayed − API, in minutes. Cell format: `local / API (diff)`.
- Primary fixed date **2026-12-23**; appendix **2026-06-21** (summer/DST/high-latitude check).

## Results — 2026-12-23 (primary)

| City (local preset vs Aladhan method) | Fajr | Sunrise | Dhuhr | Asr | Maghrib | Isha |
|---|---|---|---|---|---|---|
| Cairo (egyptian vs Egyptian m5) | 05:15 / 05:15 (+0) | 06:48 / 06:48 (+0) | 11:56 / 11:54 (+2) | 14:43 / 14:42 (+1) | 17:01 / 17:00 (+1) | 18:24 / 18:24 (+0) |
| Makkah (ummAlQura vs Umm al-Qura m4) | 05:33 / 05:33 (+0) | 06:55 / 06:55 (+0) | 12:20 / 12:20 (+0) | 15:24 / 15:24 (+0) | 17:45 / 17:45 (+0) | 19:15 / 19:15 (+0) |
| Kuwait City (kuwait vs Kuwait m9) | 05:15 / 05:14 (+1) | 06:40 / 06:39 (+1) | 11:48 / 11:47 (+1) | 14:37 / 14:36 (+1) | 16:55 / 16:55 (+0) | 18:18 / 18:18 (+0) |
| Dubai (dubai vs Dubai m16) | 05:39 / 05:38 (+1) | 06:58 / 07:01 (-3) | 12:21 / 12:21 (+0) | 15:19 / 15:15 (+4) | 17:39 / 17:38 (+1) | 18:58 / 18:58 (+0) |
| Istanbul (turkiye vs Diyanet m13) | 06:48 / 06:47 (+1) | 08:20 / 08:19 (+1) | 13:09 / 13:08 (+1) | 16:04 / 16:03 (+1) | 17:47 / 17:47 (+0) | 19:14 / 19:14 (+0) |
| London (muslimWorldLeague vs MWL m3) | 06:01 / 06:00 (+1) | 08:05 / 08:05 (+0) | 12:01 / 12:00 (+1) | 13:39 / 13:38 (+1) | 15:55 / 15:55 (+0) | 17:53 / 17:52 (+1) |
| Kuala Lumpur (singapore vs JAKIM m17) | 05:51 / 05:50 (+1) | 07:14 / 07:14 (+0) | 13:14 / 13:12 (+2) | 16:37 / 16:36 (+1) | 19:11 / 19:10 (+1) | 20:26 / 20:25 (+1) |

18/42 exact, 38/42 within 1 min, max |diff| 4 min, mean +0.60 min; excluding Dubai max |diff| 2 min, mean +0.61 min.

## Results — 2026-06-21 (appendix, summer/DST)

| City (local preset vs Aladhan method) | Fajr | Sunrise | Dhuhr | Asr | Maghrib | Isha |
|---|---|---|---|---|---|---|
| Cairo (egyptian vs Egyptian m5) | 04:09 / 04:08 (+1) | 05:55 / 05:54 (+1) | 12:58 / 12:57 (+1) | 16:33 / 16:32 (+1) | 20:00 / 19:59 (+1) | 21:33 / 21:33 (+0) |
| Makkah (ummAlQura vs Umm al-Qura m4) | 04:12 / 04:11 (+1) | 05:40 / 05:39 (+1) | 12:23 / 12:22 (+1) | 15:43 / 15:42 (+1) | 19:06 / 19:05 (+1) | 20:36 / 20:35 (+1) |
| Kuwait City (kuwait vs Kuwait m9) | 03:14 / 03:13 (+1) | 04:50 / 04:49 (+1) | 11:50 / 11:50 (+0) | 15:24 / 15:24 (+0) | 18:51 / 18:51 (+0) | 20:24 / 20:23 (+1) |
| Dubai (dubai vs Dubai m16) | 03:59 / 03:59 (+0) | 05:27 / 05:29 (-2) | 12:24 / 12:24 (+0) | 15:47 / 15:43 (+4) | 19:15 / 19:15 (+0) | 20:43 / 20:43 (+0) |
| Istanbul (turkiye vs Diyanet m13) | 03:25 / 03:24 (+1) | 05:26 / 05:25 (+1) | 13:11 / 13:11 (+0) | 18:25 / 18:25 (+0) | 20:47 / 20:47 (+0) | 22:39 / 22:38 (+1) |
| London (muslimWorldLeague vs MWL m3) | 03:40 / 03:40 (+0) | 04:44 / 04:43 (+1) | 13:04 / 13:02 (+2) | 17:26 / 17:25 (+1) | 21:22 / 21:22 (+0) | 22:25 / 22:25 (+0) |
| Kuala Lumpur (singapore vs JAKIM m17) | 05:42 / 05:41 (+1) | 07:06 / 07:06 (+0) | 13:17 / 13:15 (+2) | 16:42 / 16:42 (+0) | 19:25 / 19:24 (+1) | 20:40 / 20:40 (+0) |

17/42 exact, 38/42 within 1 min, max |diff| 4 min, mean +0.64 min; excluding Dubai max |diff| 2 min, mean +0.69 min.

## Reading the gaps (root causes, verified in preset source)

adhan_dart 2.0.2 `CalculationMethod.dart` preset adjustments vs Aladhan `meta.offset`:

| Preset | Local preset adjustments | Aladhan offset | Consequence |
|---|---|---|---|
| egyptian / muslimWorldLeague / singapore | Dhuhr +1 | all 0 | Dhuhr diff +1…+2 (with ceil rounding) |
| dubai | Sunrise −3, Dhuhr +3, Asr +3, Maghrib +3 | Dhuhr +3, Maghrib +3 only | **Sunrise −3/−2, Asr +4** |
| turkiye | Sunrise −7, Dhuhr +5, Asr +4, Maghrib +7 | identical | diff ≤1 everywhere |
| moonsightingCommittee | Dhuhr +5, Maghrib +3 | all 0 | London auto Dhuhr +5/+6, Maghrib +3 vs its own API method 15 |
| ummAlQura / kuwait | none | all 0 | diff 0…+1 (ceil rounding only) |

- **Dubai** is the one real local↔API divergence: which side matches IACAD's official timetable is **unknown from this check** (Aladhan method 16 is labelled experimental). Needs an IACAD source before changing either side.
- **London auto (Moonsighting) vs MWL API**: Fajr +24 / Isha −19 (2026-12-23), Fajr −56 / Isha +18 (2026-06-21). Pure method choice. If Ahmed expects MWL for GB, that is a product change in `_countryMethod`, not an accuracy fix.
- **Kuala Lumpur**: Singapore preset (Fajr 20°/Isha 18°) = JAKIM angles; Aladhan methods 11 and 17 returned **identical timings on both dates**. Only the label differs ("Singapore / Malaysia", no JAKIM preset/option).
- Ceil rounding alone explains most +1s: e.g. Cairo Fajr raw 03:14:52Z = 05:14:52 Cairo → displayed 05:15, API 05:15. It never makes a displayed time earlier than the calculated instant — deliberate, but it biases every comparison +0…+1 vs a nearest-minute reference.

## Performance — cold-start proxies (honest limits)

Measured on this shared VM (1.5 CPU) under `flutter test` (JIT), **not** a device cold start and not AOT release. Treat as relative signals only; no phone/emulator cold-start was measured in this piece.

### Asset sizes (bytes on disk, isolated copy)

| Path | Bytes | Notes |
|---|---:|---|
| `assets/` total | 2,758,319 | data 1,742,467 · fonts 969,632 · translations 46,220 · images 0 (only `.gitkeep`) |
| `assets/data/quran_tanzil_uthmani_v1.1.txt` | 1,396,087 | lazy (Mushaf repository), not startup |
| `assets/data/adhkar_opendua_v0.0.5.json` | 317,748 | lazy (Adhkar repository), not startup |
| `assets/fonts/` (4× IBM Plex Sans Arabic) | 969,632 | ~236–247 KB each |
| `android/app/src/main/res/` | 27,057,060 | of which `raw/` audio 20,726,136 (5 full adhans ≈4.06 MB each + calls); splash PNGs next |
| `ios/Runner/` | 3,111,230 | incl. iOS adhan mp3s ≈190 KB each |

Audio and data assets do not decode at startup; they cost install size, not cold start.

### Startup-path timings (host JIT)

`main()` Phase 1a runs in parallel: timezone DB init, EasyLocalization, Hive, preferences, transliteration font (26,296 B base64 in code).

| Proxy | Measured |
|---|---|
| `initializeTimeZones()` (latest_all) | 33 / 67 / 128 ms in 3 fresh processes (84.6 ms in main run) — noisy shared CPU |
| First `TimezoneResolver.resolve()` (timezone_finder) | 88 / 163 / 200 ms first call; steady-state ≈0.002–0.004 ms/call after |
| First local prayer calculation | 14–26 ms (JIT warm-up incl.); steady-state median ≈0.06 ms/call (5×2000, Cairo) |
| Adhkar JSON decode (317,748 B) | 1.73 ms median of 21 — lazy, not startup |
| Quran text split-lines (1,396,087 B) | 1.54 ms median of 21 — lazy, not startup |
| Arabic translation JSON decode (26,093 B) | 0.10 ms median of 51 |
| `flutter test test/prayer_core_test.dart` | 41/41 passed, wall 11.37 s (≈7 s load/compile, ≈1 s tests) |
| This accuracy script's flutter-test run | wall 8.43 s |

Signals worth Ahmed's decision (nothing changed here):

1. The first `timezone_finder` resolve is the largest startup-adjacent cost found, and the home path calls it synchronously (`home_repo.dart:307`) when no zone is passed. Warming it after first frame / off the critical path is the obvious candidate — verify on a real device first, JIT numbers overstate.
2. `timezone/data/latest_all.dart` source is 1,937,436 B vs `latest.dart` 1,131,735 B in the pinned package; whether full historical data is needed is a correctness decision, not just size.
3. Prayer math itself is negligible (≈0.06 ms steady-state); a 30-day notification horizon is ~2 ms of math on this host.

## Script

Runnable copy: `~/workspace/proactivity/masjedy_official_accuracy_2026_12_23.py`
(`python3 ~/workspace/proactivity/masjedy_official_accuracy_2026_12_23.py`, writes JSON to stdout and `/tmp/masjedy-acc/results.json`; generates its flutter-test harness in `/tmp`, edits nothing in the app).

<details><summary>Full script</summary>

```python
#!/usr/bin/env python3
"""Masjedy official-reference accuracy + cold-start proxies. 2026-12-23.

Local times come from the app's own code path
(AdhanPrayerService.calculatePrayerTimesSync + TimezoneResolver.formatHhMm,
which rounds UP to the next minute) run via a generated flutter-test file
in /tmp -- lib/ is never edited. API times come from the free Aladhan API
(https://api.aladhan.com/v1/timings/DD-MM-YYYY), same query shape the app
sends (coords rounded to 3dp, method, school, timezonestring,
latitudeAdjustmentMethod).

Coordinates are the app's own cities_data.dart values.
Output: JSON on stdout (also /tmp/masjedy-acc/results.json).
"""
import json, os, statistics, subprocess, sys, time, urllib.parse, urllib.request

APP = os.path.expanduser("~/workspace/masjedy-tz-finder")
FLUTTER = os.path.expanduser("~/workspace/tools/flutter/bin/flutter")
DATES = ["2026-12-23", "2026-06-21"]  # primary, then summer/DST appendix

# city, country, lat, lng, tz, task_method(api), task_label,
# app_auto_api_method, school(0 shafi/1 hanafi), latAdj, local_override_id|None
CITIES = [
    ("Cairo", "EG", 30.0444, 31.2357, "Africa/Cairo", 5, "Egyptian", 5, 0, 1, None),
    ("Makkah", "SA", 21.3891, 39.8579, "Asia/Riyadh", 4, "Umm al-Qura", 4, 0, 1, None),
    ("Kuwait City", "KW", 29.3759, 47.9774, "Asia/Kuwait", 9, "Kuwait", 9, 0, 1, None),
    ("Dubai", "AE", 25.2048, 55.2708, "Asia/Dubai", 16, "Dubai", 16, 0, 1, None),
    ("Istanbul", "TR", 41.0082, 28.9784, "Europe/Istanbul", 13, "Diyanet", 13, 1, 1, None),
    # App auto for GB is Moonsighting (15), not MWL (3); local MWL via override.
    ("London", "GB", 51.5074, -0.1278, "Europe/London", 3, "MWL", 15, 0, 2, "muslimWorldLeague"),
    # App auto for MY is Singapore preset (11); no JAKIM preset exists locally.
    # Aladhan JAKIM (17) and Singapore (11) both publish Fajr 20 / Isha 18.
    ("Kuala Lumpur", "MY", 3.1390, 101.6869, "Asia/Kuala_Lumpur", 17, "JAKIM", 11, 0, 1, None),
]
PRAYERS = ["Fajr", "Sunrise", "Dhuhr", "Asr", "Maghrib", "Isha"]

DART = r"""
import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:mosques_app/core/services/adhan_prayer_service.dart';
import 'package:mosques_app/core/services/prayer_settings_service.dart';
import 'package:mosques_app/core/utils/timezone_resolver.dart';

void main() {
  test('accuracy + proxies', () {
    final swTz = Stopwatch()..start();
    TimezoneResolver.ensureTzDataInitialized();
    swTz.stop();
    final out = <String, dynamic>{'tz_init_ms': swTz.elapsedMicroseconds / 1000.0};

    final cities = jsonDecode(File('/tmp/masjedy-acc/cities.json').readAsStringSync()) as List;
    final rows = <dynamic>[];
    for (final c in cities) {
      for (final d in (c['dates'] as List)) {
        final p = (d as String).split('-').map(int.parse).toList();
        for (final variant in ['auto', 'override']) {
          if (variant == 'override' && c['override'] == null) continue;
          final settings = variant == 'override'
              ? PrayerSettings(methodId: c['override'] as String)
              : const PrayerSettings();
          final r = AdhanPrayerService.calculatePrayerTimesSync(
            latitude: (c['lat'] as num).toDouble(),
            longitude: (c['lng'] as num).toDouble(),
            countryCode: c['cc'] as String,
            ianaTimezone: c['tz'] as String,
            date: DateTime.utc(p[0], p[1], p[2]),
            settings: settings,
          );
          final t = r.prayerTimes;
          final instants = [t.fajr, t.sunrise, t.dhuhr, t.asr, t.maghrib, t.isha];
          rows.add({
            'city': c['city'], 'date': d, 'variant': variant,
            'methodId': r.methodId, 'methodName': r.methodName,
            'display': [for (final i in instants) TimezoneResolver.formatHhMm(i, r.ianaTimezone)],
            'utc': [for (final i in instants) i.toUtc().toIso8601String()],
          });
        }
      }
    }
    out['local'] = rows;

    // Proxy: one local calculation (Cairo auto), median of 5 x 2000.
    final calcMs = <double>[];
    for (var rep = 0; rep < 5; rep++) {
      final sw = Stopwatch()..start();
      for (var i = 0; i < 2000; i++) {
        AdhanPrayerService.calculatePrayerTimesSync(
          latitude: 30.0444, longitude: 31.2357, countryCode: 'EG',
          ianaTimezone: 'Africa/Cairo', date: DateTime.utc(2026, 12, 23));
      }
      sw.stop();
      calcMs.add(sw.elapsedMicroseconds / 1000.0 / 2000);
    }
    out['calc_ms_per_call'] = calcMs;

    // Proxy: coordinate -> IANA zone (timezone_finder), median of 5 x 200.
    final tzMs = <double>[];
    for (var rep = 0; rep < 5; rep++) {
      final sw = Stopwatch()..start();
      for (var i = 0; i < 200; i++) {
        TimezoneResolver.resolve(latitude: 30.0444, longitude: 31.2357);
      }
      sw.stop();
      tzMs.add(sw.elapsedMicroseconds / 1000.0 / 200);
    }
    out['tz_resolve_ms_per_call'] = tzMs;

    // Proxy: decode of bundled data assets (lazy-loaded in app, NOT startup).
    double bench(void Function() f, int reps) {
      final vals = <double>[];
      for (var r = 0; r < reps; r++) {
        final sw = Stopwatch()..start(); f(); sw.stop();
        vals.add(sw.elapsedMicroseconds / 1000.0);
      }
      vals.sort();
      return vals[vals.length ~/ 2];
    }
    final adhkar = File('assets/data/adhkar_opendua_v0.0.5.json').readAsStringSync();
    out['adhkar_json_decode_ms_median'] = bench(() => jsonDecode(adhkar), 21);
    final quran = File('assets/data/quran_tanzil_uthmani_v1.1.txt').readAsStringSync();
    out['quran_split_lines_ms_median'] =
        bench(() => quran.split('\n').where((l) => l.trim().isNotEmpty).length, 21);
    final ar = File('assets/translations/ar.json').readAsStringSync();
    out['ar_translation_json_decode_ms_median'] = bench(() => jsonDecode(ar), 51);

    print('RESULT_JSON:${jsonEncode(out)}');
  });
}
"""


def api(date, lat, lng, method, school, tz, lat_adj):
    y, m, d = date.split("-")
    q = urllib.parse.urlencode({
        "latitude": round(lat, 3), "longitude": round(lng, 3),
        "method": method, "school": school, "timezonestring": tz,
        "latitudeAdjustmentMethod": lat_adj,
    })
    url = f"https://api.aladhan.com/v1/timings/{d}-{m}-{y}?{q}"
    t0 = time.time()
    with urllib.request.urlopen(url, timeout=30) as r:
        payload = json.loads(r.read())
    meta = payload["data"]["meta"]
    return {
        "url": url, "http_seconds": round(time.time() - t0, 3),
        "timings": {p: payload["data"]["timings"][p] for p in PRAYERS},
        "meta_method": meta.get("method"), "meta_tz": meta.get("timezone"),
        "meta_school": meta.get("school"), "meta_offset": meta.get("offset"),
        "meta_lat_adj": meta.get("latitudeAdjustmentMethod"),
        "hijri": payload["data"]["date"]["hijri"]["date"],
    }


def mins(hhmm):
    h, m = hhmm.split(":")
    return int(h) * 60 + int(m)


def diff(local, api_t):
    d = mins(local) - mins(api_t)
    return d - 1440 if d > 720 else d + 1440 if d < -720 else d


def main():
    os.makedirs("/tmp/masjedy-acc", exist_ok=True)
    cities_json = [{"city": c[0], "cc": c[1], "lat": c[2], "lng": c[3],
                    "tz": c[4], "override": c[10], "dates": DATES} for c in CITIES]
    open("/tmp/masjedy-acc/cities.json", "w").write(json.dumps(cities_json))
    open("/tmp/masjedy-acc/accuracy_test.dart", "w").write(DART)
    t0 = time.time()
    proc = subprocess.run(
        [FLUTTER, "test", "--no-pub", "/tmp/masjedy-acc/accuracy_test.dart"],
        cwd=APP, capture_output=True, text=True, timeout=600)
    flutter_wall = time.time() - t0
    line = [l for l in proc.stdout.splitlines() if "RESULT_JSON:" in l]
    if proc.returncode != 0 or not line:
        print(proc.stdout[-3000:], proc.stderr[-3000:], file=sys.stderr)
        sys.exit(1)
    local = json.loads(line[0].split("RESULT_JSON:", 1)[1])
    local["flutter_test_wall_seconds"] = round(flutter_wall, 2)

    results = {"dates": DATES, "proxies": {k: v for k, v in local.items() if k != "local"},
               "cities": []}
    for (city, cc, lat, lng, tz, task_m, label, auto_m, school, lat_adj, override) in CITIES:
        entry = {"city": city, "cc": cc, "lat": lat, "lng": lng, "tz": tz,
                 "task_method": task_m, "task_label": label,
                 "app_auto_api_method": auto_m, "school": school,
                 "lat_adj": lat_adj, "by_date": {}}
        for date in DATES:
            rows = {r["variant"]: r for r in local["local"]
                    if r["city"] == city and r["date"] == date}
            apis = {"task": api(date, lat, lng, task_m, school, tz, lat_adj)}
            if auto_m != task_m:
                apis["app_auto"] = api(date, lat, lng, auto_m, school, tz, lat_adj)
            # Headline comparison: task-method local if a preset exists
            # (London MWL override), else app-auto local, vs task-method API.
            headline_variant = "override" if override else "auto"
            entry["by_date"][date] = {
                "local": rows, "api": apis, "headline_variant": headline_variant,
                "diff_headline": [diff(rows[headline_variant]["display"][i],
                                       apis["task"]["timings"][PRAYERS[i]])
                                  for i in range(6)],
                "diff_auto_vs_auto_api": (
                    [diff(rows["auto"]["display"][i],
                          apis["app_auto"]["timings"][PRAYERS[i]]) for i in range(6)]
                    if "app_auto" in apis else None),
            }
            time.sleep(0.3)  # be polite to the free API
        results["cities"].append(entry)

    # Asset sizes (bytes on disk in the isolated copy).
    def tree(p):
        total, files = 0, []
        for root, _, names in os.walk(os.path.join(APP, p)):
            for n in names:
                s = os.path.getsize(os.path.join(root, n))
                total += s
                files.append((s, os.path.relpath(os.path.join(root, n), APP)))
        return total, sorted(files, reverse=True)
    results["assets"] = {}
    for p in ["assets", "assets/data", "assets/fonts", "assets/translations",
              "android/app/src/main/res", "ios/Runner"]:
        total, files = tree(p)
        results["assets"][p] = {"bytes": total, "top": files[:8]}

    open("/tmp/masjedy-acc/results.json", "w").write(json.dumps(results, indent=1))
    print(json.dumps(results, indent=1))


if __name__ == "__main__":
    main()
```

</details>
