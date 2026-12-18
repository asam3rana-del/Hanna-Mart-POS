import 'dart:async';
import 'dart:convert';

import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../sync/firestore_rest.dart' show decodeValue;

/// Main PC ka "chhota Firestore": wahi documents (Firestore REST ki shakal mein fields) jo cloud par jate.
/// Counters ka sync code (RestSyncApi + FirestoreRest) bilkul wahi rehta hai — bas pata cloud ki jagah ye PC.
///
/// Jo Firestore REST hissa app istemal karti hai wahi yahan: document GET, `runQuery` (field filters, AND,
/// limit), `commit` (update + updateMask, delete, `currentDocument` preconditions, `increment` transform).
/// Har likhai par naya `updateTime` (barhta hua) — transaction ki preconditions isi se.
/// `seq` (barhta number) se Relay ko pata chalta hai kya cloud par bhejna baqi hai.
class LanDocStore {
  LanDocStore._(this._db, this._seq);
  final Database _db;
  int _seq;
  int _lastMicros = 0;

  static const fileName = 'hanna_lan_store.db';

  static Future<LanDocStore> open({String? path}) async {
    final file = path ?? p.join(await getDatabasesPath(), fileName);
    final db = await openDatabase(file, version: 1, onCreate: (db, _) async {
      await db.execute('CREATE TABLE docs(col TEXT NOT NULL, id TEXT NOT NULL, fields TEXT NOT NULL, '
          'branchId TEXT, updatedAt INTEGER, pushedAt INTEGER, updateTime TEXT NOT NULL, seq INTEGER NOT NULL, '
          'fromCloud INTEGER NOT NULL DEFAULT 0, PRIMARY KEY(col, id))');
      await db.execute('CREATE INDEX docs_upd ON docs(col, branchId, updatedAt)');
      await db.execute('CREATE INDEX docs_push ON docs(col, branchId, pushedAt)');
      await db.execute('CREATE INDEX docs_seq ON docs(seq)');
      await db.execute('CREATE TABLE meta(k TEXT PRIMARY KEY, v TEXT)');
    });
    final r = await db.rawQuery('SELECT COALESCE(MAX(seq),0) AS s FROM docs');
    return LanDocStore._(db, (r.first['s'] as num).toInt());
  }

  Future<void> close() => _db.close();

  int get seq => _seq;

  // ------------------------------------------------------------ meta

  Future<String?> meta(String k) async {
    final r = await _db.query('meta', where: 'k = ?', whereArgs: [k]);
    return r.isEmpty ? null : r.first['v'] as String?;
  }

  Future<void> setMeta(String k, String v) =>
      _db.insert('meta', {'k': k, 'v': v}, conflictAlgorithm: ConflictAlgorithm.replace);

  Future<int> count() async => (await _db.rawQuery('SELECT COUNT(*) AS c FROM docs')).first['c'] as int;

  // ------------------------------------------------------------ helpers

  /// Hamesha barhta hua waqt (ek hi microsecond mein do likhaiyan hon to bhi alag).
  String _nextUpdateTime() {
    var us = DateTime.now().toUtc().microsecondsSinceEpoch;
    if (us <= _lastMicros) us = _lastMicros + 1;
    _lastMicros = us;
    return DateTime.fromMicrosecondsSinceEpoch(us, isUtc: true).toIso8601String();
  }

  /// 'projects/x/databases/(default)/documents/col/id' => (col, id).
  static (String, String)? splitName(String name) {
    final i = name.indexOf('/documents/');
    final rest = i < 0 ? name : name.substring(i + '/documents/'.length);
    final j = rest.indexOf('/');
    if (j <= 0 || j == rest.length - 1) return null;
    return (rest.substring(0, j), rest.substring(j + 1));
  }

  static int? _intOf(Object? raw) {
    final v = decodeValue(raw);
    return v is num ? v.toInt() : null;
  }

  static String? _strOf(Object? raw) {
    final v = decodeValue(raw);
    return v is String ? v : null;
  }

  // Mutex: ek waqt mein ek commit (HTTP requests beech mein na ghusein).
  Future<void> _lock = Future.value();
  Future<T> _locked<T>(Future<T> Function() body) {
    final c = Completer<T>();
    final prev = _lock;
    _lock = c.future.then((_) {}, onError: (_) {});
    prev.whenComplete(() => body().then(c.complete, onError: c.completeError));
    return c.future;
  }

  // ------------------------------------------------------------ read

