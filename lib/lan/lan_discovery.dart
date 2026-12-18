import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'lan_config.dart';

class FoundServer {
  final String ip;
  final int port;
  final String shop;
  const FoundServer(this.ip, this.port, this.shop);
}

/// WiFi par main PC dhoondna (UDP broadcast). Router ne PC ko naya IP de diya ho to counter khud naya pata
/// le leta hai ([refreshHostIfMoved]).
class LanDiscovery {
  LanDiscovery._();

  static Future<List<FoundServer>> find({Duration wait = const Duration(seconds: 2)}) async {
    final out = <String, FoundServer>{};
    RawDatagramSocket? s;
    try {
      s = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
      s.broadcastEnabled = true;
      final sock = s;
      final sub = sock.listen((ev) {
        if (ev != RawSocketEvent.read) return;
        final dg = sock.receive();
        if (dg == null) return;
        final t = utf8.decode(dg.data, allowMalformed: true);
        if (!t.startsWith('HANNA_LAN!')) return;
        final Object? m;
        try {
          m = jsonDecode(t.substring('HANNA_LAN!'.length));
        } on FormatException {
          return; // kisi aur ka kharab jawab
        }
        if (m is! Map) return;
        final port = (m['port'] as num?)?.toInt() ?? LanConfig.defaultPort;
        out[dg.address.address] = FoundServer(dg.address.address, port, (m['shop'] ?? '').toString());
      });
      final msg = utf8.encode('HANNA_LAN?');
      for (var i = 0; i < 3; i++) {
        // Broadcast mana ho to send 0 lautata / SocketException — bahar wala catch khaali list deta hai.
        sock.send(msg, InternetAddress('255.255.255.255'), LanConfig.discoveryPort);
        await Future<void>.delayed(wait ~/ 3);
      }
      await sub.cancel();
    } catch (_) {
      // WiFi band / broadcast mana — khaali list.
    } finally {
      s?.close();
    }
    return out.values.toList();
  }

  /// `GET /lan/info` (password ke saath): dukaan ka naam + branch code. Ghalat password => null.
  static Future<Map<String, Object?>?> info(String host, int port, String key) async {
    final c = HttpClient()..connectionTimeout = const Duration(seconds: 5);
    try {
      final req = await c.getUrl(Uri.parse('http://$host:$port/lan/info')).timeout(const Duration(seconds: 6));
      req.headers.set(HttpHeaders.authorizationHeader, 'Bearer ${key.trim().toUpperCase()}');
      final res = await req.close().timeout(const Duration(seconds: 6));
      final body = await res.transform(utf8.decoder).join().timeout(const Duration(seconds: 6));
      if (res.statusCode == 403) return {'error': 'password'};
      if (res.statusCode != 200) return {'error': 'http ${res.statusCode}'};
      return Map<String, Object?>.from(jsonDecode(body) as Map);
    } catch (e) {
      return null;
    } finally {
      c.close(force: true);
    }
  }

  static int _lastRefresh = 0;

  /// Counter server tak na pohanche: (minute mein ek dafa) WiFi par dhoondo; usi password wala server mile to naya IP.
  static Future<bool> refreshHostIfMoved() async {
    if (LanConfig.mode != 'client') return false;
    final now = DateTime.now().millisecondsSinceEpoch;
    if (now - _lastRefresh < 60000) return false;
    _lastRefresh = now;
    for (final s in await find()) {
      if (s.ip == LanConfig.savedHost) continue;
      final i = await info(s.ip, s.port, LanConfig.key);
      if (i != null && i['error'] == null) {
        await LanConfig.updateHost(s.ip);
        return true;
      }
    }
    return false;
  }
}
