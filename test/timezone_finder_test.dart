import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mosques_app/core/data/cities_data.dart';
import 'package:mosques_app/core/services/background_reschedule_service.dart';
import 'package:mosques_app/core/services/notification_service.dart';
import 'package:mosques_app/core/services/prayer_cache_service.dart';
import 'package:mosques_app/core/utils/timezone_resolver.dart';
import 'package:mosques_app/features/more/views/licenses_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

// timezone_finder adoption integration tests. Accuracy fixtures are
// the ground-truth sets from the isolated evaluation
// (tz-finder-trial cases.json / extended_cases.json, documented per
// case there); they are NOT generated from finder output.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() => tz_data.initializeTimeZones());

  test('boundary dataset version is pinned to 2026f', () {
    expect(TimezoneResolver.boundaryDataVersion, '2026f');
  });

  test('hard set: 100 previously-problematic cases all resolve', () {
    const cases = <(String, double, double, String)>[
      ('Algiers', 36.7525, 3.042, 'Africa/Algiers'),
      ('Oran', 35.6969, -0.6331, 'Africa/Algiers'),
      ('Annaba', 36.9, 7.7667, 'Africa/Algiers'),
      ('Constantine', 36.365, 6.6147, 'Africa/Algiers'),
      ('Tlemcen', 34.8828, -1.3153, 'Africa/Algiers'),
      ('Chatham', -43.95, -176.5, 'Pacific/Chatham'),
      ('Almeria', 36.834, -2.4637, 'Europe/Madrid'),
      ('Malaga', 36.7213, -4.4214, 'Europe/Madrid'),
      ('Ceuta', 35.8883, -5.3531, 'Africa/Ceuta'),
      ('Melilla', 35.2919, -2.9373, 'Africa/Ceuta'),
      ('Faroe (Torshavn)', 62.0107, -6.7741, 'Atlantic/Faroe'),
      ('Hebron', 31.532, 35.0998, 'Asia/Hebron'),
      ('Ramallah', 31.9038, 35.2034, 'Asia/Hebron'),
      ('Nablus', 32.2211, 35.2544, 'Asia/Hebron'),
      ('Gibraltar', 36.1408, -5.3536, 'Europe/Gibraltar'),
      ('Faro (Portugal)', 37.0194, -7.9322, 'Europe/Lisbon'),
      ('Tangier', 35.7595, -5.833, 'Africa/Casablanca'),
      ('Fez', 34.0333, -5.0, 'Africa/Casablanca'),
      ('Tunis', 36.819, 10.1658, 'Africa/Tunis'),
      ('Tripoli (Libya)', 32.8872, 13.1913, 'Africa/Tripoli'),
      ('Palma', 39.5696, 2.6502, 'Europe/Madrid'),
      ('Madrid', 40.4168, -3.7038, 'Europe/Madrid'),
      ('Jerusalem', 31.7683, 35.2137, 'Asia/Jerusalem'),
      ('Gaza', 31.5017, 34.4668, 'Asia/Gaza'),
      ('Auckland', -36.8485, 174.7633, 'Pacific/Auckland'),
      ('Longyearbyen', 78.2232, 15.6267, 'Arctic/Longyearbyen'),
      ('Lerwick (Shetland)', 60.155, -1.145, 'Europe/London'),
      ('Oujda', 34.6867, -1.9114, 'Africa/Casablanca'),
      ('Berkane', 34.92, -2.32, 'Africa/Casablanca'),
      ('Figuig', 32.1167, -1.2333, 'Africa/Casablanca'),
      ('Zagora', 30.33, -5.84, 'Africa/Casablanca'),
      ('Errachidia', 31.9314, -4.4244, 'Africa/Casablanca'),
      ('Jerada', 34.3167, -2.1667, 'Africa/Casablanca'),
      ('Bouarfa', 32.5333, -1.9667, 'Africa/Casablanca'),
      ('Merzouga', 31.0994, -3.9783, 'Africa/Casablanca'),
      ('Ghadames (Libya)', 30.1333, 9.5, 'Africa/Tripoli'),
      ('Nalut (Libya)', 31.8667, 10.9833, 'Africa/Tripoli'),
      ('Ghazaouet', 35.1, -1.8667, 'Africa/Algiers'),
      ('Maghnia', 34.85, -1.7167, 'Africa/Algiers'),
      ('Ain Temouchent', 35.3, -1.1333, 'Africa/Algiers'),
      ('Mostaganem', 35.9333, 0.0833, 'Africa/Algiers'),
      ('Tenes', 36.5167, 1.3167, 'Africa/Algiers'),
      ('Cherchell', 36.6033, 2.1917, 'Africa/Algiers'),
      ('Tipaza', 36.5897, 2.4478, 'Africa/Algiers'),
      ('Boumerdes', 36.7667, 3.4667, 'Africa/Algiers'),
      ('Dellys', 36.9167, 3.9167, 'Africa/Algiers'),
      ('Tizi Ouzou', 36.7167, 4.05, 'Africa/Algiers'),
      ('Bejaia', 36.75, 5.0833, 'Africa/Algiers'),
      ('Jijel', 36.8206, 5.7667, 'Africa/Algiers'),
      ('Skikda', 36.8667, 6.9, 'Africa/Algiers'),
      ('El Kala', 36.8917, 8.4417, 'Africa/Algiers'),
      ('Chlef', 36.1647, 1.3317, 'Africa/Algiers'),
      ('Ain Defla', 36.2639, 1.9669, 'Africa/Algiers'),
      ('Medea', 36.2675, 2.7539, 'Africa/Algiers'),
      ('Blida', 36.47, 2.83, 'Africa/Algiers'),
      ('Bouira', 36.3742, 3.9025, 'Africa/Algiers'),
      ('Setif', 36.19, 5.41, 'Africa/Algiers'),
      ('Biskra', 34.85, 5.7333, 'Africa/Algiers'),
      ('El Oued', 33.3683, 6.8639, 'Africa/Algiers'),
      ('Ghardaia', 32.4833, 3.6667, 'Africa/Algiers'),
      ('Ouargla', 31.95, 5.3167, 'Africa/Algiers'),
      ('Bechar', 31.6167, -2.2167, 'Africa/Algiers'),
      ('Adrar', 27.8742, -0.2939, 'Africa/Algiers'),
      ('In Salah', 27.1933, 2.4833, 'Africa/Algiers'),
      ('Tamanrasset', 22.785, 5.5228, 'Africa/Algiers'),
      ('Djanet', 24.5544, 9.4844, 'Africa/Algiers'),
      ('Illizi', 26.4833, 8.4667, 'Africa/Algiers'),
      ('Tindouf', 27.6742, -8.1478, 'Africa/Algiers'),
      ('Tabarka', 36.9544, 8.7589, 'Africa/Tunis'),
      ('Kasserine', 35.1676, 8.8365, 'Africa/Tunis'),
      ('Tozeur', 33.9197, 8.1335, 'Africa/Tunis'),
      ('Sfax', 34.7406, 10.7603, 'Africa/Tunis'),
      ('Ben Guerdane', 33.1375, 11.2194, 'Africa/Tunis'),
      ('Ibiza', 38.9067, 1.4206, 'Europe/Madrid'),
      ('Bethlehem', 31.7054, 35.2024, 'Asia/Hebron'),
      ('Tulkarm', 32.31, 35.03, 'Asia/Hebron'),
      ('Qalqilya', 32.1897, 34.9706, 'Asia/Hebron'),
      ('Jericho', 31.8611, 35.4611, 'Asia/Hebron'),
      ('Salfit', 32.0833, 35.1833, 'Asia/Hebron'),
      ('Jenin', 32.46, 35.3, 'Asia/Hebron'),
      ('Modiin', 31.8969, 35.0103, 'Asia/Jerusalem'),
      ('Beit Shemesh', 31.7514, 34.9885, 'Asia/Jerusalem'),
      ('Kfar Saba', 32.175, 34.9069, 'Asia/Jerusalem'),
      ('Netanya', 32.3215, 34.8532, 'Asia/Jerusalem'),
      ('Tel Aviv', 32.0853, 34.7818, 'Asia/Jerusalem'),
      ('Haifa', 32.794, 34.9896, 'Asia/Jerusalem'),
      ('Afula', 32.6092, 35.2892, 'Asia/Jerusalem'),
      ('Nazareth', 32.7021, 35.2978, 'Asia/Jerusalem'),
      ('Beersheba', 31.2518, 34.7913, 'Asia/Jerusalem'),
      ('Ashkelon', 31.6688, 34.5743, 'Asia/Jerusalem'),
      ('Eilat', 29.5577, 34.9519, 'Asia/Jerusalem'),
      ('Amman (Jordan)', 31.9539, 35.9106, 'Asia/Amman'),
      ('Martil (MA)', 35.6167, -5.2667, 'Africa/Casablanca'),
      ('Al Hoceima (MA)', 35.2517, -3.9372, 'Africa/Casablanca'),
      ('Nador (MA)', 35.168, -2.928, 'Africa/Casablanca'),
      ('Saidia (MA)', 35.0864, -2.2325, 'Africa/Casablanca'),
      ('Tangier (MA)', 35.7595, -5.833, 'Africa/Casablanca'),
      ('Tetouan (MA)', 35.578, -5.368, 'Africa/Casablanca'),
      ('Ghazaouet (DZ)', 35.1, -1.8667, 'Africa/Algiers'),
      ('Oran (DZ)', 35.6969, -0.6331, 'Africa/Algiers'),
    ];
    expect(cases.length, 100);
    final misses = <String>[];
    for (final c in cases) {
      final r = TimezoneResolver.resolve(latitude: c.$2, longitude: c.$3);
      if (r.isFallback || r.zone != c.$4) misses.add('${c.$1}: ${r.zone}');
    }
    expect(misses, isEmpty, reason: misses.join('; '));
  });

  test('extended set: >=404/411 within acceptable sets', () {
    const cases = <(String, double, double, List<String>)>[
      ('worldwide', 30.0444, 31.2357, ['Africa/Cairo']),
      ('worldwide', 24.7136, 46.6753, ['Asia/Riyadh']),
      ('worldwide', 25.2048, 55.2708, ['Asia/Dubai']),
      ('worldwide', 25.2854, 51.531, ['Asia/Qatar']),
      ('worldwide', 29.3759, 47.9774, ['Asia/Kuwait']),
      ('worldwide', 33.3152, 44.3661, ['Asia/Baghdad']),
      ('worldwide', 33.5138, 36.2765, ['Asia/Damascus']),
      ('worldwide', 33.8938, 35.5018, ['Asia/Beirut']),
      ('worldwide', 31.9454, 35.9284, ['Asia/Amman']),
      ('worldwide', 39.9334, 32.8597, ['Europe/Istanbul']),
      ('worldwide', 35.6892, 51.389, ['Asia/Tehran']),
      ('worldwide', 34.5553, 69.2075, ['Asia/Kabul']),
      ('worldwide', 33.7294, 73.0931, ['Asia/Karachi']),
      ('worldwide', 28.6139, 77.209, ['Asia/Kolkata', 'Asia/Calcutta']),
      ('worldwide', 23.8103, 90.4125, ['Asia/Dhaka']),
      ('worldwide', 27.7103, 85.3222, ['Asia/Kathmandu', 'Asia/Katmandu']),
      ('worldwide', 6.9271, 79.8612, ['Asia/Colombo']),
      ('worldwide', 16.8409, 96.1735, ['Asia/Yangon', 'Asia/Rangoon']),
      ('worldwide', 13.7563, 100.5018, ['Asia/Bangkok']),
      ('worldwide', 3.139, 101.6869, ['Asia/Kuala_Lumpur']),
      ('worldwide', 1.3521, 103.8198, ['Asia/Singapore']),
      ('worldwide', 14.5995, 120.9842, ['Asia/Manila']),
      ('worldwide', 10.8231, 106.6297, ['Asia/Ho_Chi_Minh', 'Asia/Saigon']),
      ('worldwide', 39.9042, 116.4074, ['Asia/Shanghai']),
      ('worldwide', 43.8256, 87.6168, ['Asia/Urumqi']),
      ('worldwide', 22.3193, 114.1694, ['Asia/Hong_Kong']),
      ('worldwide', 25.033, 121.5654, ['Asia/Taipei']),
      ('worldwide', 35.6762, 139.6503, ['Asia/Tokyo']),
      ('worldwide', 37.5665, 126.978, ['Asia/Seoul']),
      ('worldwide', 39.0392, 125.7543, ['Asia/Pyongyang']),
      ('worldwide', 47.8864, 106.9057, ['Asia/Ulaanbaatar']),
      ('worldwide', 48.0056, 91.6419, ['Asia/Hovd']),
      ('worldwide', 43.222, 76.8512, ['Asia/Almaty']),
      ('worldwide', 41.2995, 69.2401, ['Asia/Tashkent']),
      ('worldwide', 42.8746, 74.5698, ['Asia/Bishkek']),
      ('worldwide', 38.5598, 68.787, ['Asia/Dushanbe']),
      ('worldwide', 37.9601, 58.3261, ['Asia/Ashgabat', 'Asia/Ashkhabad']),
      ('worldwide', 40.4093, 49.8671, ['Asia/Baku']),
      ('worldwide', 41.7151, 44.8271, ['Asia/Tbilisi']),
      ('worldwide', 40.1872, 44.5152, ['Asia/Yerevan']),
      ('worldwide', 51.5074, -0.1278, ['Europe/London']),
      ('worldwide', 53.3498, -6.2603, ['Europe/Dublin']),
      ('worldwide', 48.8566, 2.3522, ['Europe/Paris']),
      ('worldwide', 52.52, 13.405, ['Europe/Berlin']),
      ('worldwide', 40.4168, -3.7038, ['Europe/Madrid']),
      ('worldwide', 38.7223, -9.1393, ['Europe/Lisbon']),
      ('worldwide', 41.9028, 12.4964, ['Europe/Rome']),
      ('worldwide', 52.3676, 4.9041, ['Europe/Amsterdam']),
      ('worldwide', 50.8503, 4.3517, ['Europe/Brussels']),
      ('worldwide', 47.3769, 8.5417, ['Europe/Zurich']),
      ('worldwide', 48.2082, 16.3738, ['Europe/Vienna']),
      ('worldwide', 52.2297, 21.0122, ['Europe/Warsaw']),
      ('worldwide', 50.0755, 14.4378, ['Europe/Prague']),
      ('worldwide', 47.4979, 19.0402, ['Europe/Budapest']),
      ('worldwide', 37.9838, 23.7275, ['Europe/Athens']),
      ('worldwide', 59.3293, 18.0686, ['Europe/Stockholm']),
      ('worldwide', 59.9139, 10.7522, ['Europe/Oslo']),
      ('worldwide', 60.1699, 24.9384, ['Europe/Helsinki']),
      ('worldwide', 64.1466, -21.9426, ['Atlantic/Reykjavik']),
      ('worldwide', 50.4501, 30.5234, ['Europe/Kyiv', 'Europe/Kiev']),
      ('worldwide', 53.9006, 27.559, ['Europe/Minsk']),
      ('worldwide', 44.4268, 26.1025, ['Europe/Bucharest']),
      ('worldwide', 42.6977, 23.3219, ['Europe/Sofia']),
      ('worldwide', 44.8176, 20.4633, ['Europe/Belgrade']),
      ('worldwide', 45.815, 15.9819, ['Europe/Zagreb']),
      ('worldwide', 41.3275, 19.8187, ['Europe/Tirane']),
      ('worldwide', 43.8563, 18.4131, ['Europe/Sarajevo']),
      ('worldwide', 56.9496, 24.1052, ['Europe/Riga']),
      ('worldwide', 54.6872, 25.2797, ['Europe/Vilnius']),
      ('worldwide', 59.437, 24.7536, ['Europe/Tallinn']),
      ('worldwide', 33.5731, -7.5898, ['Africa/Casablanca']),
      ('worldwide', 36.8065, 10.1815, ['Africa/Tunis']),
      ('worldwide', 32.8966, 13.1797, ['Africa/Tripoli']),
      ('worldwide', 15.5007, 32.5599, ['Africa/Khartoum']),
      ('worldwide', 8.9806, 38.7578, ['Africa/Addis_Ababa']),
      ('worldwide', -1.2921, 36.8219, ['Africa/Nairobi']),
      ('worldwide', -6.7924, 39.2083, ['Africa/Dar_es_Salaam']),
      ('worldwide', 0.3476, 32.5825, ['Africa/Kampala']),
      ('worldwide', 6.5244, 3.3792, ['Africa/Lagos']),
      ('worldwide', 5.6037, -0.187, ['Africa/Accra']),
      ('worldwide', 14.7167, -17.4677, ['Africa/Dakar']),
      ('worldwide', 5.3599, -4.0083, ['Africa/Abidjan']),
      ('worldwide', -26.2041, 28.0473, ['Africa/Johannesburg']),
      ('worldwide', -33.9249, 18.4241, ['Africa/Johannesburg']),
      ('worldwide', -8.839, 13.2894, ['Africa/Luanda']),
      ('worldwide', -4.4419, 15.2663, ['Africa/Kinshasa']),
      ('worldwide', -11.6876, 27.5026, ['Africa/Lubumbashi']),
      ('worldwide', -18.9137, 47.5361, ['Indian/Antananarivo']),
      ('worldwide', -20.1609, 57.5012, ['Indian/Mauritius']),
      ('worldwide', 19.4326, -99.1332, ['America/Mexico_City']),
      ('worldwide', 14.6349, -90.5069, ['America/Guatemala']),
      ('worldwide', 23.1136, -82.3666, ['America/Havana']),
      ('worldwide', 4.711, -74.0721, ['America/Bogota']),
      ('worldwide', -12.0464, -77.0428, ['America/Lima']),
      ('worldwide', -33.4489, -70.6693, ['America/Santiago']),
      (
        'worldwide',
        -34.6037,
        -58.3816,
        ['America/Argentina/Buenos_Aires', 'America/Buenos_Aires'],
      ),
      (
        'worldwide',
        -31.4201,
        -64.1888,
        ['America/Argentina/Cordoba', 'America/Cordoba'],
      ),
      ('worldwide', -32.8895, -68.8458, ['America/Argentina/Mendoza']),
      ('worldwide', -34.9011, -56.1645, ['America/Montevideo']),
      ('worldwide', -25.2637, -57.5759, ['America/Asuncion']),
      ('worldwide', -16.4897, -68.1193, ['America/La_Paz']),
      ('worldwide', -0.1807, -78.4678, ['America/Guayaquil']),
      ('worldwide', 10.4806, -66.9036, ['America/Caracas']),
      ('worldwide', 64.1814, -51.6941, ['America/Nuuk', 'America/Godthab']),
      ('worldwide', -36.8485, 174.7633, ['Pacific/Auckland']),
      ('worldwide', -41.2865, 174.7762, ['Pacific/Auckland']),
      ('worldwide', -18.1248, 178.4501, ['Pacific/Fiji']),
      ('worldwide', -9.4438, 147.1803, ['Pacific/Port_Moresby']),
      ('worldwide', -6.2268, 155.577, ['Pacific/Bougainville']),
      ('worldwide', -22.2558, 166.45, ['Pacific/Noumea']),
      ('worldwide', -17.6797, -149.4068, ['Pacific/Tahiti']),
      ('worldwide', -8.9, -140.1, ['Pacific/Marquesas']),
      ('worldwide', -13.8507, -171.7514, ['Pacific/Apia']),
      ('worldwide', -21.1393, -175.2018, ['Pacific/Tongatapu']),
      ('worldwide', 1.8721, -157.4278, ['Pacific/Kiritimati']),
      ('worldwide', 1.4268, 173.0, ['Pacific/Tarawa']),
      ('worldwide', 7.1164, 171.2835, ['Pacific/Majuro']),
      ('worldwide', 7.5, 134.5833, ['Pacific/Palau']),
      ('worldwide', 4.1755, 73.5093, ['Indian/Maldives']),
      ('worldwide', -4.6791, 55.492, ['Indian/Mahe']),
      ('worldwide', -20.8789, 55.4481, ['Indian/Reunion']),
      ('worldwide', 37.7412, -25.6756, ['Atlantic/Azores']),
      ('worldwide', 32.6669, -16.9241, ['Atlantic/Madeira']),
      ('worldwide', 62.0107, -6.7741, ['Atlantic/Faroe', 'Atlantic/Faeroe']),
      ('worldwide', 78.2232, 15.6267, ['Arctic/Longyearbyen']),
      ('worldwide', -77.8419, 166.6863, ['Antarctica/McMurdo']),
      ('worldwide', -64.7742, -64.0539, ['Antarctica/Palmer']),
      ('worldwide', -72.0114, 2.535, ['Antarctica/Troll']),
      ('multizone', 40.7128, -74.006, ['America/New_York']),
      ('multizone', 41.8781, -87.6298, ['America/Chicago']),
      ('multizone', 39.7392, -104.9903, ['America/Denver']),
      ('multizone', 33.4484, -112.074, ['America/Phoenix']),
      ('multizone', 34.0522, -118.2437, ['America/Los_Angeles']),
      ('multizone', 61.2181, -149.9003, ['America/Anchorage']),
      ('multizone', 21.3099, -157.8581, ['Pacific/Honolulu']),
      ('multizone', 42.3314, -83.0458, ['America/Detroit']),
      (
        'multizone',
        39.7684,
        -86.1581,
        ['America/Indiana/Indianapolis', 'America/Indianapolis'],
      ),
      (
        'multizone',
        38.2527,
        -85.7585,
        ['America/Kentucky/Louisville', 'America/Louisville'],
      ),
      ('multizone', 43.615, -116.2023, ['America/Boise']),
      ('multizone', 58.3019, -134.4197, ['America/Juneau']),
      ('multizone', 64.5011, -165.4064, ['America/Nome']),
      ('multizone', 57.0531, -135.33, ['America/Sitka']),
      ('multizone', 55.1275, -131.5786, ['America/Metlakatla']),
      ('multizone', 51.88, -176.658, ['America/Adak']),
      ('multizone', 18.4655, -66.1057, ['America/Puerto_Rico']),
      ('multizone', 18.3419, -64.9307, ['America/St_Thomas']),
      ('multizone', 13.4443, 144.7937, ['Pacific/Guam']),
      ('multizone', 15.1778, 145.75, ['Pacific/Saipan']),
      ('multizone', -14.2756, -170.702, ['Pacific/Pago_Pago']),
      ('multizone', 19.3042, 166.647, ['Pacific/Wake']),
      ('multizone', 54.7104, 20.4522, ['Europe/Kaliningrad']),
      ('multizone', 55.7558, 37.6173, ['Europe/Moscow']),
      ('multizone', 53.1959, 50.1002, ['Europe/Samara']),
      ('multizone', 48.708, 44.5133, ['Europe/Volgograd']),
      ('multizone', 51.5924, 46.0348, ['Europe/Saratov']),
      ('multizone', 46.3497, 48.0408, ['Europe/Astrakhan']),
      ('multizone', 58.6035, 49.6678, ['Europe/Kirov']),
      ('multizone', 56.8389, 60.6454, ['Asia/Yekaterinburg']),
      ('multizone', 54.9885, 73.3242, ['Asia/Omsk']),
      ('multizone', 55.0084, 82.9357, ['Asia/Novosibirsk']),
      ('multizone', 53.3548, 83.7698, ['Asia/Barnaul']),
      ('multizone', 56.4977, 84.9744, ['Asia/Tomsk']),
      ('multizone', 53.7596, 87.1216, ['Asia/Novokuznetsk']),
      ('multizone', 56.0153, 92.8932, ['Asia/Krasnoyarsk']),
      ('multizone', 52.2864, 104.2807, ['Asia/Irkutsk']),
      ('multizone', 52.0339, 113.501, ['Asia/Chita']),
      ('multizone', 62.0355, 129.6755, ['Asia/Yakutsk']),
      ('multizone', 62.6569, 135.5536, ['Asia/Khandyga']),
      ('multizone', 43.1155, 131.8855, ['Asia/Vladivostok']),
      ('multizone', 64.5718, 143.2367, ['Asia/Ust-Nera']),
      ('multizone', 59.561, 150.8301, ['Asia/Magadan']),
      ('multizone', 46.9641, 142.7285, ['Asia/Sakhalin']),
      ('multizone', 67.4608, 153.7122, ['Asia/Srednekolymsk']),
      ('multizone', 53.0195, 158.6497, ['Asia/Kamchatka']),
      ('multizone', 64.7349, 177.5103, ['Asia/Anadyr']),
      ('multizone', -33.8688, 151.2093, ['Australia/Sydney']),
      ('multizone', -37.8136, 144.9631, ['Australia/Melbourne']),
      ('multizone', -27.4698, 153.0251, ['Australia/Brisbane']),
      ('multizone', -34.9285, 138.6007, ['Australia/Adelaide']),
      ('multizone', -12.4634, 130.8456, ['Australia/Darwin']),
      ('multizone', -31.9505, 115.8605, ['Australia/Perth']),
      ('multizone', -42.8821, 147.3272, ['Australia/Hobart']),
      ('multizone', -31.6756, 128.8842, ['Australia/Eucla']),
      ('multizone', -31.9539, 141.4539, ['Australia/Broken_Hill']),
      ('multizone', -31.5543, 159.0851, ['Australia/Lord_Howe']),
      ('multizone', -39.9269, 143.8667, ['Australia/Currie']),
      ('multizone', -20.45, 149.05, ['Australia/Lindeman']),
      ('multizone', -23.5505, -46.6333, ['America/Sao_Paulo']),
      ('multizone', -3.119, -60.0217, ['America/Manaus']),
      ('multizone', -9.9754, -67.8249, ['America/Rio_Branco']),
      ('multizone', -6.66, -69.87, ['America/Eirunepe']),
      ('multizone', -8.7608, -63.8999, ['America/Porto_Velho']),
      ('multizone', 2.8235, -60.6758, ['America/Boa_Vista']),
      ('multizone', -15.6014, -56.0979, ['America/Cuiaba']),
      ('multizone', -20.4697, -54.6201, ['America/Campo_Grande']),
      ('multizone', -1.4558, -48.4902, ['America/Belem']),
      ('multizone', -3.7319, -38.5267, ['America/Fortaleza']),
      ('multizone', -8.0476, -34.877, ['America/Recife']),
      ('multizone', -12.9714, -38.5014, ['America/Bahia']),
      ('multizone', -7.1911, -48.2072, ['America/Araguaina']),
      ('multizone', -2.4431, -54.7083, ['America/Santarem']),
      ('multizone', -3.8547, -32.4233, ['America/Noronha']),
      ('multizone', -9.6658, -35.7353, ['America/Maceio']),
      ('multizone', 43.6532, -79.3832, ['America/Toronto']),
      ('multizone', 49.2827, -123.1207, ['America/Vancouver']),
      ('multizone', 53.5461, -113.4938, ['America/Edmonton']),
      ('multizone', 49.8951, -97.1384, ['America/Winnipeg']),
      ('multizone', 44.6488, -63.5752, ['America/Halifax']),
      ('multizone', 47.5615, -52.7126, ['America/St_Johns']),
      ('multizone', 50.4452, -104.6189, ['America/Regina']),
      ('multizone', 50.2851, -107.7978, ['America/Swift_Current']),
      ('multizone', 60.7212, -135.0538, ['America/Whitehorse']),
      ('multizone', 64.06, -139.43, ['America/Dawson']),
      ('multizone', 62.454, -114.3718, ['America/Yellowknife']),
      ('multizone', 68.36, -133.72, ['America/Inuvik']),
      ('multizone', 63.7467, -68.517, ['America/Iqaluit']),
      ('multizone', 62.8085, -92.0853, ['America/Rankin_Inlet']),
      ('multizone', 74.6973, -94.8297, ['America/Resolute']),
      ('multizone', 48.758, -91.618, ['America/Atikokan']),
      ('multizone', 51.42, -57.12, ['America/Blanc-Sablon']),
      ('multizone', 49.1, -116.5167, ['America/Creston']),
      ('multizone', 58.805, -122.6972, ['America/Fort_Nelson']),
      ('multizone', 46.0878, -64.7782, ['America/Moncton']),
      ('multizone', 53.3197, -60.3264, ['America/Goose_Bay']),
      ('multizone', -6.2088, 106.8456, ['Asia/Jakarta']),
      ('multizone', -0.0263, 109.3425, ['Asia/Pontianak']),
      ('multizone', -5.1477, 119.4327, ['Asia/Makassar', 'Asia/Ujung_Pandang']),
      ('multizone', -2.5489, 140.7017, ['Asia/Jayapura']),
      ('multizone', -8.6705, 115.2126, ['Asia/Makassar']),
      (
        'multizone',
        43.222,
        76.8512,
        [
          'Asia/Almaty',
          'Asia/Qyzylorda',
          'Asia/Qostanay',
          'Asia/Aqtobe',
          'Asia/Atyrau',
          'Asia/Oral',
          'Asia/Aqtau',
        ],
      ),
      (
        'multizone',
        51.1694,
        71.4491,
        [
          'Asia/Almaty',
          'Asia/Qyzylorda',
          'Asia/Qostanay',
          'Asia/Aqtobe',
          'Asia/Atyrau',
          'Asia/Oral',
          'Asia/Aqtau',
        ],
      ),
      (
        'multizone',
        53.2144,
        63.6246,
        [
          'Asia/Almaty',
          'Asia/Qyzylorda',
          'Asia/Qostanay',
          'Asia/Aqtobe',
          'Asia/Atyrau',
          'Asia/Oral',
          'Asia/Aqtau',
        ],
      ),
      (
        'multizone',
        44.852,
        65.5092,
        [
          'Asia/Almaty',
          'Asia/Qyzylorda',
          'Asia/Qostanay',
          'Asia/Aqtobe',
          'Asia/Atyrau',
          'Asia/Oral',
          'Asia/Aqtau',
        ],
      ),
      (
        'multizone',
        50.2839,
        57.167,
        [
          'Asia/Almaty',
          'Asia/Qyzylorda',
          'Asia/Qostanay',
          'Asia/Aqtobe',
          'Asia/Atyrau',
          'Asia/Oral',
          'Asia/Aqtau',
        ],
      ),
      (
        'multizone',
        47.0945,
        51.9238,
        [
          'Asia/Almaty',
          'Asia/Qyzylorda',
          'Asia/Qostanay',
          'Asia/Aqtobe',
          'Asia/Atyrau',
          'Asia/Oral',
          'Asia/Aqtau',
        ],
      ),
      (
        'multizone',
        51.2278,
        51.3865,
        [
          'Asia/Almaty',
          'Asia/Qyzylorda',
          'Asia/Qostanay',
          'Asia/Aqtobe',
          'Asia/Atyrau',
          'Asia/Oral',
          'Asia/Aqtau',
        ],
      ),
      (
        'multizone',
        43.6411,
        51.1983,
        [
          'Asia/Almaty',
          'Asia/Qyzylorda',
          'Asia/Qostanay',
          'Asia/Aqtobe',
          'Asia/Atyrau',
          'Asia/Oral',
          'Asia/Aqtau',
        ],
      ),
      ('multizone', 40.4168, -3.7038, ['Europe/Madrid']),
      ('multizone', 28.1235, -15.4363, ['Atlantic/Canary']),
      ('multizone', 35.8894, -5.3213, ['Africa/Ceuta']),
      ('multizone', -36.8485, 174.7633, ['Pacific/Auckland']),
      ('multizone', -43.9535, -176.56, ['Pacific/Chatham']),
      ('multizone', 32.5149, -117.0382, ['America/Tijuana']),
      ('multizone', 23.2494, -106.4111, ['America/Mazatlan']),
      ('multizone', 28.6353, -106.0889, ['America/Chihuahua']),
      ('multizone', 21.1619, -86.8515, ['America/Cancun']),
      ('multizone', 20.9674, -89.5926, ['America/Merida']),
      ('multizone', 25.6866, -100.3161, ['America/Monterrey']),
      (
        'multizone',
        31.7386,
        -106.487,
        ['America/Ciudad_Juarez', 'America/Ojinaga'],
      ),
      ('multizone', -27.1127, -109.3497, ['Pacific/Easter']),
      ('multizone', -53.1638, -70.9171, ['America/Punta_Arenas']),
      ('multizone', -0.7392, -90.3035, ['Pacific/Galapagos']),
      ('multizone', 37.7412, -25.6756, ['Atlantic/Azores']),
      ('multizone', 32.6669, -16.9241, ['Atlantic/Madeira']),
      ('multizone', 64.1814, -51.6941, ['America/Nuuk', 'America/Godthab']),
      ('multizone', 70.4856, -21.9667, ['America/Scoresbysund']),
      ('multizone', 76.7667, -18.6667, ['America/Danmarkshavn']),
      ('multizone', 76.5312, -68.7032, ['America/Thule']),
      ('multizone', 48.8566, 2.3522, ['Europe/Paris']),
      ('multizone', 4.9227, -52.3135, ['America/Cayenne']),
      ('multizone', 14.6161, -61.0588, ['America/Martinique']),
      ('multizone', 16.2415, -61.5331, ['America/Guadeloupe']),
      ('multizone', -20.8789, 55.4481, ['Indian/Reunion']),
      ('multizone', -12.7806, 45.2278, ['Indian/Mayotte']),
      ('multizone', -22.2558, 166.45, ['Pacific/Noumea']),
      ('multizone', -17.6797, -149.4068, ['Pacific/Tahiti']),
      ('multizone', -49.35, 70.22, ['Indian/Kerguelen']),
      ('multizone', 48.0722, 114.535, ['Asia/Choibalsan']),
      ('disputed', 31.5326, 35.095, ['Asia/Hebron']),
      ('disputed', 31.9038, 35.2034, ['Asia/Hebron']),
      ('disputed', 32.2211, 35.2544, ['Asia/Hebron']),
      ('disputed', 32.461, 35.3, ['Asia/Hebron']),
      ('disputed', 31.7054, 35.2024, ['Asia/Hebron']),
      ('disputed', 31.8611, 35.4619, ['Asia/Hebron']),
      ('disputed', 32.105, 35.175, ['Asia/Jerusalem']),
      ('disputed', 31.777, 35.3, ['Asia/Jerusalem']),
      ('disputed', 31.932, 35.043, ['Asia/Jerusalem']),
      ('disputed', 31.7683, 35.2137, ['Asia/Jerusalem']),
      ('disputed', 31.5017, 34.4668, ['Asia/Gaza']),
      ('disputed', 31.3462, 34.303, ['Asia/Gaza']),
      ('disputed', 34.0837, 74.7973, ['Asia/Kolkata', 'Asia/Calcutta']),
      ('disputed', 32.7266, 74.857, ['Asia/Kolkata', 'Asia/Calcutta']),
      ('disputed', 34.1526, 77.5771, ['Asia/Kolkata', 'Asia/Calcutta']),
      ('disputed', 34.37, 73.4711, ['Asia/Karachi']),
      ('disputed', 35.9208, 74.3144, ['Asia/Karachi']),
      ('disputed', 44.9521, 34.1024, ['Europe/Simferopol', 'Europe/Moscow']),
      ('disputed', 44.6166, 33.5254, ['Europe/Simferopol', 'Europe/Moscow']),
      ('disputed', 45.3573, 36.4674, ['Europe/Simferopol', 'Europe/Moscow']),
      (
        'disputed',
        48.0028,
        37.8053,
        ['Europe/Kyiv', 'Europe/Kiev', 'Europe/Moscow'],
      ),
      (
        'disputed',
        48.574,
        39.3078,
        ['Europe/Kyiv', 'Europe/Kiev', 'Europe/Moscow'],
      ),
      ('disputed', 35.1856, 33.3823, ['Asia/Nicosia']),
      ('disputed', 35.2, 33.3833, ['Asia/Famagusta']),
      ('disputed', 35.125, 33.941, ['Asia/Famagusta']),
      ('disputed', 35.3364, 33.3192, ['Asia/Famagusta']),
      ('disputed', 34.7071, 33.0226, ['Asia/Nicosia']),
      ('disputed', 27.1253, -13.1625, ['Africa/El_Aaiun']),
      ('disputed', 23.6848, -15.957, ['Africa/El_Aaiun']),
      ('disputed', 26.7392, -11.6708, ['Africa/El_Aaiun']),
      ('disputed', -51.6977, -57.8517, ['Atlantic/Stanley']),
      ('disputed', 9.5624, 44.077, ['Africa/Mogadishu']),
      ('disputed', 42.6629, 21.1655, ['Europe/Belgrade']),
      ('disputed', 46.8403, 29.6433, ['Europe/Chisinau']),
      ('disputed', 43.0033, 41.0192, ['Asia/Tbilisi', 'Europe/Moscow']),
      ('disputed', 42.227, 43.97, ['Asia/Tbilisi', 'Europe/Moscow']),
      ('disputed', 39.8156, 46.7519, ['Asia/Baku', 'Asia/Yerevan']),
      ('disputed', 33.2667, 35.7667, ['Asia/Jerusalem', 'Asia/Damascus']),
      ('disputed', 33.1256, 35.8242, ['Asia/Damascus']),
      ('disputed', 21.87, 33.75, ['Africa/Cairo', 'Africa/Khartoum']),
      ('disputed', 51.4417, 4.9333, ['Europe/Brussels']),
      ('disputed', 51.4433, 4.9317, ['Europe/Amsterdam']),
      ('disputed', 47.6969, 8.6906, ['Europe/Busingen']),
      ('disputed', 42.4643, 1.98, ['Europe/Madrid']),
      ('disputed', 41.9022, 12.4539, ['Europe/Vatican']),
      ('disputed', 43.9421, 12.4578, ['Europe/San_Marino']),
      ('disputed', 43.7384, 7.4246, ['Europe/Monaco']),
      ('disputed', 42.5063, 1.5218, ['Europe/Andorra']),
      ('disputed', 36.1408, -5.3536, ['Europe/Gibraltar']),
      ('disputed', 35.8894, -5.3213, ['Africa/Ceuta']),
      ('disputed', 35.2919, -2.9373, ['Africa/Ceuta']),
      (
        'disputed',
        35.5,
        79.5,
        ['Asia/Kolkata', 'Asia/Calcutta', 'Asia/Shanghai', 'Asia/Urumqi'],
      ),
      ('borders', 31.7619, -106.485, ['America/Denver']),
      (
        'borders',
        31.7386,
        -106.487,
        ['America/Ciudad_Juarez', 'America/Ojinaga'],
      ),
      ('borders', 32.7157, -117.1611, ['America/Los_Angeles']),
      ('borders', 32.5149, -117.0382, ['America/Tijuana']),
      ('borders', 31.3404, -110.9343, ['America/Phoenix']),
      ('borders', 31.3086, -110.942, ['America/Hermosillo']),
      ('borders', 27.5306, -99.5075, ['America/Chicago']),
      ('borders', 27.4763, -99.5164, ['America/Matamoros']),
      ('borders', 25.93, -97.4842, ['America/Chicago']),
      ('borders', 25.869, -97.5027, ['America/Matamoros']),
      ('borders', 42.3314, -83.0458, ['America/Detroit']),
      ('borders', 42.3149, -83.0364, ['America/Toronto']),
      ('borders', 43.0896, -79.0849, ['America/Toronto']),
      ('borders', 42.8864, -78.8784, ['America/New_York']),
      ('borders', 41.5934, -87.3464, ['America/Chicago']),
      (
        'borders',
        41.6764,
        -86.252,
        ['America/Indiana/Indianapolis', 'America/Indianapolis'],
      ),
      ('borders', 46.4544, -90.1713, ['America/Menominee']),
      ('borders', 35.8797, -110.6062, ['America/Phoenix']),
      ('borders', 35.6814, -109.0548, ['America/Denver']),
      ('borders', 53.2783, -110.0057, ['America/Edmonton']),
      ('borders', 53.2783, -109.9857, ['America/Edmonton']),
      ('borders', 48.5734, 7.7521, ['Europe/Paris']),
      ('borders', 48.5733, 7.815, ['Europe/Berlin']),
      ('borders', 47.5596, 7.5886, ['Europe/Zurich']),
      ('borders', 47.5944, 7.6114, ['Europe/Berlin']),
      ('borders', 46.2044, 6.1432, ['Europe/Zurich']),
      ('borders', 46.1936, 6.2353, ['Europe/Paris']),
      ('borders', 34.6867, -1.9114, ['Africa/Casablanca']),
      ('borders', 34.8783, -1.315, ['Africa/Algiers']),
      ('borders', 30.1333, 9.5, ['Africa/Tripoli']),
      ('borders', 35.85, -5.35, ['Africa/Casablanca']),
      ('borders', 35.1681, -2.9335, ['Africa/Casablanca']),
      ('borders', 35.7595, -5.834, ['Africa/Casablanca']),
      ('borders', 36.0143, -5.6044, ['Europe/Madrid']),
      ('borders', 37.0194, -7.9322, ['Europe/Lisbon']),
      ('borders', 37.2144, -7.4064, ['Europe/Madrid']),
      ('borders', 37.1947, -7.4167, ['Europe/Lisbon']),
      ('borders', 39.5696, 2.6502, ['Europe/Madrid']),
      ('borders', 38.9067, 1.4206, ['Europe/Madrid']),
      ('borders', 36.7509, 5.0567, ['Africa/Algiers']),
      ('borders', 36.2021, 36.1606, ['Europe/Istanbul']),
      ('borders', 36.2021, 37.1343, ['Asia/Damascus']),
      ('borders', 37.0662, 37.3833, ['Europe/Istanbul']),
      ('borders', 36.7167, 37.1167, ['Europe/Istanbul']),
      ('borders', 29.5577, 34.9519, ['Asia/Jerusalem']),
      ('borders', 29.5267, 35.0078, ['Asia/Amman']),
      ('borders', 29.4925, 34.8969, ['Africa/Cairo']),
      ('borders', 31.287, 34.241, ['Africa/Cairo']),
      ('borders', 31.2969, 34.2539, ['Asia/Gaza']),
      ('borders', 27.0844, 93.6053, ['Asia/Kolkata', 'Asia/Calcutta']),
      ('borders', 26.4525, 87.2718, ['Asia/Kathmandu', 'Asia/Katmandu']),
      ('borders', 26.7271, 88.3953, ['Asia/Kolkata', 'Asia/Calcutta']),
      ('borders', 27.4728, 89.6393, ['Asia/Thimphu']),
      ('borders', 21.9162, 92.1517, ['Asia/Dhaka']),
      ('borders', 20.1462, 92.8983, ['Asia/Yangon', 'Asia/Rangoon']),
      ('borders', 16.712, 98.574, ['Asia/Bangkok']),
      ('borders', 16.69, 98.508, ['Asia/Yangon', 'Asia/Rangoon']),
      ('borders', 19.9105, 99.8406, ['Asia/Bangkok']),
      ('borders', 20.45, 99.8833, ['Asia/Yangon', 'Asia/Rangoon']),
      ('borders', 17.9757, 102.6331, ['Asia/Vientiane']),
      ('borders', 17.8783, 102.7413, ['Asia/Bangkok']),
      ('borders', -29.3167, 27.4833, ['Africa/Maseru']),
      ('borders', -29.0852, 26.1596, ['Africa/Johannesburg']),
      ('borders', -26.3054, 31.1367, ['Africa/Mbabane']),
      ('borders', -22.5609, 17.0658, ['Africa/Windhoek']),
      ('borders', -24.6282, 25.9231, ['Africa/Gaborone']),
      ('borders', -17.9318, 25.8252, ['Africa/Harare']),
      ('borders', -17.8419, 25.8544, ['Africa/Lusaka']),
      ('borders', -12.1642, 96.871, ['Indian/Cocos']),
      ('borders', -10.4475, 105.6904, ['Indian/Christmas']),
      ('borders', -7.3133, 72.4111, ['Indian/Chagos']),
      ('borders', -29.0408, 167.9547, ['Pacific/Norfolk']),
      ('borders', -31.5543, 159.0851, ['Australia/Lord_Howe']),
      ('borders', -8.9, -140.1, ['Pacific/Marquesas']),
      ('borders', -23.12, -134.97, ['Pacific/Gambier']),
      ('borders', -0.7392, -90.3035, ['Pacific/Galapagos']),
      ('borders', -27.1127, -109.3497, ['Pacific/Easter']),
      ('borders', -15.965, -5.7089, ['Atlantic/St_Helena']),
      ('borders', -7.9247, -14.3756, ['Atlantic/St_Helena']),
      ('borders', -54.28, -36.51, ['Atlantic/South_Georgia']),
      ('borders', -49.35, 70.22, ['Indian/Kerguelen']),
      ('borders', 71.0, -8.5, ['Arctic/Longyearbyen', 'Atlantic/Jan_Mayen']),
      ('borders', 69.6492, 18.9553, ['Europe/Oslo']),
      ('ocean', 0.0, -25.0, ['__NULL__']),
      ('ocean', 0.0, -150.0, ['__NULL__']),
      ('ocean', -20.0, 80.0, ['__NULL__']),
      ('ocean', -60.0, 90.0, ['__NULL__']),
      ('ocean', 89.0, 0.0, ['__NULL__']),
      ('ocean', 36.85, 3.04, ['Africa/Algiers', '__NULL__']),
      ('ocean', 31.5, 34.2, ['Asia/Gaza', '__NULL__']),
      ('ocean', 50.2, 0.5, ['Europe/London', 'Europe/Paris', '__NULL__']),
    ];
    expect(cases.length, 411);
    var ok = 0;
    final misses = <String>[];
    for (final c in cases) {
      final r = TimezoneResolver.resolve(latitude: c.$2, longitude: c.$3);
      final hit = r.isResolved
          ? c.$4.contains(r.zone)
          : r.reason == TimezoneFallbackReason.ocean &&
                c.$4.contains('__NULL__');
      if (hit) {
        ok++;
      } else {
        misses.add('${c.$1} ${r.zone} fallback=${r.isFallback}');
      }
    }
    // ignore: avoid_print
    print('extended acceptable: $ok/411 misses=$misses');
    // 407/411: retained West Bank polygon recovers 3 disputed cases
    // finder alone misses; remaining 4 are the documented name-only,
    // offset-identical cases (Currie/Hobart, Yellowknife/Edmonton,
    // Choibalsan/Ulaanbaatar, Jan Mayen/Oslo).
    expect(ok, 407, reason: misses.join('; '));
  });

  test('all manual cities resolve (no fallback, no null)', () {
    var count = 0;
    for (final country in kCountries) {
      for (final city in country.cities) {
        count++;
        final r = TimezoneResolver.resolve(
          latitude: city.lat,
          longitude: city.lng,
          isManual: true,
        );
        expect(r.isResolved, isTrue, reason: '${country.name}/${city.name}');
      }
    }
    expect(count, 175);
  });

  group('fallback chain', () {
    test('ocean is a normal flagged fallback to previous zone', () {
      final r = TimezoneResolver.resolve(
        latitude: 0,
        longitude: -25,
        previousCachedZone: 'Africa/Cairo',
      );
      expect(r.isFallback, isTrue);
      expect(r.reason, TimezoneFallbackReason.ocean);
      expect(r.source, TimezoneResolutionSource.previousCached);
      expect(r.zone, 'Africa/Cairo');
    });

    test('ocean without previous falls to device, still flagged', () {
      final r = TimezoneResolver.resolve(latitude: -20, longitude: 80);
      expect(r.isFallback, isTrue);
      expect(r.reason, TimezoneFallbackReason.ocean);
    });

    test('invalid coordinates never throw and never resolve', () {
      for (final (lat, lng) in [
        (double.nan, 31.0),
        (30.0, double.infinity),
        (91.0, 0.0),
        (0.0, 181.0),
        (0.0, 0.0),
      ]) {
        final r = TimezoneResolver.resolve(latitude: lat, longitude: lng);
        expect(r.isFallback, isTrue, reason: '$lat,$lng');
        expect(r.reason, TimezoneFallbackReason.invalidCoordinates);
      }
    });

    test('manual city never silently gets the device zone', () {
      final r = TimezoneResolver.resolve(
        latitude: 0,
        longitude: -25,
        isManual: true,
      );
      expect(r.isFallback, isTrue);
      expect(r.source, isNot(TimezoneResolutionSource.device));
      expect(r.zone, 'Etc/UTC');
      final withManual = TimezoneResolver.resolve(
        latitude: 0,
        longitude: -25,
        isManual: true,
        manualZone: 'Africa/Cairo',
      );
      expect(withManual.zone, 'Africa/Cairo');
      expect(withManual.source, TimezoneResolutionSource.manual);
    });

    test('corrupt previous zone is skipped, not returned', () {
      final r = TimezoneResolver.resolve(
        latitude: 0,
        longitude: -25,
        previousCachedZone: 'Not/AZone',
      );
      expect(r.zone, isNot('Not/AZone'));
      expect(r.isFallback, isTrue);
    });

    test('lat/lng order: Cairo resolves Cairo, swapped does not', () {
      expect(
        TimezoneResolver.fromCoordinates(30.0444, 31.2357),
        'Africa/Cairo',
      );
      // Asymmetric pair: Paris (lat 48.8566, lng 2.3522) vs the
      // swapped point, which is not in Europe/Paris.
      expect(TimezoneResolver.fromCoordinates(48.8566, 2.3522), 'Europe/Paris');
      expect(
        TimezoneResolver.fromCoordinates(2.3522, 48.8566),
        isNot('Europe/Paris'),
      );
    });

    test('fallback does not write cached zone or invalidate cache', () async {
      SharedPreferences.setMockInitialValues({
        TimezoneResolver.ianaTimezonePrefsKey: 'Africa/Cairo',
        PrayerCacheService.cacheKey: '{"keep":true}',
        PrayerCacheService.savedAtKey: 456,
      });
      await BackgroundRescheduleService.cacheLastLocation(
        0,
        -25,
        manual: false,
      );
      final prefs = await SharedPreferences.getInstance();
      expect(
        prefs.getString(TimezoneResolver.ianaTimezonePrefsKey),
        'Africa/Cairo',
      );
      expect(prefs.getString(PrayerCacheService.cacheKey), '{"keep":true}');
      expect(prefs.getInt(PrayerCacheService.savedAtKey), 456);
    });
  });

  test('UTC / Etc/UTC normalization', () {
    expect(TimezoneResolver.canonicalZoneName('UTC'), 'Etc/UTC');
    expect(TimezoneResolver.validatedZoneName('UTC'), 'Etc/UTC');
    expect(tz.getLocation('Etc/UTC').name, 'Etc/UTC');
    expect(
      TimezoneResolver.formatHhMm(DateTime.utc(2026, 1, 1, 12), 'UTC'),
      '12:00',
    );
  });

  test('link zone resolves via latest_all', () {
    expect(TimezoneResolver.validatedZoneName('Asia/Calcutta'), isNotNull);
    expect(TimezoneResolver.fromCoordinates(39.9334, 32.8597), isNotEmpty);
  });

  test('Algiers and former override regions resolve via finder', () {
    expect(TimezoneResolver.fromCoordinates(36.7525, 3.042), 'Africa/Algiers');
    expect(TimezoneResolver.fromCoordinates(-43.95, -176.5), 'Pacific/Chatham');
    expect(
      TimezoneResolver.fromCoordinates(62.0107, -6.7741),
      'Atlantic/Faroe',
    );
    expect(TimezoneResolver.fromCoordinates(35.8883, -5.3531), 'Africa/Ceuta');
    expect(TimezoneResolver.fromCoordinates(35.2919, -2.9373), 'Africa/Ceuta');
    expect(
      TimezoneResolver.fromCoordinates(36.1408, -5.3536),
      'Europe/Gibraltar',
    );
    expect(TimezoneResolver.fromCoordinates(36.7213, -4.4214), 'Europe/Madrid');
  });

  test('ODbL attribution is the exact required literal, incl. TZBB URL', () {
    // Independent literal — NOT derived from the constant — so
    // editing/shortening kTimezoneBoundaryAttribution (or
    // dropping the Timezone Boundary Builder URL from the
    // visible text) fails here instead of silently following.
    const requiredAttribution =
        'Time zone boundary data © OpenStreetMap contributors, '
        'available under the Open Database License (ODbL). '
        'Boundaries built by Timezone Boundary Builder '
        '(https://github.com/evansiroky/timezone-boundary-builder).';
    expect(kTimezoneBoundaryAttribution, requiredAttribution);
  });

  test('ODbL attribution registered in LicenseRegistry', () async {
    registerDataLicenses();
    final entries = await LicenseRegistry.licenses.toList();
    final text = entries
        .map(
          (e) =>
              '${e.packages.join(',')} ${e.paragraphs.map((p) => p.text).join(' ')}',
        )
        .join('\n');
    // Full literal again, not just the constant, so the registry
    // entry is pinned to the required wording independently.
    expect(
      text,
      contains(
        'Time zone boundary data © OpenStreetMap contributors, '
        'available under the Open Database License (ODbL). '
        'Boundaries built by Timezone Boundary Builder '
        '(https://github.com/evansiroky/timezone-boundary-builder).',
      ),
    );
    expect(text, contains('opendatacommons.org/licenses/odbl'));
    expect(text, contains('g.Watch Software'));
  });
  //
  test('flutter_local_notifications 21 service compiles/instantiates', () {
    expect(NotificationService.instance, isNotNull);
  });
}