  Future<LanDoc?> get(String col, String id) async {
    final r = await _db.query('docs', where: 'col = ? AND id = ?', whereArgs: [col, id], limit: 1);
    return r.isEmpty ? null : LanDoc.fromRow(r.first);
  }

  /// `structuredQuery.where` (fieldFilter / compositeFilter AND) + limit.
  Future<List<LanDoc>> query(String col, Object? where, {int? limit}) async {
    final filters = <Map>[];
    void collect(Object? f) {
      if (f is! Map) return;
      if (f['compositeFilter'] is Map) {
        for (final x in ((f['compositeFilter'] as Map)['filters'] as List? ?? const [])) {
          collect(x);
        }
      } else if (f['fieldFilter'] is Map) {
        filters.add(f['fieldFilter'] as Map);
      } else if (f['unaryFilter'] is Map) {
        filters.add({'unary': f['unaryFilter']});
      }
    }

    collect(where);
    // Tez raasta: branchId / updatedAt / pushedAt indexed columns par.
    final sql = <String>['col = ?'];
    final args = <Object?>[col];
    String? orderCol;
    for (final f in filters) {
      final path = ((f['field'] as Map?)?['fieldPath'] ?? '').toString();
      final op = f['op']?.toString() ?? '';
      final v = decodeValue(f['value']);
      if (path == 'branchId' && op == 'EQUAL' && v is String) {
        sql.add('branchId = ?');
        args.add(v);
      } else if ((path == 'updatedAt' || path == 'pushedAt') && v is num) {
        const ops = {'GREATER_THAN': '>', 'GREATER_THAN_OR_EQUAL': '>=', 'LESS_THAN': '<', 'LESS_THAN_OR_EQUAL': '<='};
        final o = ops[op];
        if (o != null) {
          sql.add('$path $o ?');
          args.add(v);
          orderCol ??= path;
        }
      }
    }
    final rows = await _db.query('docs',
        where: sql.join(' AND '), whereArgs: args, orderBy: orderCol == null ? 'id' : '$orderCol, id');
    final out = <LanDoc>[];
    for (final r in rows) {
      final d = LanDoc.fromRow(r);
      if (filters.every((f) => _matches(d.fields, f))) {
        out.add(d);
        if (limit != null && out.length >= limit) break;
      }
    }
    return out;
  }

  static Object? _valueAt(Map fields, List<String> path) {
    Object? cur = fields;
    for (var i = 0; i < path.length; i++) {
      if (cur is! Map) return null;
      final raw = cur[path[i]];
      if (raw == null) return null;
      if (i == path.length - 1) return raw;
      cur = (raw is Map && raw['mapValue'] is Map) ? ((raw['mapValue'] as Map)['fields'] ?? {}) : null;
    }
    return null;
  }

  static int _cmp(Object? a, Object? b) {
    if (a is num && b is num) return a.compareTo(b);
    if (a is String && b is String) return a.compareTo(b);
    if (a is bool && b is bool) return (a ? 1 : 0) - (b ? 1 : 0);
    return '$a'.compareTo('$b');
  }

  static bool _sameType(Object? a, Object? b) =>
      (a is num && b is num) || (a is String && b is String) || (a is bool && b is bool) || (a == null && b == null);

  static bool _matches(Map fields, Map f) {
    if (f['unary'] is Map) {
      final u = f['unary'] as Map;
      final v = decodeValue(_valueAt(fields, splitPath(((u['field'] as Map?)?['fieldPath'] ?? '').toString())));
      switch (u['op']) {
        case 'IS_NULL':
          return v == null;
        case 'IS_NOT_NULL':
          return v != null;
      }
      return true;
    }
    final raw = _valueAt(fields, splitPath(((f['field'] as Map?)?['fieldPath'] ?? '').toString()));
    final want = decodeValue(f['value']);
    final op = f['op']?.toString() ?? '';
    if (raw == null) return false; // Firestore: field na ho to koi filter match nahi
    final have = decodeValue(raw);
    switch (op) {
      case 'EQUAL':
        return _sameType(have, want) && _cmp(have, want) == 0;
      case 'NOT_EQUAL':
        return !(_sameType(have, want) && _cmp(have, want) == 0);
      case 'GREATER_THAN':
        return _sameType(have, want) && _cmp(have, want) > 0;
      case 'GREATER_THAN_OR_EQUAL':
        return _sameType(have, want) && _cmp(have, want) >= 0;
      case 'LESS_THAN':
        return _sameType(have, want) && _cmp(have, want) < 0;
      case 'LESS_THAN_OR_EQUAL':
        return _sameType(have, want) && _cmp(have, want) <= 0;
      case 'IN':
        return want is List && want.any((w) => _sameType(have, w) && _cmp(have, w) == 0);
      case 'ARRAY_CONTAINS':
        return have is List && have.any((h) => _sameType(h, want) && _cmp(h, want) == 0);
    }
    return true;
  }

