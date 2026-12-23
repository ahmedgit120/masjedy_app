# timezone_finder adoption — implementation report (isolated branch copy)

Branch represented: `feature/timezone-finder`. Base: local 552-test
fix state on `feature/hijri-calendar` (`c51aad29`) + unpushed fixes,
as copied from `~/workspace/masjedy-fix/` (production, read-only,
untouched) into `~/workspace/masjedy-tz-finder/`. No merge, no push,
no deploy. Ahmed decides after pipeline review + screenshots.

## Dependencies (pubspec.yaml / pubspec.lock)
- `environment.sdk: ^3.8.0 -> ^3.10.0` (toolchain Dart 3.10.4 /
  Flutter 3.38.5; lockfile already required Dart >=3.10.3).
- Removed `lat_lng_to_timezone: ^0.2.0`.
- Added exact pins `timezone_finder: 1.0.2`
  (sha256 76fa3918…e4198, matches evaluated archive) and
  `timezone: 0.11.2` (tzdb 2026e; was ^0.9.4).
- `flutter_local_notifications: ^18.0.1 -> ^21.0.0` (locked 21.0.0;
  FLN 18 pins timezone <0.11 so resolution otherwise fails).
  Migration contained in `notification_service.dart`: named params
  for initialize/settings, zonedSchedule (id/title/body/
  scheduledDate/notificationDetails), cancel(id:),
  deleteNotificationChannel(channelId:); removed
  `uiLocalNotificationDateInterpretation` (both call sites).
- Lock deltas (complete): FLN 18.0.1->21.0.0,
  flutter_local_notifications_linux 5.0.0->8.0.0,
  flutter_local_notifications_platform_interface 8.0.0->11.0.0,
  + flutter_local_notifications_windows 3.0.0 (new transitive),
  timezone 0.9.4->0.11.2, + timezone_finder 1.0.2,
  - lat_lng_to_timezone 0.2.0. Nothing else changed.
  No `dependency_overrides`. No `boundaries.bin` asset (assets
  unchanged: images + translations). Single wrapper import of
  `package:timezone_finder` (timezone_resolver.dart); no
  `browser.dart` anywhere.

### `flutter pub outdated` summary (run 2026-12-22, exit 0)
Snapshot only (pub.dev state at run time; nothing upgraded in
this round). Outdated rows: 16 direct, 1 dev, 62 transitive,
4 transitive-dev; pub reports 23 dependencies constrained to
versions older than a resolvable version. `timezone 0.11.2` and
`timezone_finder 1.0.2` do NOT appear in the output, i.e. the
exact pins are the latest available at run time.
`flutter_local_notifications` current 21.0.0, resolvable 22.3.3,
latest 23.2.0 — staying on ^21.0.0 in this adoption (the version
that unblocks timezone 0.11); a 22/23 bump is separate work.
Direct dependencies listed (current -> resolvable / latest):
cached_network_image 3.4.1 -> 3.4.1 / 4.1.2; equatable 2.1.0 ->
3.0.0 / 3.0.0; flutter_bloc 9.1.2 -> 9.1.2 / 9.1.4;
flutter_cache_manager 3.5.0 -> 3.5.0 / 3.6.0;
flutter_local_notifications 21.0.0 -> 22.3.3 / 23.2.0;
flutter_timezone 4.1.1 -> 5.1.1 / 5.1.1; geocoding 4.0.0 ->
5.0.1 / 5.1.0; geolocator 14.0.2 -> 14.1.2 / 14.2.0;
package_info_plus 9.0.1 -> 10.2.2 / 10.2.2; path_provider
2.1.6 -> 2.1.6 / 2.1.7; pdf 3.11.3 -> 3.12.0 / 3.14.0;
share_plus 11.1.0 -> 13.3.1 / 13.3.1; shared_preferences
2.5.5 -> 2.5.5 / 2.5.6; skeletonizer 2.1.3 -> 3.0.0 / 3.0.0;
url_launcher 6.3.2 -> 6.3.2 / 6.3.3; workmanager 0.9.3 ->
0.10.10 / 0.10.10. Dev: flutter_native_splash 2.4.7 -> 2.4.7 /
2.4.8. Transitive rows are mostly the FLN/geocoding/geolocator/
share_plus/workmanager sub-packages trailing their parents.

