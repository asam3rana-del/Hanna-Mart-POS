import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../services/error_log.dart';
import '../sync/branch_config_store.dart';
import 'lan_config.dart';
import 'lan_doc_store.dart';

/// Dukaan ke main PC par chalne wala sync server (WiFi / LAN). Counters ka [FirestoreRest] isi se wahi
/// REST baat karta hai jo cloud se karta — is liye sync ka saara hisaab (stock increment, last-write-wins,
/// tombstone) bilkul wahi rehta hai.
///
/// Raaste (sab ke liye `Authorization: Bearer <server password>`):
///  * `GET  /v1/projects/{p}/databases/(default)/documents/{col}/{id}`
///  * `POST /v1/projects/{p}/databases/(default)/documents:runQuery`
///  * `POST /v1/projects/{p}/databases/(default)/documents:commit`
///  * `POST /v1/projects/{p}/databases/(default)/documents/{col}`   (naya document, auto id)
///  * `GET  /lan/info`  — dukaan ka naam + branch code (counter jorte waqt)
///  * `GET  /lan/ping`  — bina password: server zinda hai?
/// UDP [LanConfig.discoveryPort] par "HANNA_LAN?" ka jawab — counters khud server dhoond lete hain.
class LanServer {
  LanServer._();
  static final LanServer instance = LanServer._();

  /// Tests: doosra server (jaise nakli "cloud").
  @visibleForTesting
  factory LanServer.separate() => LanServer._();

  HttpServer? _http;
  RawDatagramSocket? _udp;
  LanDocStore? _store;

  /// Status UI ke liye.
  final ValueNotifier<String> status = ValueNotifier('');
  final Map<String, int> _clientsSeen = {}; // ip => aakhri request (ms)

  /// Tests / Relay ke liye.
  LanDocStore? get store => _store;
  bool get running => _http != null;
  int? get boundPort => _http?.port;

  /// Pichle 2 minute mein jin counters ne baat ki.
  List<String> get recentClients {
    final now = DateTime.now().millisecondsSinceEpoch;
    return _clientsSeen.entries.where((e) => now - e.value < 120000).map((e) => e.key).toList()..sort();
  }

  /// Server ka password (tests apna dete hain).
  String Function() keyProvider = () => LanConfig.key;

  /// Dukaan ka naam (discovery / info) — app shuru par set.
  String Function() shopName = () => '';

  Future<void> start({int? port, LanDocStore? store, bool discovery = true}) async {
    if (_http != null) return;
    try {
      _store = store ?? _store ?? await LanDocStore.open();
      final srv = await HttpServer.bind(InternetAddress.anyIPv4, port ?? LanConfig.port, shared: true);
      srv.autoCompress = true;
      _http = srv;
      srv.listen(_handle, onError: (Object e, StackTrace st) => ErrorLog.note('lan server', e, st));
      if (discovery) await _startDiscovery();
      status.value = 'running';
    } catch (e, st) {
      ErrorLog.note('lan server start', e, st);
      status.value = 'error: $e';
      rethrow;
    }
  }

  Future<void> stop() async {
    final h = _http;
    _http = null;
    await h?.close(force: true);
    _udp?.close();
    _udp = null;
    status.value = 'stopped';
  }

  Future<void> _startDiscovery() async {
    try {
      final s = await RawDatagramSocket.bind(InternetAddress.anyIPv4, LanConfig.discoveryPort, reuseAddress: true);
      s.broadcastEnabled = true;
      s.listen((ev) {
        if (ev != RawSocketEvent.read) return;
        final dg = s.receive();
        if (dg == null) return;
        if (utf8.decode(dg.data, allowMalformed: true).trim() != 'HANNA_LAN?') return;
        final reply = 'HANNA_LAN!${jsonEncode({'port': _http?.port ?? LanConfig.port, 'shop': shopName()})}';
        s.send(utf8.encode(reply), dg.address, dg.port);
      });
      _udp = s;
    } catch (e, st) {
      // Discovery na chale to bhi server chalta rahe (counter par IP haath se likh sakte hain).
      ErrorLog.note('lan discovery bind', e, st);
    }
  }

  // ------------------------------------------------------------ http