  /// "a.`b-c`.d" => [a, b-c, d].
  static List<String> splitPath(String path) {
    final out = <String>[];
    final b = StringBuffer();
    var inTick = false;
    for (var i = 0; i < path.length; i++) {
      final ch = path[i];
      if (inTick) {
        if (ch == r'\' && i + 1 < path.length) {
          b.write(path[++i]);
        } else if (ch == '`') {
          inTick = false;
        } else {
          b.write(ch);
        }
      } else if (ch == '`') {
        inTick = true;
      } else if (ch == '.') {
        out.add(b.toString());
        b.clear();
      } else {
        b.write(ch);
      }
    }
    out.add(b.toString());
    return out;
  }

  static void _setAt(Map<String, Object?> fields, List<String> path, Object? value) {
    var cur = fields;
    for (var i = 0; i < path.length - 1; i++) {
      final raw = cur[path[i]];
      Map<String, Object?> next;
      if (raw is Map && raw['mapValue'] is Map) {
        final mv = Map<String, Object?>.from(raw['mapValue'] as Map);
        next = Map<String, Object?>.from((mv['fields'] as Map?) ?? {});
        cur[path[i]] = {
          'mapValue': {'fields': next}
        };
      } else {
        next = <String, Object?>{};
        cur[path[i]] = {
          'mapValue': {'fields': next}
        };
      }
      cur = next;
    }
    if (value == null) {
      cur.remove(path.last);
    } else {
      cur[path.last] = value;
    }
  }

  // ------------------------------------------------------------ write

  /// Firestore `:commit` jaisa — sab ya kuch nahi. Precondition na mile => [LanStoreError] FAILED_PRECONDITION.
  Future<String> commit(List<Object?> writes, {bool fromCloud = false}) => _locked(() async {
        final pending = <String, LanDoc?>{}; // "col\u0000id" => naya haal (null = delete)
        Future<LanDoc?> current(String col, String id) async {
          final k = '$col\u0000$id';
          if (pending.containsKey(k)) return pending[k];
          return get(col, id);
        }

        final commitTime = _nextUpdateTime();
        for (final w in writes) {
          if (w is! Map) throw const LanStoreError('INVALID_ARGUMENT', 'bad write');
          final String name;
          final isDelete = w['delete'] != null;
          if (isDelete) {
            name = w['delete'].toString();
          } else if (w['update'] is Map) {
            name = ((w['update'] as Map)['name'] ?? '').toString();
          } else {
            throw const LanStoreError('INVALID_ARGUMENT', 'only update / delete writes are supported');
          }
          final cid = splitName(name);
          if (cid == null) throw LanStoreError('INVALID_ARGUMENT', 'bad document name: $name');
          final (col, id) = cid;
          final cur = await current(col, id);
          final pre = w['currentDocument'];
          if (pre is Map) {
            if (pre.containsKey('exists') && (pre['exists'] == true) != (cur != null)) {
              throw LanStoreError('FAILED_PRECONDITION', 'precondition (exists) failed: $col/$id');
            }
            if (pre['updateTime'] != null && (cur == null || cur.updateTime != pre['updateTime'].toString())) {
              throw LanStoreError('FAILED_PRECONDITION', 'precondition (updateTime) failed: $col/$id');
            }
          }
          if (isDelete) {
            pending['$col\u0000$id'] = null;
            continue;
          }
          final upd = w['update'] as Map;
          final newFields = Map<String, Object?>.from((upd['fields'] as Map?) ?? {});
          Map<String, Object?> fields;
          final mask = (w['updateMask'] as Map?)?['fieldPaths'];
          if (mask is List) {
            fields = cur == null ? <String, Object?>{} : jsonDecode(jsonEncode(cur.fields)) as Map<String, Object?>;
            for (final pth in mask) {
              final path = splitPath(pth.toString());
              _setAt(fields, path, _valueAt(newFields, path));
            }
          } else {
            fields = newFields;
          }
          final tr = w['updateTransforms'];
          if (tr is List) {
            for (final t in tr) {
              if (t is! Map) continue;
              final path = splitPath((t['fieldPath'] ?? '').toString());
              if (t['increment'] != null) {
                final inc = decodeValue(t['increment']);
                final old = decodeValue(_valueAt(fields, path));
                final base = old is num ? old : 0;
                final sum = (inc is num ? inc : 0) + base;
                final isInt = sum is int || (inc is int && (old is int || old == null));
                _setAt(fields, path,
                    isInt ? {'integerValue': sum.toInt().toString()} : {'doubleValue': sum.toDouble()});
              } else if (t['setToServerValue'] == 'REQUEST_TIME') {
                _setAt(fields, path, {'timestampValue': commitTime});
              }
            }
          }
          pending['$col\u0000$id'] = LanDoc(col, id, fields, commitTime, 0, fromCloud);
        }
        if (pending.isEmpty) return commitTime;
        await _db.transaction((txn) async {
          for (final e in pending.entries) {
            final parts = e.key.split('\u0000');
            final d = e.value;
            if (d == null) {
              await txn.delete('docs', where: 'col = ? AND id = ?', whereArgs: [parts[0], parts[1]]);
            } else {
              await txn.insert('docs', _row(d, ++_seq), conflictAlgorithm: ConflictAlgorithm.replace);
            }
          }
        });
        return commitTime;
      });

