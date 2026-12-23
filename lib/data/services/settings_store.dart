import 'package:shared_preferences/shared_preferences.dart';

class PairingInfo {
  const PairingInfo(this.host, this.code);
  final String host;
  final String code;
}

/// Tiny wrapper around shared_preferences.
class SettingsStore {
  static Future<PairingInfo?> loadPairing() async {
    final prefs = await SharedPreferences.getInstance();
    final host = prefs.getString('pair_host');
    final code = prefs.getString('pair_code');
    if (host == null || code == null) return null;
    return PairingInfo(host, code);
  }

  static Future<void> savePairing(String host, String code) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('pair_host', host);
    await prefs.setString('pair_code', code);
  }

  static Future<String?> loadHostCode() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString('host_code');
  }

  static Future<void> saveHostCode(String code) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('host_code', code);
  }

  static Future<String?> getString(String key) async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(key);
  }

  static Future<void> setString(String key, String value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(key, value);
  }

  static Future<void> remove(String key) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(key);
  }
}