  Future<void> _handle(HttpRequest req) async {
    final res = req.response;
    try {
      _clientsSeen[req.connectionInfo?.remoteAddress.address ?? '?'] = DateTime.now().millisecondsSinceEpoch;
      final segs = req.uri.pathSegments;
      if (segs.length == 2 && segs[0] == 'lan' && segs[1] == 'ping') {
        return await _json(res, 200, {'hanna': true, 'app': 'Hanna Mart'});
      }
      final auth = req.headers.value(HttpHeaders.authorizationHeader) ?? '';
      final key = keyProvider();
      if (key.isEmpty || auth != 'Bearer $key') {
        return await _error(res, 403, 'PERMISSION_DENIED', 'Wrong WiFi server password');
      }
      if (segs.length == 2 && segs[0] == 'lan' && segs[1] == 'info') {
        return await _json(res, 200, {
          'app': 'Hanna Mart',
          'shop': shopName(),
          'branch': BranchConfigStore.current,
          'serverTime': DateTime.now().millisecondsSinceEpoch,
        });
      }
      final store = _store;
      if (store == null) return await _error(res, 503, 'UNAVAILABLE', 'store not open');
      // /v1/projects/{p}/databases/(default)/documents[:op][/col[/id]]
      if (segs.length < 6 || segs[0] != 'v1' || segs[1] != 'projects' || segs[3] != 'databases') {
        return await _error(res, 404, 'NOT_FOUND', 'unknown path');
      }
      final project = segs[2];
      final docsSeg = segs[5];
      final rest = segs.sublist(6);
      final body = req.method == 'POST' ? await utf8.decoder.bind(req).join() : '';
      if (req.method == 'POST' && docsSeg == 'documents:runQuery') {
        final q = (jsonDecode(body) as Map)['structuredQuery'] as Map? ?? const {};
        final from = (q['from'] as List?)?.cast<Map>() ?? const [];
        if (from.isEmpty) return await _error(res, 400, 'INVALID_ARGUMENT', 'no collection');
        final col = from.first['collectionId'].toString();
        final limit = q['limit'] is num ? (q['limit'] as num).toInt() : null;
        final docs = await store.query(col, q['where'], limit: limit);
        final now = DateTime.now().toUtc().toIso8601String();
        return await _json(res, 200, [
          for (final d in docs) {'document': d.toRestJson(project), 'readTime': now},
          if (docs.isEmpty) {'readTime': now},
        ]);
      }
      if (req.method == 'POST' && docsSeg == 'documents:commit') {
        final writes = ((jsonDecode(body) as Map)['writes'] as List?) ?? const [];
        final t = await store.commit(writes);
        return await _json(res, 200, {
          'writeResults': [for (final _ in writes) {'updateTime': t}],
          'commitTime': t,
        });
      }
      if (docsSeg != 'documents') return await _error(res, 404, 'NOT_FOUND', 'unknown op $docsSeg');
      if (req.method == 'GET' && rest.length == 2) {
        final d = await store.get(rest[0], rest[1]);
        if (d == null) return await _error(res, 404, 'NOT_FOUND', 'No document to get');
        return await _json(res, 200, d.toRestJson(project));
      }
      if (req.method == 'POST' && rest.length == 1) {
        final fields = Map<String, Object?>.from(((jsonDecode(body) as Map)['fields'] as Map?) ?? {});
        final id = 'auto-${DateTime.now().microsecondsSinceEpoch}';
        await store.commit([
          {
            'update': {'name': 'projects/$project/databases/(default)/documents/${rest[0]}/$id', 'fields': fields}
          }
        ]);
        return await _json(res, 200, {'name': 'projects/$project/databases/(default)/documents/${rest[0]}/$id', 'fields': fields});
      }
      return await _error(res, 404, 'NOT_FOUND', 'unknown path');
    } on LanStoreError catch (e) {
      return await _error(res, e.http, e.status, e.message);
    } on FormatException catch (e) {
      return await _error(res, 400, 'INVALID_ARGUMENT', 'bad json: ${e.message}');
    } catch (e, st) {
      ErrorLog.note('lan server request', e, st);
      return await _error(res, 500, 'INTERNAL', '$e');
    }
  }

  Future<void> _json(HttpResponse res, int status, Object body) async {
    res.statusCode = status;
    res.headers.contentType = ContentType.json;
    res.write(jsonEncode(body));
    await res.close();
  }

  Future<void> _error(HttpResponse res, int http, String status, String message) =>
      _json(res, http, {
        'error': {'code': http, 'status': status, 'message': message}
      });

  /// Is PC ke WiFi / LAN IP (counter par yahi likhna hota hai).
  static Future<List<String>> localIps() async {
    try {
      final list = await NetworkInterface.list(type: InternetAddressType.IPv4, includeLoopback: false);
      final out = <String>[];
      for (final i in list) {
        for (final a in i.addresses) {
          if (!a.isLoopback && !a.address.startsWith('169.254.')) out.add(a.address);
        }
      }
      // 192.168.x.x pehle (ghar / dukaan ka router).
      out.sort((a, b) => (b.startsWith('192.168.') ? 1 : 0) - (a.startsWith('192.168.') ? 1 : 0));
      return out;
    } catch (_) {
      return const [];
    }
  }
}
