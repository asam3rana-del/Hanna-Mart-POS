import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../utils/command_parse.dart' show learnKey;
import 'error_log.dart';

/// HANNA AI ki seekhi hui baatein (is phone par): dukandar ne chip / list se jo sahi naam chuna, woh yaad —
/// agli dafa wahi galat suna hua lafz seedha sahi customer / item. "p:<suna>" => customer ka naam,
/// "i:<suna>" => item ka barcode. Sirf yahi phone (sync nahi); zyada se zyada [_max] yaadein (purani pehle hatti hain).
class AiMemory {
  AiMemory._();
  static const key = 'ai_memory_v1';
  static const _max = 600;
  static Map<String, String> _m = {};
  static bool _loaded = false;

  static Map<String, String> get all => Map.unmodifiable(_m);

  static Future<Map<String, String>> load() async {
    if (_loaded) return all;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(key);
      if (raw != null && raw.isNotEmpty) {
        _m = (jsonDecode(raw) as Map).map((k, v) => MapEntry('$k', '$v'));
      }
    } catch (e) {
      ErrorLog.note('ai memory load', e);
    }
    _loaded = true;
    return all;
  }

  static Future<void> rememberParty(String heard, String name) => _put('p:${learnKey(heard)}', name);
  static Future<void> rememberItem(String heard, String barcode) => _put('i:${learnKey(heard)}', barcode);

  static Future<void> _put(String k, String v) async {
    if (k.length <= 2 || v.trim().isEmpty) return;
    await load();
    _m.remove(k); // nayi yaad aakhir mein (purani pehle hatti hain)
    _m[k] = v;
    while (_m.length > _max) {
      _m.remove(_m.keys.first);
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(key, jsonEncode(_m));
    } catch (e) {
      ErrorLog.note('ai memory save', e);
    }
  }

  /// Settings / test: sab bhula do.
  static Future<void> clear() async {
    _m = {};
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(key);
    } catch (e) {
      ErrorLog.note('ai memory clear', e);
    }
  }
}