  Map<String, Object?> _row(LanDoc d, int seq) => {
        'col': d.col,
        'id': d.id,
        'fields': jsonEncode(d.fields),
        'branchId': _strOf(d.fields['branchId']),
        'updatedAt': _intOf(d.fields['updatedAt']),
        'pushedAt': _intOf(d.fields['pushedAt']),
        'updateTime': d.updateTime,
        'seq': seq,
        'fromCloud': d.fromCloud ? 1 : 0,
      };

  /// Cloud se aaya document (Relay): poora rakh do, `fromCloud` = wapas cloud na bheja jaye.
  Future<void> putFromCloud(String col, String id, Map<String, Object?> fields) => _locked(() async {
        final d = LanDoc(col, id, fields, _nextUpdateTime(), 0, true);
        await _db.insert('docs', _row(d, ++_seq), conflictAlgorithm: ConflictAlgorithm.replace);
      });

  /// [afterSeq] ke baad badle documents (sirf counters ke likhe — cloud se aaye nahi), seq ke hisaab se.
  Future<List<LanDoc>> changesSince(int afterSeq, {int limit = 300}) async {
    final rows = await _db.query('docs', where: 'seq > ? AND fromCloud = 0', whereArgs: [afterSeq], orderBy: 'seq', limit: limit);
    // skipCols wale bhi lautao (seq aage barhane ke liye) — Relay unhein cloud par nahi bhejta.
    return [for (final r in rows) LanDoc.fromRow(r)];
  }

  /// Jitne documents abhi cloud par jaane baqi (status ke liye).
  Future<int> pendingSince(int afterSeq) async =>
      (await _db.rawQuery('SELECT COUNT(*) AS c FROM docs WHERE seq > ? AND fromCloud = 0', [afterSeq])).first['c']
          as int;
}

class LanDoc {
  final String col;
  final String id;
  final Map<String, Object?> fields; // Firestore REST "Value" shakal
  final String updateTime;
  final int seq;
  final bool fromCloud;
  const LanDoc(this.col, this.id, this.fields, this.updateTime, this.seq, this.fromCloud);

  static LanDoc fromRow(Map<String, Object?> r) => LanDoc(
        r['col'] as String,
        r['id'] as String,
        Map<String, Object?>.from(jsonDecode(r['fields'] as String) as Map),
        r['updateTime'] as String,
        (r['seq'] as num).toInt(),
        r['fromCloud'] == 1,
      );

  /// Document kab ka hai (purana / naya mila kar dekhne ke liye).
  int get stamp {
    final a = decodeValue(fields['updatedAt']);
    final b = decodeValue(fields['pushedAt']);
    final x = a is num ? a.toInt() : 0;
    final y = b is num ? b.toInt() : 0;
    return x > y ? x : y;
  }

  Map<String, Object?> toRestJson(String project) => {
        'name': 'projects/$project/databases/(default)/documents/$col/$id',
        'fields': fields,
        'createTime': updateTime,
        'updateTime': updateTime,
      };
}

class LanStoreError implements Exception {
  final String status; // gRPC status jaisa: FAILED_PRECONDITION, INVALID_ARGUMENT ...
  final String message;
  const LanStoreError(this.status, this.message);
  int get http => status == 'FAILED_PRECONDITION' ? 400 : (status == 'NOT_FOUND' ? 404 : 400);
  @override
  String toString() => '[$status] $message';
}