## Resolver
`TimezoneResolver.resolve({latitude, longitude, previousCachedZone,
isManual, manualZone})` returns typed `TimezoneResolution`
(resolved vs fallback+reason ocean/invalidCoordinates/tzDataError/
unknownZone, plus source). `fromCoordinates` remains as a
display-only convenience. Named lat/lng wrapper around the finder's
(longitude, latitude) order. Chain: carve-outs -> finder validated
via `tz.getLocation` (latest_all) -> previous cached -> device
(skipped for manual) -> manual -> Etc/UTC. Invalid/NaN/infinite/
out-of-range/0,0 validated before finder; ArgumentError/StateError/
other finder errors caught, never reach callers, logged only as
fixed category `tz_fallback_<reason>` (no raw error/coordinate/zone).
Ocean null is a normal flagged fallback. Uninitialised tzdata is
a flagged `tzDataError` fallback (no finder zone is trusted
unvalidated); `cacheLastLocation` initialises tzdata itself so a
direct caller is not mistaken for an unresolvable place.
Fallback never writes `cached_iana_timezone`, never invalidates the
prayer cache, never reschedules/cancels notifications: enforced in
background reschedule (returns without scheduling),
PrayerCacheService.savePrayerTimes, home repo (both cache paths
guarded with `!timezoneIsFallback`; no cache save, no API
verification — `_maybeVerifySilently` and `apiCorrectionFor` also
refuse fallback models), home cubit (no schedule/cache-location/
cache-zone), onboarding manual save (aborts retryably instead of
persisting a wrong/device zone). Zone names are no longer
displayed in calendar UI/share (clock setting, not a label).

### Fixer round (re-review + security findings)
Correction to the first version of this report: it overclaimed
`cacheLastLocation` under fallback. It did NOT write the stored
zone or invalidate the prayer cache, but it DID write
coordinates/savedAt/mode, clear manual city names (GPS mode) and
write `stale=false`. Now `cacheLastLocation` writes NOTHING under
fallback — previous place, names, stale flag and horizon stay
exactly as they were until a real resolution.
Manual cities never inherit the global stored zone: home,
calendar and background pass only
`TimezoneResolver.anchoredPreviousCachedZone(...)` (stored
location itself manual and within 1 km of the requested city).
Manual resolution failure with no anchored zone is an error
(home returns a failure; calendar gates with
`CalendarLocationGate.timezoneUnresolved` and no snapshot) —
never the city name paired with an unrelated/UTC zone. An
anchored manual fallback (or GPS/ocean fallback) stays flagged:
calendar month/day times carry a clear approximate-times banner,
the city label is suppressed, and share image/PDF is blocked
(buttons disabled; share entry points also guard), so fallback
times are never silently exported as the place's own. Screenshot:
`~/workspace/your_files/masjedy-calendar-timezone-fallback.png`.
`_settlementCarveOut` renamed `_retainedOverride` (it also held
the Benzu box and West Bank polygon) and its stale
"root fix pending" comment corrected.
UTC canonicalized to Etc/UTC (timezone 0.11) in resolver/service/
cache comparisons; stored `UTC` still validates.

