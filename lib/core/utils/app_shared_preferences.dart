import 'package:shared_preferences/shared_preferences.dart';

class AppPreferences {
  static SharedPreferences? _cachedPrefs;

  static Future<void> init() async {
    _cachedPrefs = await SharedPreferences.getInstance();
  }

  static SharedPreferences get _prefs => _cachedPrefs!;

  static Future<double?> getDouble(String key) async {
    _cachedPrefs ??= await SharedPreferences.getInstance();
    try {
      return _prefs.getDouble(key);
    } catch (_) {
      return null; // corrupt/wrong-type stored value
    }
  }

  static Future<void> saveString(String key, String value) async {
    _cachedPrefs ??= await SharedPreferences.getInstance();
    await _prefs.setString(key, value);
  }

  static Future<String?> getString(String key) async {
    _cachedPrefs ??= await SharedPreferences.getInstance();
    try {
      return _prefs.getString(key);
    } catch (_) {
      return null;
    }
  }

  static Future<void> saveBool(String key, {required bool value}) async {
    _cachedPrefs ??= await SharedPreferences.getInstance();
    await _prefs.setBool(key, value);
  }

  static Future<bool?> getBool(String key) async {
    _cachedPrefs ??= await SharedPreferences.getInstance();
    try {
      return _prefs.getBool(key);
    } catch (_) {
      return null;
    }
  }

  static Future<void> remove(String key) async {
    _cachedPrefs ??= await SharedPreferences.getInstance();
    await _prefs.remove(key);
  }
}
