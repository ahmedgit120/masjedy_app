import 'package:flutter_test/flutter_test.dart';
import 'package:mosques_app/core/data/cities_data.dart';
import 'package:mosques_app/core/services/background_reschedule_service.dart';
import 'package:mosques_app/core/services/prayer_cache_service.dart';
import 'package:mosques_app/core/utils/timezone_resolver.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

// Defect 1 regression: lat_lng_to_timezone mis-assigns confirmed
// coastal/island/enclave places. The resolver's documented narrow
// overrides must fix every one, without swallowing neighbours, and
// EVERY manually pickable city must resolve to its expected zone.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() => tz_data.initializeTimeZones());

  group('confirmed mis-assignments', () {
    final cases = <String, ((double, double), String)>{
      'Algiers': ((36.7525, 3.0420), 'Africa/Algiers'),
      'Oran': ((35.6969, -0.6331), 'Africa/Algiers'),
      'Annaba': ((36.9000, 7.7667), 'Africa/Algiers'),
      'Constantine': ((36.3650, 6.6147), 'Africa/Algiers'),
      'Tlemcen': ((34.8828, -1.3153), 'Africa/Algiers'),
      'Chatham': ((-43.95, -176.5), 'Pacific/Chatham'),
      'Almeria': ((36.8340, -2.4637), 'Europe/Madrid'),
      'Malaga': ((36.7213, -4.4214), 'Europe/Madrid'),
      'Ceuta': ((35.8883, -5.3531), 'Africa/Ceuta'),
      'Melilla': ((35.2919, -2.9373), 'Africa/Ceuta'),
      'Faroe (Torshavn)': ((62.0107, -6.7741), 'Atlantic/Faroe'),
      'Hebron': ((31.5320, 35.0998), 'Asia/Hebron'),
      'Ramallah': ((31.9038, 35.2034), 'Asia/Hebron'),
      'Nablus': ((32.2211, 35.2544), 'Asia/Hebron'),
      'Gibraltar': ((36.1408, -5.3536), 'Europe/Gibraltar'),
    };
    cases.forEach((name, c) {
      test('$name -> ${c.$2}', () {
        expect(TimezoneResolver.fromCoordinates(c.$1.$1, c.$1.$2), c.$2);
      });
    });

    test('neighbours outside the overrides are not swallowed', () {
      final neighbours = <String, ((double, double), String)>{
        'Faro (Portugal)': ((37.0194, -7.9322), 'Europe/Lisbon'),
        'Tangier': ((35.7595, -5.8330), 'Africa/Casablanca'),
        'Fnideq (MA, south of Ceuta)': (
          (35.8460, -5.3540),
          'Africa/Casablanca',
        ),
        'Nador (MA, south of Melilla)': (
          (35.1680, -2.9280),
          'Africa/Casablanca',
        ),
        'Fez': ((34.0333, -5.0000), 'Africa/Casablanca'),
        'Tunis': ((36.8190, 10.1658), 'Africa/Tunis'),
        'Tripoli (Libya)': ((32.8872, 13.1913), 'Africa/Tripoli'),
        'Palma': ((39.5696, 2.6502), 'Europe/Madrid'),
        'Madrid': ((40.4168, -3.7038), 'Europe/Madrid'),
        'Jerusalem': ((31.7683, 35.2137), 'Asia/Jerusalem'),
        'Gaza': ((31.5017, 34.4668), 'Asia/Gaza'),
        'Auckland': ((-36.8485, 174.7633), 'Pacific/Auckland'),
        'Longyearbyen': ((78.2232, 15.6267), 'Arctic/Longyearbyen'),
        'Lerwick (Shetland)': ((60.1550, -1.1450), 'Europe/London'),
      };
      neighbours.forEach((name, c) {
        expect(
          TimezoneResolver.fromCoordinates(c.$1.$1, c.$1.$2),
          c.$2,
          reason: name,
        );
      });
    });

    test('Algiers summer offset is +1, not Madrid +2', () {
      final july = DateTime.utc(2026, 7, 1, 12);
      final algiers = tz.TZDateTime.from(
        july,
        tz.getLocation(TimezoneResolver.fromCoordinates(36.7525, 3.0420)),
      );
      expect(algiers.timeZoneOffset, const Duration(hours: 1));
      final chatham = tz.TZDateTime.from(
        DateTime.utc(2026, 1, 15, 0),
        tz.getLocation(TimezoneResolver.fromCoordinates(-43.95, -176.5)),
      );
      // Chatham DST: +13:45 in January (Auckland would be +13:00).
      expect(chatham.timeZoneOffset, const Duration(hours: 13, minutes: 45));
    });
  });

  // Round-2 review: the whole-Algeria override polygon swallowed
  // eastern Morocco and Ghadames (Libya). The override is now only
  // the mis-assigned central-coast strip; every named city below is
  // pinned by coordinates, on both sides of every border approached.
  group('Algeria strip does not cross Morocco/Libya/Tunisia', () {
    final cases = <String, ((double, double), String)>{
      // Eastern Morocco: Africa/Casablanca, never Algiers.
      'Oujda': ((34.6867, -1.9114), 'Africa/Casablanca'),
      'Berkane': ((34.9200, -2.3200), 'Africa/Casablanca'),
      'Figuig': ((32.1167, -1.2333), 'Africa/Casablanca'),
      'Zagora': ((30.3300, -5.8400), 'Africa/Casablanca'),
      'Errachidia': ((31.9314, -4.4244), 'Africa/Casablanca'),
      'Jerada': ((34.3167, -2.1667), 'Africa/Casablanca'),
      'Bouarfa': ((32.5333, -1.9667), 'Africa/Casablanca'),
      'Merzouga': ((31.0994, -3.9783), 'Africa/Casablanca'),
      // Libya: Ghadames is Tripoli (+2), not Algiers (+1).
      'Ghadames (Libya)': ((30.1333, 9.5000), 'Africa/Tripoli'),
      'Nalut (Libya)': ((31.8667, 10.9833), 'Africa/Tripoli'),
      // Algerian coast, west to east (strip + library-correct).
      'Ghazaouet': ((35.1000, -1.8667), 'Africa/Algiers'),
      'Maghnia': ((34.8500, -1.7167), 'Africa/Algiers'),
      'Ain Temouchent': ((35.3000, -1.1333), 'Africa/Algiers'),
      'Mostaganem': ((35.9333, 0.0833), 'Africa/Algiers'),
      'Tenes': ((36.5167, 1.3167), 'Africa/Algiers'),
      'Cherchell': ((36.6033, 2.1917), 'Africa/Algiers'),
      'Tipaza': ((36.5897, 2.4478), 'Africa/Algiers'),
      'Boumerdes': ((36.7667, 3.4667), 'Africa/Algiers'),
      'Dellys': ((36.9167, 3.9167), 'Africa/Algiers'),
      'Tizi Ouzou': ((36.7167, 4.0500), 'Africa/Algiers'),
      'Bejaia': ((36.7500, 5.0833), 'Africa/Algiers'),
      'Jijel': ((36.8206, 5.7667), 'Africa/Algiers'),
      'Skikda': ((36.8667, 6.9000), 'Africa/Algiers'),
      'El Kala': ((36.8917, 8.4417), 'Africa/Algiers'),
      // Algerian inland, incl. just inside the strip's south edge.
      'Chlef': ((36.1647, 1.3317), 'Africa/Algiers'),
      'Ain Defla': ((36.2639, 1.9669), 'Africa/Algiers'),
      'Medea': ((36.2675, 2.7539), 'Africa/Algiers'),
      'Blida': ((36.4700, 2.8300), 'Africa/Algiers'),
      'Bouira': ((36.3742, 3.9025), 'Africa/Algiers'),
      'Setif': ((36.1900, 5.4100), 'Africa/Algiers'),
      'Biskra': ((34.8500, 5.7333), 'Africa/Algiers'),
      'El Oued': ((33.3683, 6.8639), 'Africa/Algiers'),
      'Ghardaia': ((32.4833, 3.6667), 'Africa/Algiers'),
      'Ouargla': ((31.9500, 5.3167), 'Africa/Algiers'),
      'Bechar': ((31.6167, -2.2167), 'Africa/Algiers'),
      'Adrar': ((27.8742, -0.2939), 'Africa/Algiers'),
      'In Salah': ((27.1933, 2.4833), 'Africa/Algiers'),
      'Tamanrasset': ((22.7850, 5.5228), 'Africa/Algiers'),
      'Djanet': ((24.5544, 9.4844), 'Africa/Algiers'),
      'Illizi': ((26.4833, 8.4667), 'Africa/Algiers'),
      'Tindouf': ((27.6742, -8.1478), 'Africa/Algiers'),
      // Tunisia neighbours stay Africa/Tunis.
      'Tabarka': ((36.9544, 8.7589), 'Africa/Tunis'),
      'Kasserine': ((35.1676, 8.8365), 'Africa/Tunis'),
      'Tozeur': ((33.9197, 8.1335), 'Africa/Tunis'),
      'Sfax': ((34.7406, 10.7603), 'Africa/Tunis'),
      'Ben Guerdane': ((33.1375, 11.2194), 'Africa/Tunis'),
      // North of the strip: Balearics stay Europe/Madrid.
      'Ibiza': ((38.9067, 1.4206), 'Europe/Madrid'),
    };
    cases.forEach((name, c) {
      test('$name -> ${c.$2}', () {
        expect(TimezoneResolver.fromCoordinates(c.$1.$1, c.$1.$2), c.$2);
      });
    });

    test('Ghadames offset is +2 (Tripoli), not +1 (Algiers)', () {
      final at = tz.TZDateTime.from(
        DateTime.utc(2026, 7, 1, 12),
        tz.getLocation(TimezoneResolver.fromCoordinates(30.1333, 9.5000)),
      );
      expect(at.timeZoneOffset, const Duration(hours: 2));
    });
  });

  group('West Bank complete, Israeli neighbours not swallowed', () {
    final cases = <String, ((double, double), String)>{
      'Bethlehem': ((31.7054, 35.2024), 'Asia/Hebron'),
      'Tulkarm': ((32.3100, 35.0300), 'Asia/Hebron'),
      'Qalqilya': ((32.1897, 34.9706), 'Asia/Hebron'),
      'Jericho': ((31.8611, 35.4611), 'Asia/Hebron'),
      'Salfit': ((32.0833, 35.1833), 'Asia/Hebron'),
      'Jenin': ((32.4600, 35.3000), 'Asia/Hebron'),
      // Inside Israel: Asia/Jerusalem, on every side of the boxes.
      'Jerusalem': ((31.7683, 35.2137), 'Asia/Jerusalem'),
      'Modiin': ((31.8969, 35.0103), 'Asia/Jerusalem'),
      'Beit Shemesh': ((31.7514, 34.9885), 'Asia/Jerusalem'),
      'Kfar Saba': ((32.1750, 34.9069), 'Asia/Jerusalem'),
      'Netanya': ((32.3215, 34.8532), 'Asia/Jerusalem'),
      'Tel Aviv': ((32.0853, 34.7818), 'Asia/Jerusalem'),
      'Haifa': ((32.7940, 34.9896), 'Asia/Jerusalem'),
      'Afula': ((32.6092, 35.2892), 'Asia/Jerusalem'),
      'Nazareth': ((32.7021, 35.2978), 'Asia/Jerusalem'),
      'Beersheba': ((31.2518, 34.7913), 'Asia/Jerusalem'),
      'Ashkelon': ((31.6688, 34.5743), 'Asia/Jerusalem'),
      'Eilat': ((29.5577, 34.9519), 'Asia/Jerusalem'),
      'Amman (Jordan)': ((31.9539, 35.9106), 'Asia/Amman'),
    };
    cases.forEach((name, c) {
      test('$name -> ${c.$2}', () {
        expect(TimezoneResolver.fromCoordinates(c.$1.$1, c.$1.$2), c.$2);
      });
    });
  });

  // Final closure (P2): the Spain south-coast polygon's south edge
  // cut across the Costa del Sol and its east edge across Almeria,
  // so the towns below resolved Africa/Algiers (an hour off in
  // summer) while Malaga/Estepona/Mojacar/Garrucha/Vera were
  // Madrid. South edge now runs offshore at ~36.30, east edge
  // offshore east of Carboneras; Moroccan neighbours across the
  // Alboran Sea must stay Africa/Casablanca and Melilla Ceuta.
  group('Costa del Sol + east Almeria coast -> Europe/Madrid', () {
    final spain = <String, (double, double)>{
      'Marbella': (36.5101, -4.8824),
      'Fuengirola': (36.5390, -4.6244),
      'Benalmadena': (36.5987, -4.5162),
      'Torremolinos': (36.6226, -4.4997),
      'Mijas': (36.5958, -4.6373),
      'Carboneras': (36.9969, -1.8964),
      'Agua Amarga': (36.9397, -1.9347),
      'Mojacar Playa': (37.1240, -1.8430),
      // Already Madrid before the fix; pinned so they stay so.
      'Malaga': (36.7213, -4.4214),
      'Estepona': (36.4280, -5.1448),
      'Mojacar': (37.1392, -1.8513),
      'Garrucha': (37.1786, -1.8214),
      'Vera': (37.2476, -1.8687),
      // Rest of the same coast, west to east.
      'Nerja': (36.7443, -3.8783),
      'Motril': (36.7447, -3.5186),
      'Cabo de Gata': (36.7217, -2.1944),
      'Aguilas': (37.4039, -1.5829),
    };
    spain.forEach((name, c) {
      test('$name -> Europe/Madrid', () {
        expect(TimezoneResolver.fromCoordinates(c.$1, c.$2), 'Europe/Madrid');
      });
    });

    final neighbours = <String, ((double, double), String)>{
      'Martil (MA)': ((35.6167, -5.2667), 'Africa/Casablanca'),
      'Al Hoceima (MA)': ((35.2517, -3.9372), 'Africa/Casablanca'),
      'Nador (MA)': ((35.1680, -2.9280), 'Africa/Casablanca'),
      'Saidia (MA)': ((35.0864, -2.2325), 'Africa/Casablanca'),
      'Tangier (MA)': ((35.7595, -5.8330), 'Africa/Casablanca'),
      'Tetouan (MA)': ((35.5780, -5.3680), 'Africa/Casablanca'),
      'Melilla': ((35.2919, -2.9373), 'Africa/Ceuta'),
      'Ceuta': ((35.8883, -5.3531), 'Africa/Ceuta'),
      // Algerian coast south-east of the widened east edge.
      'Ghazaouet (DZ)': ((35.1000, -1.8667), 'Africa/Algiers'),
      'Oran (DZ)': ((35.6969, -0.6331), 'Africa/Algiers'),
    };
    neighbours.forEach((name, c) {
      test('$name -> ${c.$2} (not swallowed)', () {
        expect(
          TimezoneResolver.fromCoordinates(c.$1.$1, c.$1.$2),
          c.$2,
          reason: name,
        );
      });
    });

    test('Marbella/Carboneras summer offset is +2, Martil +1', () {
      final july = DateTime.utc(2026, 7, 1, 12);
      for (final c in [(36.5101, -4.8824), (36.9969, -1.8964)]) {
        final at = tz.TZDateTime.from(
          july,
          tz.getLocation(TimezoneResolver.fromCoordinates(c.$1, c.$2)),
        );
        expect(at.timeZoneOffset, const Duration(hours: 2), reason: '$c');
      }
      final martil = tz.TZDateTime.from(
        july,
        tz.getLocation(TimezoneResolver.fromCoordinates(35.6167, -5.2667)),
      );
      expect(martil.timeZoneOffset, const Duration(hours: 1));
    });
  });

  group('every manual city resolves to its expected zone', () {
    const byCountry = <String, String>{
      'DZ': 'Africa/Algiers',
      'BH': 'Asia/Bahrain',
      'BD': 'Asia/Dhaka',
      'EG': 'Africa/Cairo',
      'FR': 'Europe/Paris',
      'DE': 'Europe/Berlin',
      'IQ': 'Asia/Baghdad',
      'JO': 'Asia/Amman',
      'KW': 'Asia/Kuwait',
      'LB': 'Asia/Beirut',
      'LY': 'Africa/Tripoli',
      'MA': 'Africa/Casablanca',
      'NL': 'Europe/Amsterdam',
      'NG': 'Africa/Lagos',
      'OM': 'Asia/Muscat',
      'PK': 'Asia/Karachi',
      'QA': 'Asia/Qatar',
      'SA': 'Asia/Riyadh',
      'SN': 'Africa/Dakar',
      'SD': 'Africa/Khartoum',
      'SY': 'Asia/Damascus',
      'TN': 'Africa/Tunis',
      'TR': 'Europe/Istanbul',
      'AE': 'Asia/Dubai',
      'GB': 'Europe/London',
      'YE': 'Asia/Aden',
    };
    const byCity = <String, String>{
      'AU:Brisbane': 'Australia/Brisbane',
      'AU:Melbourne': 'Australia/Melbourne',
      'AU:Perth': 'Australia/Perth',
      'AU:Sydney': 'Australia/Sydney',
      'CA:Calgary': 'America/Edmonton',
      'CA:Mississauga': 'America/Toronto',
      'CA:Montreal': 'America/Toronto',
      'CA:Ottawa': 'America/Toronto',
      'CA:Toronto': 'America/Toronto',
      'CA:Vancouver': 'America/Vancouver',
      'ID:Bandung': 'Asia/Jakarta',
      'ID:Jakarta': 'Asia/Jakarta',
      'ID:Makassar': 'Asia/Makassar',
      'ID:Medan': 'Asia/Jakarta',
      'ID:Surabaya': 'Asia/Jakarta',
      'ID:Yogyakarta': 'Asia/Jakarta',
      'MY:George Town': 'Asia/Kuala_Lumpur',
      'MY:Johor Bahru': 'Asia/Kuala_Lumpur',
      'MY:Kota Kinabalu': 'Asia/Kuching',
      'MY:Kuala Lumpur': 'Asia/Kuala_Lumpur',
      'PS:Gaza': 'Asia/Gaza',
      'PS:Hebron': 'Asia/Hebron',
      'PS:Nablus': 'Asia/Hebron',
      'PS:Ramallah': 'Asia/Hebron',
      'US:Chicago': 'America/Chicago',
      'US:Dearborn': 'America/Detroit',
      'US:Houston': 'America/Chicago',
      'US:Los Angeles': 'America/Los_Angeles',
      'US:New York': 'America/New_York',
      'US:Washington DC': 'America/New_York',
    };

    test('all cities covered and correct', () {
      var count = 0;
      for (final country in kCountries) {
        for (final city in country.cities) {
          count++;
          final expected =
              byCity['${country.code}:${city.name}'] ?? byCountry[country.code];
          expect(
            expected,
            isNotNull,
            reason:
                'no expected zone recorded for ${country.code}:${city.name}',
          );
          expect(
            TimezoneResolver.fromCoordinates(city.lat, city.lng),
            expected,
            reason: '${country.name} / ${city.name}',
          );
        }
      }
      expect(count, greaterThan(150));
    });
  });

  test('zone change for same coordinates invalidates prayer cache', () async {
    // App-update scenario: cache written under the old wrong zone
    // (Europe/Madrid for Algiers) must be dropped when the location
    // is next saved and resolves to Africa/Algiers.
    SharedPreferences.setMockInitialValues({
      TimezoneResolver.ianaTimezonePrefsKey: 'Europe/Madrid',
      PrayerCacheService.cacheKey: '{"stale":true}',
      PrayerCacheService.savedAtKey: 123,
    });
    await BackgroundRescheduleService.cacheLastLocation(
      36.7525,
      3.0420,
      manual: true,
    );
    final prefs = await SharedPreferences.getInstance();
    expect(
      prefs.getString(TimezoneResolver.ianaTimezonePrefsKey),
      'Africa/Algiers',
    );
    expect(prefs.getString(PrayerCacheService.cacheKey), isNull);
    expect(prefs.getInt(PrayerCacheService.savedAtKey), isNull);
  });
}