### Overrides: removed vs retained (Ahmed's preliminary decision: retain)
Removed after finder tests proved redundant: Algiers coast strip,
Spain south coast, Ceuta/Melilla/Gibraltar boxes, Chatham box,
Faroe box. Retained: the 9 West Bank settlement carve-outs
(Ariel, Alfei Menashe, Kiryat Arba, Givat Zeev, Beit El,
Ma'ale Adumim, Beitar Illit, Modi'in Illit, Efrat -> Asia/Jerusalem)
checked before finder.
ALSO RETAINED, contrary to the "only 9" goal, because pinned tests
proved finder alone is not redundant there (removing would remove
working tested behaviour): the West Bank armistice-line polygon
(finder alone assigns Bardala, Baqa ash-Sharqiyya, Deir Ballut,
Budrus, Husan, Anata, Kharbatha to Asia/Jerusalem instead of
Asia/Hebron) and the Benzu box (finder: Africa/Casablanca instead
of Africa/Ceuta). Ahmed's preliminary decision (2026-12-22) is
to RETAIN the polygon + Benzu box as a justified deviation over
the dataset boundary there, rather than adapting those pinned
expectations to the dataset. The retained boundaries are now
pinned at tested points/segments in
test/timezone_retained_boundaries_test.dart (see Tests below).
Honest geometry: every box is a rectangle that deliberately
SWALLOWS its whole area — corners/edges and neighbouring
ground inside the rectangle included (Benzu ~3.3 x 3.6 km:
sea NW, Moroccan-side ground NE/SE; settlement boxes
~1.5-3 km/side). No box "hugs" its place, and no claim is made
that every neighbouring town keeps the surrounding zone; only
tested outside points/named towns are pinned. Coverage: Benzu
centre/all corners/edges -> Africa/Ceuta retainedOverride,
0.001° outside all 8 directions -> Africa/Casablanca finder,
real Ceuta via finder, Fnideq/Tetouan Casablanca; each of the
9 settlement boxes centre/all four corners (NW/NE/SW/SE)/
edges -> Asia/Jerusalem retainedOverride and 0.002° outside
every side AND diagonal verified point-by-point (all 72
outside points resolve Asia/Hebron via the retained polygon —
verified, not assumed; the bounding assertion is that none
stays Asia/Jerusalem); 17 West Bank named-town inside/outside
pairs (often far apart — they prove the towns' sides, not the
line's location); PLUS 24 epsilon transects (0.0015°, ~165 m)
straddling representative segment midpoints and vertices on
the north/east/south/west sides and the Jerusalem notch,
probed before pinning — inside Asia/Hebron retainedOverride,
outside via the finder (on the north/Dead-Sea/south-west/
notch-north/notch-west segments the finder also assigns
Asia/Hebron just outside, so there the source change is the
pin and no zone change is claimed). Between transects the
~35-vertex polygon remains an approximation within roughly
1-3 km of the line; nothing here pins every boundary point.
Also real
offset differences (Hebron vs Jerusalem 60 min in the DST
mismatch windows 2027-03-26 / 2027-10-30; Ceuta vs Casablanca
60 min winter / 120 min summer after Sep 2026). The settlement
box table is copied into the test with an explicit sync/drift
comment: resizing a box in the resolver without updating the
test (or vice versa) fails loudly by design.

## Accuracy (in-repo, test/timezone_finder_test.dart)
Fixtures ported from the evaluation ground-truth sets.
Before (evaluation): hard 100/100 current, extended 389/411 current
vs 404/411 finder alone. After (this implementation): hard 100/100,
extended 407/411 within acceptable sets (retained polygon recovers
3 disputed cases; remaining 4 misses are the documented name-only,
offset-identical Currie/Hobart, Yellowknife/Edmonton,
Choibalsan/Ulaanbaatar, Jan Mayen/Oslo). All 175 manual cities (exact count asserted)
resolve non-fallback. `boundaryDataVersion == '2026f'` pinned.

## A8 behaviour preservation (correction round, 2026-12-22)
Method: every evaluation case (100 hard + 411 extended = 511)
run through OLD logic (lat_lng_to_timezone + all former
overrides, as reproduced in the evaluation's current_logic) vs
NEW logic (this copy: finder + retained settlement carve-outs +
West Bank polygon + Benzu box, retained per Ahmed's
preliminary decision above). Result: 475/511 rows unchanged zone; 36 changed rows
= 32 unique places (4 coordinates appear in two sets: Nuuk,
Ciudad Juarez, Galapagos, Easter Island). Minute impact =
new UTC offset minus old UTC offset, sampled at noon UTC on the
1st/15th monthly 2025-2027 (72 samples; the evaluation
offset_check printed a /144 denominator in error — its loop is
72). Displayed/notified wall-clock times shift by that delta;
the prayer instant for a fixed date/coordinates does not move,
the zone sets the wall clock and the today boundary.

### Changed zone with minute impact (10 unique)
| Place | Old -> New | Impact (min) | Differing samples |
|---|---|---|---|
| Fernando de Noronha (Noronha BR) | Africa/Conakry -> America/Noronha | -120 always | 72/72 |
| Easter Island CL | America/Santiago -> Pacific/Easter | -120 always | 72/72 |
| Aksai Chin (remote, disputed) | Asia/Shanghai -> Asia/Urumqi | -120 always | 72/72 |
| Danmarkshavn GL | America/Godthab -> America/Danmarkshavn | +60 to +120 | 72/72 |
| Ciudad Juarez MX | America/Ojinaga -> America/Ciudad_Juarez | -60 always | 72/72 |
| Jan Mayen | Atlantic/Faroe -> Europe/Oslo | +60 always | 72/72 |
| Hopi Kykotsmovi US | America/Denver -> America/Phoenix | -60 in DST season, else 0 | 47/72 |
| Bir Tawil (unclaimed) | Africa/Khartoum -> Africa/Cairo | +60 in Cairo DST, else 0 | 36/72 |
| Cocos Keeling | Asia/Jakarta -> Indian/Cocos | -30 always | 72/72 |
| Rafah EG side | Asia/Gaza -> Africa/Cairo | -60 only in brief Gaza/Cairo DST-mismatch windows, else 0 | 5/72 |

### Changed zone name only, 0 min at every sample (15 unique)
Hong Kong Asia/Shanghai->Asia/Hong_Kong; Kyiv, Donetsk and
Luhansk Europe/Kiev->Europe/Kyiv; Nuuk
America/Godthab->America/Nuuk; Currie
Australia/Currie->Australia/Hobart; Swift Current
America/Regina->America/Swift_Current; Dawson
America/Whitehorse->America/Dawson; Yellowknife
America/Yellowknife->America/Edmonton; Resolute
America/Rankin_Inlet->America/Resolute; Galapagos
America/Costa_Rica->Pacific/Galapagos; Choibalsan
Asia/Choibalsan->Asia/Ulaanbaatar; Llivia
Europe/Paris->Europe/Madrid; Vatican Europe/Rome->Europe/Vatican;
Maseru Africa/Johannesburg->Africa/Maseru. (Currie/Yellowknife/
Choibalsan are the documented finder name-only misses; the rest
are name corrections/renames. All 0 min in 2025-2027 samples.)

### Invented ocean zone removed -> flagged fallback (7 unique)
Mid-Atlantic Africa/Conakry, Mid-Pacific Pacific/Kiritimati,
Indian Ocean centre Australia/Perth, Southern Ocean
Antarctica/Macquarie, Arctic near pole Europe/Oslo, offshore
Gaza Asia/Gaza, English Channel mid Europe/Paris -> all now
null/ocean fallback (flagged, nothing persisted, no cache/
notification write). Minute impact n/a: there is no place zone.

### Explicitly UNCHANGED (incl. former override areas)
Algiers Africa/Algiers -> Africa/Algiers, 0 min (the old coast
strip already corrected the raw library's Europe/Madrid; only a
stored pre-fix Europe/Madrid zone would shift on upgrade:
-60 min in summer, 0 in winter). Likewise unchanged: Oran,
Ceuta, Melilla, Benzu (Africa/Ceuta), Gibraltar
(Europe/Gibraltar), Chatham (Pacific/Chatham), Faroe/Torshavn
(Atlantic/Faroe), Hebron/Ramallah/Bardala (Asia/Hebron), Ariel
(Asia/Jerusalem), south-Spain coast (Europe/Madrid).

### Unchanged-zone byte-identical sample evidence
24 unchanged-zone cities (Algiers, Oran, Ceuta, Melilla,
Gibraltar, Chatham, Faroe Torshavn, Hebron, Ramallah,
Jerusalem, Cairo, Riyadh, Dubai, Madrid, Malaga, Tangier,
Tunis, Amman, Gaza, Auckland, Faro, Benzu, Ariel settlement,
Bardala — old zone == new zone asserted per city) x 12 dates
(15th of each month 2026) x 6 prayer times, rendered
`city|zone|date|HH:mm x6` via calculatePrayerTimesSync +
formatHhMm, same default method both sides. BEFORE used the
old tzdb bytes (timezone 0.9.4 latest_all.tzf loaded into the
database), AFTER the new tzdb (timezone 0.11.2 latest_all), so
this also covers the tzdb upgrade, not just the resolver swap.
285/288 rows are byte-identical: SHA-256 of those 285 rows is
48c04fc5b5957f0253464faa7c42d5a5165c06c97f86c7d5908b734c4d5cdbca
on BOTH sides. Example identical rows (2026-07-15):
`Algiers|Africa/Algiers|2026-07-15|03:54 05:41 12:55 16:45 20:07 21:47`,
`Ceuta|Africa/Ceuta|2026-07-15|05:32 07:17 14:29 18:17 21:39 23:17`,
`Chatham|Pacific/Chatham|2026-07-15|06:19 08:01 12:39 14:56 17:14 18:51`.
The 3 differing rows are Tangier 2026-10/11/12-15, all -60 min
(e.g. Oct: before `06:05 07:30 13:11 16:20 18:48 20:08`, after
`05:05 06:30 12:11 15:20 17:48 19:08`). Cause is the tzdb
upgrade, not the resolver: timezone 0.11.2's Africa/Casablanca
data transitions +01 -> +00 at 2026-09-20T01:00:00Z and stays
+00 in the bundled data, where 0.9.4 kept +01. Full-sample
hashes therefore differ (before fd8e06e1..., after 17bdef3b...,
both 19,764 bytes). Per Ahmed's preliminary decision
(2026-12-22) this is compatible with Morocco's new decree on
legal time: the -60 wall-clock shift from 2026-09-20 is the
intended behaviour, NOT a prediction-horizon error, and must
not be "corrected" with a +01 override or a tzdb pin-back.
Pinned in test/morocco_casablanca_transition_test.dart:
minute before/at/after the September transition instant, the
repeated 01:xx wall hour, the 2026 Ramadan pair the earlier
version of that file wrongly denied (+01 -> +00 at
2026-02-15T02:00:00Z, back to +01 at 2026-03-22T02:00:00Z,
+00 through Ramadan-season March), a daily-noon scan
2026-01-01..2027-12-31 finding exactly those three
transitions and +00 every day of 2027 (bundled-data pin),
planNotifications across the Sep-2026 and Feb-2026 transition
nights (unique IDs, 25 h same-wall Fajr gap, pre-alert -15
absolute minutes), Tangier prayer instants unchanged with
wall readings exactly -60 vs a +01 reading, Africa/El_Aaiun
identical transitions (including the Ramadan pair),
Africa/Ceuta + Benzu unaffected (EU offsets). Warning: if a later Moroccan decree or tzdb release
changes Morocco's rules again, bump the `timezone` package and
update those pins deliberately — never hand-roll an offset.
Wider tzdb-only scan: of the 272 unique unchanged zones, 2026
monthly (15th, noon UTC) offsets old-vs-new tzdb differ in only
7 zones: Africa/Casablanca and Africa/El_Aaiun -60 Oct-Dec;
America/Asuncion +60 Apr-Sep; America/Vancouver,
America/Edmonton, America/Winnipeg, America/Inuvik +60
Nov-Dec. The other 265 zones are offset-identical at every
2026 monthly sample.

## Attribution
Explicit licenses surface (`licenses_screen.dart`, reached only
from About — Settings -> About -> Open Source Licenses, kept off
the main More list at Ahmed's request 2026-12-22): verbatim ODbL attribution — since 2026-12-22 including
the Timezone Boundary Builder URL in parentheses inside the
visible text itself, exactly as LICENSE-DATA's "Required
attribution" demands (it was previously present only as the
tappable button + LicenseRegistry entry) — Arabic/English note,
tappable
OpenStreetMap / ODbL / Timezone Boundary Builder links. (The
button to the full `showLicensePage` is commented out in the
screen at Ahmed's request; MIT/ODbL entries are still registered
in LicenseRegistry.) `LicenseRegistry` entries registered
explicitly for ODbL data + MIT code (LICENSE-DATA is not
auto-collected). Registry entry in `docs/content-licenses.md`.
Screenshots (in `~/workspace/your_files/`):
`masjedy-licenses-tz-finder-ar.png` (phone),
`masjedy-licenses-tz-finder-ar-small.png`,
`masjedy-licenses-tz-finder-ar-tablet.png`,
`masjedy-licenses-tz-finder-en.png` (small),
`masjedy-licenses-tz-finder-en-phone.png`,
`masjedy-licenses-tz-finder-en-tablet.png` — one screenshot test
file per size/locale because the EasyLocalization harness only
settles reliably for the first pumped tree per file. All six
were re-captured after the URL was added to the visible text
and visually inspected (URL wraps cleanly at phone/small/tablet
in AR and EN, no clipping/overflow). Wording is Ahmed's to
approve. Overpass/Wikimedia attribution remains deferred
(not silently closed). The attribution text is pinned by an
independent literal in test/timezone_finder_test.dart (full
text including the TZBB URL, compared against the constant
and the LicenseRegistry entry — not merely against the
constant itself). Tapping a source link now has visible
feedback on failure: openLicenseLink returns false instead of
throwing/silently doing nothing (canLaunch false, launch
false, or launcher exception), and the screen shows a
localized SnackBar (open_link_error, AR/EN); covered by
test/licenses_link_test.dart (unit + widget).

### ODbL share-alike and the retained overrides — OPEN legal decision
Not a legal conclusion; Ahmed (with counsel if he wants) must
decide before production. Facts: the boundary data is ODbL;
the app adds hand-drawn overrides on top (9 settlement boxes,
West Bank polygon, Benzu box) that deliberately deviate from
the dataset boundary in those places, and the overrides are
transparent — they live in lib/core/utils/timezone_resolver.dart
and are listed in this document and the tests, not hidden.
Open questions: (1) does combining the overrides with the
ODbL boundary data create a derivative database that ODbL
share-alike would require offering under ODbL, or are the
overrides a separate/collective work? (2) what exactly must
accompany a shared Produced Work (e.g. exported prayer-time
output) — ODbL Produced Work terms are generally read as
allowing use/sharing without share-alike but WITH an
attribution notice; sharing a Produced Work with no
attribution at all is not assumed to be permitted here.
Safe option, recommended for Ahmed to consider: offer the
overrides themselves under ODbL v1.0 alongside the existing
attribution, which satisfies share-alike under either reading
for the override layer without conceding anything about the
rest of the app. Until Ahmed decides, this stays an explicit
pre-production gate; nothing in the app or docs claims the
question is settled.

## Tests
Baseline re-confirmed actually before this round's changes
(2026-12-22, isolated tree): `flutter analyze` clean,
`flutter test` 589/589 passed.
After that round: `flutter analyze` clean ("No issues found"),
`flutter test` full suite 642/642 passed, no flake observed in
the final run (screenshot_mosque_list passed inside the full
run). Caveat on every "no test deleted" statement in this
document: this isolated tree has NO git repository, so no
git diff can prove it; the claim rests only on test-file/test
counts compared across rounds and on the edits being additive
to existing test files. Treat it as count-based evidence, not
version-control proof. Delta file-by-file (+53):
- test/timezone_retained_boundaries_test.dart: +32 (above).
- test/morocco_casablanca_transition_test.dart: +7 (above).
- test/notification_schedule_fake_plugin_test.dart: +14
  (fake-plugin scheduling, below).
Re-review fixer round (2026-12-22, this update): baseline
642/642 analyze clean (neutrally confirmed); after the fixes
`flutter analyze` clean ("No issues found") and `flutter test`
full suite 683/683 passed (+41, same no-git caveat — counts
compared, no version-control proof available in this tree):
- test/timezone_retained_boundaries_test.dart: +24 epsilon
  transects (settlement NE/SW corners + diagonal outsides are
  assertions inside the existing 9 box tests).
- test/morocco_casablanca_transition_test.dart: +4 (Ramadan
  pair, daily-noon scan, planNotifications Sep + Feb nights).
- test/notification_schedule_fake_plugin_test.dart: +3
  (empty-plan/no-signatures guard, inexact->exact upgrade,
  policy bounds).
- test/notification_horizon_test.dart: +3 (sanitizer labelled
  coordinates, zone/country, notifSchedule log line).
- test/timezone_finder_test.dart: +1 (attribution literal).
- test/licenses_link_test.dart: +6 new file (link failure
  feedback unit + widget; screenshot
  ~/workspace/your_files/masjedy-licenses-link-error.png).
Earlier history: 552 existing (none deleted, same no-git
caveat) +16
timezone_finder_test +1 English licenses screenshot; fixer
round +14 timezone_fallback_regressions_test +2
timezone_uninitialised_test +4 licenses size/locale screenshot
tests = 589. Adaptations only: test tzdata imports
latest -> latest_all; calendar widget expectation
zone-not-displayed + 3 month goldens regenerated for that UI
change; licenses screenshot test walks More -> attribution ->
LicensePage.

### Fake-plugin notification scheduling coverage
test/notification_schedule_fake_plugin_test.dart drives the real
NotificationService.schedulePrayerNotifications /
cancelAllPrayerNotifications through the existing method-channel
mock pattern (Android FLN implementation registered, channel
`dexterous.com/flutter/local_notifications` intercepted). The
fake keeps pending id -> zonedSchedule arguments plus an ordered
call log (initialize / create+delete channel /
pendingNotificationRequests / zonedSchedule / cancel). Covered:
init ordering (initialize -> legacy channel deletes -> channel
creates -> pending -> schedule, permission request); first
schedule (24 = 2d x 6 x 2 under the test policy, unique IDs,
at-time block before pre-alerts, no cancels); identical re-run
(zero schedule, zero cancel); travel Cairo -> Kuwait ->
Casablanca (same IDs replaced not added, zone argument updated,
schedule strictly before stale cancel, no stale left); zone-only
change with identical instants (all rescheduled, ISO offset
changes, instant does not); DST spring/fall America/New_York
2027, Hebron-vs-Jerusalem mismatch day 2027-03-26 (+0200 vs
+0300 ISO, same IDs), Casablanca +00 vs Ceuta +02 Oct 2027 —
all with no loss/duplicates and pre-alert exactly -15 absolute
minutes; upgrade migration (legacy 100-305/1000s/2000s
cancelled, foreign 9999 kept, stored Etc/UTC-era signature
modernised, pending == desired + foreign); empty-plan guard
(working horizon untouched) then cancelAll (managed cleared,
foreign kept, signatures removed); partial schedule+cancel
failure then repair run fixing exactly the failed entries;
exact_alarms_not_permitted retried once inexact per
notification; two concurrent schedules serializing through the
queue with the last desired set winning and no interleaving.
Re-review fixer round added: empty plan with NO stored
signatures but pending managed IDs (the former guard only
fired when storedSignatures was non-empty, so that case
cancelled the whole horizon — now an empty plan never cancels
anything, while explicit cancelAll/delete still clears managed
IDs); inexact-downgrade signature truth (the stored signature
now records the mode actually achieved, so the first run after
exact-alarm permission is granted upgrades every entry in
place — same IDs, no duplicates, no cancels — and the
following identical run is diff-quiet; before, the stored
signature claimed alarmClock and nothing ever upgraded);
policy-override bounds rejection.
Seam added for this: optional `nowOverride`/`policyOverride` on
schedulePrayerNotifications (null defaults preserve production
literally: DateTime.now() + platform policy; no caller changed).
The seam is now guarded: assert(kDebugMode) in debug/profile
and a StateError in release if either override is passed, plus
horizon-policy bounds (atTimeDays 1..30, preAlertDays
0..atTimeDays) rejected with ArgumentError — the seam cannot
silently become a production behaviour switch.
and `@visibleForTesting resetForTesting()` for singleton
isolation between tests (queue deliberately untouched).
Dates are 2027 so FLN 21's validateDateIsInTheFuture passes;
the Sep-2026 Casablanca transition night cannot be scheduled
through FLN from Dec 2026 and is pinned as tzdb behaviour in
the Morocco test file instead.
Fake limits (not real-device evidence): no AlarmManager /
UNUserNotificationCenter, no Doze/OEM deferral, no iOS 64-cap
eviction, no boot/TIME_SET handling, Platform.isAndroid/isIOS
false on the host (exact-alarm capability short-circuits true;
the exact_alarms_not_permitted path is simulated by the fake
throwing that PlatformException). See the device checklist.

### Native clock/timezone-change limit (TIME_SET / TIMEZONE_CHANGED)
AndroidManifest declares TIME_SET and TIMEZONE_CHANGED on FLN's
ScheduledNotificationBootReceiver, but FLN 21.0.0's receiver
source handles only BOOT_COMPLETED / MY_PACKAGE_REPLACED /
QUICKBOOT_POWERON and ignores both actions; the app has no
receiver of its own. The manifest comment previously claimed
travel rescheduling worked — corrected to state honestly that
the declarations currently do nothing. Real recovery paths
today: app open/resume (HomeCubit reload -> reschedule) and
the 6-hourly WorkManager maintenance (whose Dart scheduling leg
is covered by the fake-plugin tests; WorkManager delivery
itself is not). Between a timezone change with the app closed
and the next trigger, pending alarms keep their old absolute
instants. No native receiver was invented in this incomplete
tree (unverifiable here). Pre-production fix options for Ahmed
to decide, on the complete native tree + real device:
(a) app-owned BroadcastReceiver for TIME_SET/TIMEZONE_CHANGED
enqueueing the existing WorkManager reschedule; (b) FLN upgrade
that handles the actions natively, verified in source + on
device. DECISION STILL OPEN — Ahmed has not chosen yet;
recommendation is (a) (small, self-contained, does not couple
travel correctness to an FLN major upgrade), implemented and
device-tested on the complete native tree before production.
Do not claim instant travel rescheduling until one is
implemented and device-tested.

## Size / native — honestly unavailable
Both trees are incomplete: this isolated copy and production
`~/workspace/masjedy-fix/` lack the full android/ios native
trees, and this environment has no Android SDK, no Java and no
Xcode. `flutter build apk --release` and `appbundle` fail with
"deleted Android v1 embedding"; IPA is impossible on Linux
(no ipa command here; ios/ tree incomplete). No real
APK/AAB/IPA size was measured. Proxy estimate only, from the
evaluation AOT build — NOT a final size: install +~1.8 MB,
download +~2.4-2.6 MB, RSS +6-9 MB, ~20 ms one-time decode.
iOS delta unmeasured. The Dart boundary data itself is
5,627,318 bytes of generated Dart source in the package;
`lib/data/boundaries.bin` (4,214,958 bytes) is web-only, is
never imported via browser.dart and is not declared as an
asset, so it does not enter the mobile build. Pre-production
gate remains open.

### FLN 21 native requirements (to verify on complete trees)
From flutter_local_notifications 21.0.0's README + its own
android/build.gradle + ios podspec (read in the pub cache
2026-12-22; none of this is verified by a build here):
- Android: compileSdk 36 (plugin compiles against 36; README
  says 35 minimum, example 36 — use 36), AGP >= 8.11.1 (plugin
  uses 8.11.1; app must use at least that), Gradle/Kotlin
  example pairing for that AGP generation: Gradle 8.14 /
  Kotlin 2.2.20 (example values, confirm against the complete
  tree's wrapper), core-library desugaring enabled in the app
  module with `coreLibraryDesugaring
  'com.android.tools:desugar_jdk_libs:2.1.4'` and
  `multiDexEnabled true`, Java 17 source/target compatibility
  (+ kotlinOptions jvmTarget 17), minSdk 24 (plugin defaultConfig).
  Desugaring crash reports on Android 12L+ may need the
  WindowManager workaround from the FLN README — check on device.
- Android permissions/manifest: POST_NOTIFICATIONS + VIBRATE
  come from the plugin manifest; the app must declare what it
  uses — SCHEDULE_EXACT_ALARM (declared; runtime grant via
  requestExactAlarmsPermission, inexact fallback already coded)
  or USE_EXACT_ALARM (store-audit risk, not currently used),
  RECEIVE_BOOT_COMPLETED (declared) for boot rescheduling.
  R8/resource shrinking: keep.xml must keep the notification
  icon (`notification_logo`) and raw adhan sounds or
  notifications can silently break in release; GSON ProGuard
  rules are auto-provided from FLN v19+ (no manual rules).
- iOS: FLN podspec deployment target 13.0, BUT
  workmanager_apple 0.9.6's podspec forces 14.0, so the app's
  effective iOS floor is 14.0 regardless. UIScene lifecycle:
  Info.plist already declares a scene manifest; if notification
  actions are ever added, the plugin registrant callback
  (FlutterLocalNotificationsPlugin.setPluginRegistrantCallback)
  must be registered in didInitializeImplicitFlutterEngine
  under UIScene (not only didFinishLaunchingWithOptions) or
  background action handling breaks. Privacy: FLN ships a
  PrivacyInfo.xcprivacy (UserDefaults CA92.1, no tracking, no
  collected data) — confirm it lands in the app privacy report.
  Time-sensitive interruption level is used for prayer/pre-alert
  notifications: that needs the Time Sensitive Notifications
  capability/entitlement
  (com.apple.developer.usernotifications.time-sensitive) in the
  app target, otherwise iOS silently downgrades delivery
  through Focus modes — verify entitlement + behaviour on a
  real device; no entitlements file exists in this tree.

### Real-device checklist (pre-production, none done here)
Android (complete tree, release/AAB build):
- [ ] Build with compileSdk 36 / AGP >=8.11.1 / desugaring
      2.1.4 / Java 17 / minSdk 24; install size + download size
      measured vs pre-adoption build (replace the proxy numbers).
- [ ] Fresh install: notification permission prompt timing,
      exact-alarm grant/deny paths (deny -> inexact still fires),
      channels created with correct sounds, legacy channels gone.
- [ ] Adhan + pre-alert fire on time with app open, backgrounded,
      swiped away, Doze (adb dumpsys deviceidle), battery saver,
      and after reboot (boot receiver) and app update.
- [ ] Travel/timezone change with app closed: confirm current
      TIME_SET/TIMEZONE_CHANGED gap, then verify chosen fix
      (own receiver or FLN upgrade) reschedules promptly.
- [ ] Clock manually set forward/back; DST spring/fall nights.
- [ ] R8 release build: icon + raw sounds kept (keep.xml),
      notifications still show/play.
- [ ] GPS + manual city across a border (Ceuta/Benzu/Fnideq,
      Hebron/Jerusalem), ocean fallback, permission denial.
- [ ] WorkManager 6-hourly maintenance actually runs (OEM
      battery killer device included); force-stop behaviour.
iOS (complete tree, TestFlight/device build):
- [ ] Deployment target 14.0 (workmanager_apple floor) builds;
      IPA size measured.
- [ ] Permission prompt, time-sensitive entitlement present and
      adhan breaks through Focus; silent-mode behaviour known.
- [ ] 8-day at-time + 2-day pre-alert horizon under the 64 cap;
      BGTask refresh rolls it; force-quit gap behaviour.
- [ ] Timezone change/travel with app closed; DST nights;
      adhan sound files play; notification tap opens app.
- [ ] Privacy report includes FLN PrivacyInfo; licenses surface
      reachable; UIScene registrant callback if actions added.
Both:
- [ ] Morocco/Casablanca +00 wall times vs official times after
      2026-09-20; Benzu vs Fnideq offset difference on the ground.
- [ ] Delete-my-data leaves no pending prayer notifications.
- [ ] Licenses attribution visible AR/EN; Overpass/Wikimedia
      attribution (still deferred) resolved before release.

## Re-review fixer round — security/privacy logging
Debug logs no longer carry precise coordinates, zone, or
country, by removal first and sanitizer second:
- AppLogger.notifSchedule no longer takes/logs a timezone
  (all three callers updated); HomeCubit no longer logs the
  country code on load; AppBlocObserver logs only bloc/state
  type names, never state/error objects (states carry
  coordinates/country/zone); GPS accuracy is logged rounded.
- AppLogger.sanitize additionally strips labelled coordinates
  in every common spelling (`lat: ..`, `lng=..`,
  `latitude: ..`, `longitude=..`, `lon: ..` — the former
  sanitizer missed `lat: .., lng: ..` entirely), standalone
  high-precision decimals, IANA zone names, and labelled
  zone/country values (`tz=..`, `timezone: ..`,
  `countryCode=EG`, `country: ..`), on top of the existing URL
  query / coordinate-pair / long-token stripping. Ordinary
  diagnostics (counts, tz_fallback_<reason>) survive. Pinned
  in test/notification_horizon_test.dart.

## Limitations / open decisions
1. Retained West Bank polygon + Benzu box: retained per Ahmed's
   preliminary decision (above), tested boundary points/
   segments pinned by tests (not every boundary point; boxes
   deliberately swallow their rectangles); revisit only if a
   later dataset fixes those towns or Ahmed rules otherwise.
2. Real artifact sizes + device perf/notifications unverified
   (proxy numbers only; checklist above).
3. Young single-publisher package: exact pin + wrapper; dataset
   updates only via dependency bump + release + 511-case re-run.
4. ~110 m border simplification; disputed areas follow dataset +
   retained overrides; no exactness promise near borders.
5. Fallback-at-sea product behaviour: GPS display uses
   previous/device zone flagged fallback, calendar labels it and
   blocks sharing, horizon/cache/location preserved (nothing is
   written under fallback). Manual-city failure with no anchored
   zone is an error/gate, never UTC times under the city name.
6. Morocco decree compatibility (above): bundled tzdb has
   THREE 2026 Casablanca transitions — Ramadan pair
   2026-02-15T02:00Z (+01->+00) / 2026-03-22T02:00Z (+00->+01),
   then 2026-09-20T01:00Z (+01->+00, -60 wall minutes vs the
   old app from then on, intended per Ahmed's preliminary
   decision) and +00 through 2027 in the bundled data; a later
   decree/tzdb change requires a `timezone` bump + pin updates.
7. TIME_SET/TIMEZONE_CHANGED declared but inert under FLN 21
   (above): travel rescheduling waits for resume/WorkManager
   until Ahmed picks a native fix (recommendation: app-owned
   receiver) and it is device-verified. Decision open.
8. Overpass/Wikimedia attribution still deferred (not closed).
9. ODbL share-alike vs the retained overrides and Produced
   Work attribution terms: open legal/product decision for
   Ahmed before production (above); safe option is offering
   the overrides under ODbL. No legal conclusion is claimed.
