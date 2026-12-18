import 'dart:math' as math;

import 'package:shared_preferences/shared_preferences.dart';

/// WiFi (LAN) sync ki settings — sirf is device ki (sync nahi hoti).
///
///  * `off`    — purana tareeqa: seedha cloud (Firebase).
///  * `server` — ye PC dukaan ka "main server" hai: counters isi se jurte hain; ye khud bhi apne server
///               (127.0.0.1) se sync karta hai, aur internet ho to sab kuch cloud tak pohanchata hai (LanRelay).
///  * `client` — ye counter hai: sync dukaan ke main PC se (WiFi par), cloud se nahi.
class LanConfig {
  LanConfig._();

  static const defaultPort = 8787;
  static const discoveryPort = 8788;

  static const _kMode = 'lan.mode';
  static const _kHost = 'lan.host';
  static const _kPort = 'lan.port';
  static const _kKey = 'lan.key';
  static const _kShop = 'lan.server_shop';

  static String _mode = 'off';
  static String _host = '';
  static int _port = defaultPort;
  static String _key = '';
  static String _serverShop = '';

  static String get mode => _mode;
  static bool get isServer => _mode == 'server';

  /// Sync LAN server se hoti hai (counter, ya main PC khud apne server se).
  static bool get isClient => _mode == 'server' || (_mode == 'client' && _host.isNotEmpty && _key.isNotEmpty);

  /// Server ka pata: main PC par khud 127.0.0.1.
  static String get host => isServer ? '127.0.0.1' : _host;
  static String get savedHost => _host;
  static int get port => _port;
  static String get key => _key;
  static String get serverShop => _serverShop;

  static String get baseUrl => 'http://$host:$port';

  static Future<void> init() async {
    try {
      final p = await SharedPreferences.getInstance();
      _mode = p.getString(_kMode) ?? 'off';
      if (!const {'off', 'server', 'client'}.contains(_mode)) _mode = 'off';
      _host = p.getString(_kHost) ?? '';
      _port = p.getInt(_kPort) ?? defaultPort;
      _key = p.getString(_kKey) ?? '';
      _serverShop = p.getString(_kShop) ?? '';
    } catch (_) {
      _mode = 'off';
    }
  }

  /// Ye PC main server bane. Pehli dafa naya password (key) banta hai; dobara wahi rehta hai.
  static Future<void> setServer({int? port}) async {
    final p = await SharedPreferences.getInstance();
    if (_key.isEmpty) _key = newKey();
    _mode = 'server';
    _port = port ?? _port;
    await p.setString(_kMode, _mode);
    await p.setString(_kKey, _key);
    await p.setInt(_kPort, _port);
  }

  static Future<void> setClient({required String host, required int port, required String key, String shop = ''}) async {
    final p = await SharedPreferences.getInstance();
    _mode = 'client';
    _host = host.trim();
    _port = port;
    _key = key.trim().toUpperCase();
    _serverShop = shop;
    await p.setString(_kMode, _mode);
    await p.setString(_kHost, _host);
    await p.setInt(_kPort, _port);
    await p.setString(_kKey, _key);
    await p.setString(_kShop, _serverShop);
  }

  /// Server ka IP badal gaya (router ne naya diya) — discovery ne naya dhoonda.
  static Future<void> updateHost(String host) async {
    if (_mode != 'client' || host == _host) return;
    _host = host;
    final p = await SharedPreferences.getInstance();
    await p.setString(_kHost, host);
  }

  /// Server ka naya password (purane counters ko dobara jorna hoga).
  static Future<void> regenerateKey() async {
    _key = newKey();
    final p = await SharedPreferences.getInstance();
    await p.setString(_kKey, _key);
  }

  static Future<void> setOff() async {
    final p = await SharedPreferences.getInstance();
    _mode = 'off';
    await p.setString(_kMode, _mode);
  }

  /// 8 harf, aasaan parhne wale (0/O, 1/I nahi).
  static String newKey() {
    const chars = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
    final r = math.Random.secure();
    return List.generate(8, (_) => chars[r.nextInt(chars.length)]).join();
  }

  /// Tests ke liye.
  static void setForTest({String mode = 'off', String host = '', int port = defaultPort, String key = ''}) {
    _mode = mode;
    _host = host;
    _port = port;
    _key = key;
  }
}
