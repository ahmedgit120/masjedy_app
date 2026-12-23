import 'package:flutter_test/flutter_test.dart';
import 'package:mosques_app/core/utils/timezone_resolver.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

/// Boundary transects for the overrides retained per Ahmed's
/// preliminary decision (2026-12-22): the Benzu box, the 9 West
/// Bank settlement carve-out boxes, and the West Bank armistice
/// polygon, all checked BEFORE the timezone_finder dataset.
///
/// Every expectation below was verified by actually resolving the
/// point against the pinned finder 1.0.2 / tzdb 2026e data before
/// being pinned here (probe run 2026-12-22) — in particular the
/// settlement-box outsides were NOT assumed to be Asia/Hebron:
/// each of the 72 outside points (4 sides + 4 diagonals x 9
/// boxes) was resolved individually and only then recorded
/// (all 72 do land in the retained polygon,
/// hence Asia/Hebron via retainedOverride, not via the finder).
/// The point of the outside assertions is to bound the
/// swallowing: each box deliberately assigns its override zone
/// to its whole rectangle (corners/edges included, neighbouring
/// ground inside the rectangle included), and stepping 0.002°
/// (~220 m) out of any box side or diagonal must leave
/// Asia/Jerusalem immediately. That pins the tested points; it
/// does not prove every neighbouring town keeps Asia/Hebron,
/// and the polygon transects below pin tested segments/vertices
/// at epsilon distance, not every point of the boundary line.
///
/// Zone names are clock settings (observed DST behaviour), never
/// sovereignty labels, and are never shown in UI.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() => tz_data.initializeTimeZones());

  void expectResolution(
    double lat,
    double lng, {
    required String zone,
    required TimezoneResolutionSource source,
    String? reason,
  }) {
    final r = TimezoneResolver.resolve(latitude: lat, longitude: lng);
    expect(r.zone, zone, reason: reason ?? '($lat, $lng)');
    expect(r.source, source, reason: reason ?? '($lat, $lng)');
    expect(r.isFallback, isFalse, reason: reason ?? '($lat, $lng)');
  }

  group('Benzu box (35.905..35.935, -5.455..-5.415)', () {
    // Mirrors _retainedOverride in timezone_resolver.dart. If the
    // box moves there, this table must move with it — that drift
    // failing loudly is intentional.
    const latMin = 35.905, latMax = 35.935, lngMin = -5.455, lngMax = -5.415;
    const cLat = (latMin + latMax) / 2, cLng = (lngMin + lngMax) / 2;

    test('centre, corners and edge midpoints -> Ceuta retained', () {
      final inside = <String, (double, double)>{
        'centre': (cLat, cLng),
        'NW corner': (latMax, lngMin),
        'NE corner': (latMax, lngMax),
        'SW corner': (latMin, lngMin),
        'SE corner': (latMin, lngMax),
        'N edge': (latMax, cLng),
        'S edge': (latMin, cLng),
        'W edge': (cLat, lngMin),
        'E edge': (cLat, lngMax),
        'Benzu village': (35.9167, -5.4375),
      };
      inside.forEach((name, c) {
        expectResolution(
          c.$1,
          c.$2,
          zone: 'Africa/Ceuta',
          source: TimezoneResolutionSource.retainedOverride,
          reason: name,
        );
      });
    });

    test('0.001 deg outside every side and diagonal -> Casablanca finder', () {
      // ~110 m past the box. The box itself is a deliberate
      // rectangular swallow (~3.3 x 3.6 km around Benzu village
      // at 35.9167,-5.4375): its corners/edges above resolve
      // Africa/Ceuta even where they fall outside the village
      // (sea NW, Moroccan-side ground NE/SE). That swallowing is
      // intended and bounded — these eight outside points prove
      // it stops at the rectangle: verified per point before
      // pinning, the finder assigns all eight to
      // Africa/Casablanca. Fnideq/Tetouan below stay Casablanca;
      // no claim is made about untested ground inside the box
      // beyond "inside = Ceuta by design".
      const d = 0.001;
      final outside = <String, (double, double)>{
        'N': (latMax + d, cLng),
        'S': (latMin - d, cLng),
        'W': (cLat, lngMin - d),
        'E': (cLat, lngMax + d),
        'NW': (latMax + d, lngMin - d),
        'NE': (latMax + d, lngMax + d),
        'SW': (latMin - d, lngMin - d),
        'SE': (latMin - d, lngMax + d),
      };
      outside.forEach((name, c) {
        expectResolution(
          c.$1,
          c.$2,
          zone: 'Africa/Casablanca',
          source: TimezoneResolutionSource.finder,
          reason: 'Benzu outside $name',
        );
      });
    });

    test('real Ceuta via finder; Fnideq/Tetouan stay Casablanca', () {
      // Ceuta city itself needs no box: the dataset already
      // assigns it Africa/Ceuta. The box exists only for Benzu.
      expectResolution(
        35.8883,
        -5.3531,
        zone: 'Africa/Ceuta',
        source: TimezoneResolutionSource.finder,
        reason: 'Ceuta',
      );
      expectResolution(
        35.8460,
        -5.3540,
        zone: 'Africa/Casablanca',
        source: TimezoneResolutionSource.finder,
        reason: 'Fnideq',
      );
      expectResolution(
        35.5780,
        -5.3680,
        zone: 'Africa/Casablanca',
        source: TimezoneResolutionSource.finder,
        reason: 'Tetouan',
      );
    });
  });

  group('9 settlement carve-out boxes', () {
    // SYNC TABLE: copied from _retainedOverride in
    // lib/core/utils/timezone_resolver.dart (latMin, latMax,
    // lngMin, lngMax per box). The duplication is deliberate
    // drift detection: if a box is resized/moved/removed there
    // without updating this table (or vice versa), these tests
    // fail instead of silently following. Update both together,
    // re-verifying every outside point.
    //
    // outsideZone: the verified result 0.002° outside each side
    // and diagonal (all eight directions, resolved individually
    // 2026-12-22). Every
    // box sits inside the retained West Bank polygon, so stepping
    // out of the box lands in the polygon: Asia/Hebron via
    // retainedOverride. That is a verified fact about these 36
    // points, not an assumption — if the polygon is ever dropped,
    // these expectations must be re-derived (the finder alone
    // assigns several of these areas to Asia/Jerusalem).
    final boxes =
        <
          String,
          ({
            double latMin,
            double latMax,
            double lngMin,
            double lngMax,
            String outsideZone,
          })
        >{
          'Ariel': (
            latMin: 32.095,
            latMax: 32.112,
            lngMin: 35.160,
            lngMax: 35.190,
            outsideZone: 'Asia/Hebron',
          ),
          'Alfei Menashe': (
            latMin: 32.163,
            latMax: 32.180,
            lngMin: 34.955,
            lngMax: 34.982,
            outsideZone: 'Asia/Hebron',
          ),
          'Kiryat Arba': (
            latMin: 31.518,
            latMax: 31.535,
            lngMin: 35.108,
            lngMax: 35.123,
            outsideZone: 'Asia/Hebron',
          ),
          'Givat Zeev': (
            latMin: 31.862,
            latMax: 31.878,
            lngMin: 35.155,
            lngMax: 35.178,
            outsideZone: 'Asia/Hebron',
          ),
          'Beit El': (
            latMin: 31.935,
            latMax: 31.950,
            lngMin: 35.212,
            lngMax: 35.233,
            outsideZone: 'Asia/Hebron',
          ),
          "Ma'ale Adumim": (
            latMin: 31.765,
            latMax: 31.790,
            lngMin: 35.285,
            lngMax: 35.315,
            outsideZone: 'Asia/Hebron',
          ),
          'Beitar Illit': (
            latMin: 31.688,
            latMax: 31.706,
            lngMin: 35.105,
            lngMax: 35.130,
            outsideZone: 'Asia/Hebron',
          ),
          "Modi'in Illit": (
            latMin: 31.922,
            latMax: 31.942,
            lngMin: 35.032,
            lngMax: 35.055,
            outsideZone: 'Asia/Hebron',
          ),
          'Efrat': (
            latMin: 31.642,
            latMax: 31.664,
            lngMin: 35.140,
            lngMax: 35.165,
            outsideZone: 'Asia/Hebron',
          ),
        };

    test('table holds exactly the 9 retained boxes', () {
      expect(boxes, hasLength(9));
    });

    boxes.forEach((name, b) {
      test('$name: centre/corner/edges retained Jerusalem, '
          'outside every side does not stay Jerusalem', () {
        final cLat = (b.latMin + b.latMax) / 2;
        final cLng = (b.lngMin + b.lngMax) / 2;
        final inside = <String, (double, double)>{
          'centre': (cLat, cLng),
          'NW corner': (b.latMax, b.lngMin),
          'NE corner': (b.latMax, b.lngMax),
          'SW corner': (b.latMin, b.lngMin),
          'SE corner': (b.latMin, b.lngMax),
          'N edge': (b.latMax, cLng),
          'S edge': (b.latMin, cLng),
          'W edge': (cLat, b.lngMin),
          'E edge': (cLat, b.lngMax),
        };
        inside.forEach((where, c) {
          expectResolution(
            c.$1,
            c.$2,
            zone: 'Asia/Jerusalem',
            source: TimezoneResolutionSource.retainedOverride,
            reason: '$name $where',
          );
        });

        const d = 0.002; // ~220 m past the box side
        final outside = <String, (double, double)>{
          'N': (b.latMax + d, cLng),
          'S': (b.latMin - d, cLng),
          'W': (cLat, b.lngMin - d),
          'E': (cLat, b.lngMax + d),
          // Diagonal outsides past each corner (all four probed
          // and verified individually 2026-12-22: every one lands
          // in the retained polygon, Asia/Hebron).
          'NE diagonal': (b.latMax + d, b.lngMax + d),
          'SW diagonal': (b.latMin - d, b.lngMin - d),
          'NW diagonal': (b.latMax + d, b.lngMin - d),
          'SE diagonal': (b.latMin - d, b.lngMax + d),
        };
        outside.forEach((where, c) {
          final r = TimezoneResolver.resolve(latitude: c.$1, longitude: c.$2);
          // The anti-swallow assertion first: never Jerusalem.
          expect(
            r.zone,
            isNot('Asia/Jerusalem'),
            reason: '$name outside $where must leave the box zone',
          );
          expect(r.zone, b.outsideZone, reason: '$name outside $where');
          expect(
            r.source,
            TimezoneResolutionSource.retainedOverride,
            reason: '$name outside $where (retained polygon)',
          );
          expect(r.isFallback, isFalse, reason: '$name outside $where');
        });
      });
    });
  });

  group('West Bank polygon transects (inside/outside pairs)', () {
    // Named-town pairs: inside town vs outside town, often far
    // apart. These prove the towns land on the intended sides;
    // they do NOT locate the polygon line itself — the epsilon
    // transect group below does that for representative
    // segments/vertices. Inside must be Asia/Hebron via the
    // retained polygon; outside must come from the finder.
    final transects =
        <
          ({
            String segment,
            (double, double) inside,
            String insideName,
            (double, double) outside,
            String outsideName,
            String outsideZone,
          })
        >[
          (
            segment: 'north',
            inside: (32.4600, 35.3000),
            insideName: 'Jenin',
            outside: (32.6092, 35.2892),
            outsideName: 'Afula',
            outsideZone: 'Asia/Jerusalem',
          ),
          (
            segment: 'north (synthetic, same meridian)',
            inside: (32.50, 35.30),
            insideName: 'south of north segment',
            outside: (32.56, 35.30),
            outsideName: 'north of north segment',
            outsideZone: 'Asia/Jerusalem',
          ),
          (
            segment: 'north-west (Baqa)',
            inside: (32.4100, 35.0490),
            insideName: 'Baqa ash-Sharqiyya',
            outside: (32.4170, 35.0390),
            outsideName: 'Baqa al-Gharbiyya',
            outsideZone: 'Asia/Jerusalem',
          ),
          (
            segment: 'north-east (Jordan valley)',
            inside: (32.4130, 35.5160),
            insideName: 'Bardala',
            outside: (32.4970, 35.4970),
            outsideName: "Beit She'an",
            outsideZone: 'Asia/Jerusalem',
          ),
          (
            segment: 'east (Jordan river)',
            inside: (32.1580, 35.50),
            insideName: 'west bank of the river line',
            outside: (32.1580, 35.62),
            outsideName: 'east of the river (Jordan)',
            outsideZone: 'Asia/Amman',
          ),
          (
            segment: 'east (Jericho)',
            inside: (31.8611, 35.4611),
            insideName: 'Jericho',
            outside: (31.9539, 35.9106),
            outsideName: 'Amman',
            outsideZone: 'Asia/Amman',
          ),
          (
            segment: 'east (Dead Sea western shore)',
            inside: (31.50, 35.38),
            insideName: 'western shore',
            outside: (31.50, 35.58),
            outsideName: 'eastern shore (Jordan)',
            outsideZone: 'Asia/Amman',
          ),
          (
            segment: 'south (Dead Sea southern tip)',
            inside: (31.35, 35.38),
            insideName: 'inside southern tip',
            outside: (31.25, 35.38),
            outsideName: 'south of the polygon',
            outsideZone: 'Asia/Jerusalem',
          ),
          (
            segment: 'south',
            inside: (31.3970, 35.0680),
            insideName: "as-Samu'",
            outside: (31.2518, 34.7913),
            outsideName: 'Beersheba',
            outsideZone: 'Asia/Jerusalem',
          ),
          (
            segment: 'south (synthetic, same meridian)',
            inside: (31.37, 35.05),
            insideName: 'north of south segment',
            outside: (31.30, 35.05),
            outsideName: 'south of south segment',
            outsideZone: 'Asia/Jerusalem',
          ),
          (
            segment: 'west (Budrus)',
            inside: (31.9620, 34.9810),
            insideName: 'Budrus',
            outside: (31.9620, 34.9400),
            outsideName: 'west of Budrus, same parallel',
            outsideZone: 'Asia/Jerusalem',
          ),
          (
            segment: 'west (Deir Ballut / Kharbatha)',
            inside: (32.0570, 34.9640),
            insideName: 'Deir Ballut',
            outside: (32.1750, 34.9069),
            outsideName: 'Kfar Saba',
            outsideZone: 'Asia/Jerusalem',
          ),
          (
            segment: 'west (Kharbatha vs Modi\'in)',
            inside: (31.9180, 35.0260),
            insideName: 'Kharbatha',
            outside: (31.8969, 35.0103),
            outsideName: "Modi'in",
            outsideZone: 'Asia/Jerusalem',
          ),
          (
            segment: 'west (Tulkarm)',
            inside: (32.3100, 35.0300),
            insideName: 'Tulkarm',
            outside: (32.3215, 34.8532),
            outsideName: 'Netanya',
            outsideZone: 'Asia/Jerusalem',
          ),
          (
            segment: 'Jerusalem notch (east side)',
            inside: (31.8090, 35.2570),
            insideName: 'Anata',
            outside: (31.7683, 35.2137),
            outsideName: 'Jerusalem (in the notch)',
            outsideZone: 'Asia/Jerusalem',
          ),
          (
            segment: 'Jerusalem notch (south side)',
            inside: (31.7200, 35.0900),
            insideName: 'Husan',
            outside: (31.7514, 34.9885),
            outsideName: 'Beit Shemesh',
            outsideZone: 'Asia/Jerusalem',
          ),
          (
            segment: 'Jerusalem notch (al-Eizariya)',
            inside: (31.7710, 35.2610),
            insideName: 'al-Eizariya',
            outside: (31.76, 35.10),
            outsideName: 'west of the notch',
            outsideZone: 'Asia/Jerusalem',
          ),
        ];

    for (final t in transects) {
      test('${t.segment}: ${t.insideName} in, ${t.outsideName} out', () {
        expectResolution(
          t.inside.$1,
          t.inside.$2,
          zone: 'Asia/Hebron',
          source: TimezoneResolutionSource.retainedOverride,
          reason: '${t.segment} inside (${t.insideName})',
        );
        expectResolution(
          t.outside.$1,
          t.outside.$2,
          zone: t.outsideZone,
          source: TimezoneResolutionSource.finder,
          reason: '${t.segment} outside (${t.outsideName})',
        );
      });
    }
  });

  group('West Bank polygon epsilon transects (segments + vertices)', () {
    // Close transects, not far-apart town pairs: each pair sits
    // epsilon = 0.0015° (~165 m) either side of a representative
    // polygon segment midpoint or vertex, so the pair actually
    // straddles the retained line. Every point was probed
    // against the pinned finder before pinning (2026-12-22).
    // Inside is always Asia/Hebron via retainedOverride; outside
    // is always via the finder. On some segments (north, Dead
    // Sea shore, south-west, notch north/west) the finder ALSO
    // assigns Asia/Hebron just outside the polygon — there the
    // SOURCE change (retainedOverride -> finder) is the pin that
    // locates the polygon edge, and no zone change is claimed.
    // These transects pin the tested segments/vertices only;
    // between them the ~35-vertex line remains an approximation.
    const e = 0.0015;
    final transects =
        <
          ({
            String where,
            (double, double) inside,
            (double, double) outside,
            String outsideZone,
          })
        >[
          // Segment midpoints (vertices are (lng,lat) in resolver).
          (
            where: 'north segment (35.18,32.50)-(35.30,32.54)',
            inside: (32.52 - e, 35.24),
            outside: (32.52 + e, 35.24),
            outsideZone: 'Asia/Hebron', // finder agrees; source pins
          ),
          (
            where: 'north-west segment (35.044,32.415)-(35.06,32.44)',
            inside: (32.4275, 35.052 + e),
            outside: (32.4275, 35.052 - e),
            outsideZone: 'Asia/Jerusalem',
          ),
          (
            where: 'north-east segment (35.42,32.48)-(35.52,32.44)',
            inside: (32.46 - e, 35.47),
            outside: (32.46 + e, 35.47),
            outsideZone: 'Asia/Jerusalem',
          ),
          (
            where: 'east Jordan segment (35.57,32.30)-(35.56,32.10)',
            inside: (32.20, 35.565 - e),
            outside: (32.20, 35.565 + e),
            outsideZone: 'Asia/Amman',
          ),
          (
            where: 'east Dead Sea segment (35.50,31.65)-(35.43,31.50)',
            inside: (31.575, 35.465 - e),
            outside: (31.575, 35.465 + e),
            outsideZone: 'Asia/Hebron', // finder agrees; source pins
          ),
          (
            where: 'south-east segment (35.43,31.50)-(35.40,31.35)',
            inside: (31.425, 35.415 - e),
            outside: (31.425, 35.415 + e),
            outsideZone: 'Asia/Jerusalem',
          ),
          (
            where: 'south segment (35.20,31.34)-(35.05,31.36)',
            inside: (31.35 + e, 35.125),
            outside: (31.35 - e, 35.125),
            outsideZone: 'Asia/Jerusalem',
          ),
          (
            where: 'south-west segment (34.95,31.40)-(34.93,31.52)',
            inside: (31.46, 34.94 + e),
            outside: (31.46, 34.94 - e),
            outsideZone: 'Asia/Hebron', // finder agrees; source pins
          ),
          (
            where: 'west segment (34.96,31.95)-(34.94,32.03)',
            inside: (31.99, 34.95 + e),
            outside: (31.99, 34.95 - e),
            outsideZone: 'Asia/Jerusalem',
          ),
          (
            where: 'west-north segment (35.00,32.35)-(35.02,32.38)',
            inside: (32.365, 35.01 + e),
            outside: (32.365, 35.01 - e),
            outsideZone: 'Asia/Jerusalem',
          ),
          (
            where: 'notch south segment (35.16,31.745)-(35.22,31.755)',
            inside: (31.75 - e, 35.19),
            outside: (31.75 + e, 35.19),
            outsideZone: 'Asia/Jerusalem',
          ),
          (
            where: 'notch east segment (35.235,31.77)-(35.235,31.80)',
            inside: (31.785, 35.235 + e),
            outside: (31.785, 35.235 - e),
            outsideZone: 'Asia/Jerusalem',
          ),
          (
            where: 'notch north segment (35.20,31.83)-(35.10,31.85)',
            inside: (31.84 + e, 35.15),
            outside: (31.84 - e, 35.15),
            outsideZone: 'Asia/Hebron', // finder agrees; source pins
          ),
          (
            where: 'notch west segment (35.05,31.88)-(35.04,31.90)',
            inside: (31.89, 35.045 + e),
            outside: (31.89, 35.045 - e),
            outsideZone: 'Asia/Hebron', // finder agrees; source pins
          ),
          // Vertices, diagonal epsilon in/out.
          (
            where: 'NW vertex (35.044,32.415)',
            inside: (32.415 - e, 35.044 + e),
            outside: (32.415 + e, 35.044 - e),
            outsideZone: 'Asia/Jerusalem',
          ),
          (
            where: 'north vertex (35.30,32.54)',
            inside: (32.54 - e, 35.30),
            outside: (32.54 + e, 35.30),
            outsideZone: 'Asia/Jerusalem',
          ),
          (
            where: 'NE vertex (35.52,32.44)',
            inside: (32.44 - e, 35.52 - e),
            outside: (32.44 + e, 35.52 + e),
            outsideZone: 'Asia/Jerusalem',
          ),
          (
            where: 'east vertex (35.57,32.30)',
            inside: (32.30, 35.57 - e),
            outside: (32.30, 35.57 + e),
            outsideZone: 'Asia/Amman',
          ),
          (
            where: 'southern tip vertex (35.40,31.35)',
            inside: (31.35 + e, 35.40 - e),
            outside: (31.35 - e, 35.40 + e),
            outsideZone: 'Asia/Jerusalem',
          ),
          (
            where: 'SW vertex (34.95,31.40)',
            inside: (31.40 + e, 34.95 + e),
            outside: (31.40 - e, 34.95 - e),
            outsideZone: 'Asia/Hebron', // finder agrees; source pins
          ),
          (
            where: 'notch SE vertex (35.235,31.77)',
            inside: (31.77, 35.235 + e),
            outside: (31.77, 35.235 - e),
            outsideZone: 'Asia/Jerusalem',
          ),
          (
            where: 'notch NE vertex (35.235,31.80)',
            inside: (31.80 + e, 35.235 + e),
            outside: (31.80 - e, 35.235 - e),
            outsideZone: 'Asia/Jerusalem',
          ),
          (
            where: 'notch NW vertex (35.20,31.83)',
            inside: (31.83 + e, 35.20),
            outside: (31.83 - e, 35.20),
            outsideZone: 'Asia/Hebron', // finder agrees; source pins
          ),
          (
            where: 'west vertex (34.945,32.22)',
            inside: (32.22, 34.945 + e),
            outside: (32.22, 34.945 - e),
            outsideZone: 'Asia/Jerusalem',
          ),
        ];

    for (final t in transects) {
      test('epsilon ${t.where}', () {
        expectResolution(
          t.inside.$1,
          t.inside.$2,
          zone: 'Asia/Hebron',
          source: TimezoneResolutionSource.retainedOverride,
          reason: '${t.where} inside',
        );
        expectResolution(
          t.outside.$1,
          t.outside.$2,
          zone: t.outsideZone,
          source: TimezoneResolutionSource.finder,
          reason: '${t.where} outside',
        );
      });
    }
  });

  group('retained zones differ in real offset, not just name', () {
    Duration offsetAt(String zone, DateTime utc) =>
        tz.TZDateTime.from(utc, tz.getLocation(zone)).timeZoneOffset;

    test('Hebron vs Jerusalem: 60 min apart in the DST mismatch windows', () {
      // The two zones agree most of the year (+02 winter, +03
      // summer) — which is exactly why a wrong assignment hides.
      // They differ by a full hour on the days between their DST
      // transitions (verified in the bundled tzdb): spring
      // 2027-03-26 and autumn 2027-10-30 at noon UTC, Hebron is
      // still/back at +02 while Jerusalem is at +03. A settlement
      // or polygon mistake is a real 60-minute prayer error then.
      for (final utc in [
        DateTime.utc(2027, 3, 26, 12),
        DateTime.utc(2027, 10, 30, 12),
      ]) {
        expect(
          offsetAt('Asia/Hebron', utc),
          const Duration(hours: 2),
          reason: '$utc',
        );
        expect(
          offsetAt('Asia/Jerusalem', utc),
          const Duration(hours: 3),
          reason: '$utc',
        );
        expect(
          offsetAt('Asia/Jerusalem', utc) - offsetAt('Asia/Hebron', utc),
          const Duration(minutes: 60),
          reason: '$utc',
        );
      }
      // And they genuinely agree outside the windows (so the test
      // above is pinning the window, not a permanent difference).
      expect(
        offsetAt('Asia/Hebron', DateTime.utc(2027, 6, 15, 12)),
        offsetAt('Asia/Jerusalem', DateTime.utc(2027, 6, 15, 12)),
      );
    });

    test('Ceuta vs Casablanca: 60+ min apart after Sep 2026', () {
      // After the 2026-09-20 Casablanca transition (see
      // morocco_casablanca_transition_test.dart) Benzu/Ceuta and
      // Morocco no longer share an offset at all: winter Ceuta
      // +01 vs Casablanca +00, summer +02 vs +00. The Benzu box
      // is therefore worth 60-120 wall-clock minutes, not a name.
      final winter = DateTime.utc(2027, 1, 15, 12);
      expect(offsetAt('Africa/Ceuta', winter), const Duration(hours: 1));
      expect(offsetAt('Africa/Casablanca', winter), Duration.zero);
      final summer = DateTime.utc(2027, 6, 15, 12);
      expect(offsetAt('Africa/Ceuta', summer), const Duration(hours: 2));
      expect(offsetAt('Africa/Casablanca', summer), Duration.zero);
    });
  });
}
