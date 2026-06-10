import 'package:shared_preferences/shared_preferences.dart';

class AppPreferences {
  static SharedPreferences? _cachedPrefs;

  static Future<void> init() async {
    _cachedPrefs = await SharedPreferences.getInstance();
  }

  static SharedPreferences get _prefs => _cachedPrefs!;

  static Future<void> saveDouble(String key, double value) async {
    _cachedPrefs ??= await SharedPreferences.getInstance();
    await _prefs.setDouble(key, value);
  }

  static Future<double?> getDouble(String key) async {
    _cachedPrefs ??= await SharedPreferences.getInstance();
    return _prefs.getDouble(key);
  }

  static Future<void> saveString(String key, String value) async {
    _cachedPrefs ??= await SharedPreferences.getInstance();
    await _prefs.setString(key, value);
  }

  static Future<String?> getString(String key) async {
    _cachedPrefs ??= await SharedPreferences.getInstance();
    return _prefs.getString(key);
  }

  static Future<void> saveBool(String key, {required bool value}) async {
    _cachedPrefs ??= await SharedPreferences.getInstance();
    await _prefs.setBool(key, value);
  }

  static Future<bool?> getBool(String key) async {
    _cachedPrefs ??= await SharedPreferences.getInstance();
    return _prefs.getBool(key);
  }

  static Future<void> remove(String key) async {
    _cachedPrefs ??= await SharedPreferences.getInstance();
    await _prefs.remove(key);
  }
}
