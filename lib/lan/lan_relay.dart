import 'dart:async';

import 'package:flutter/foundation.dart';

import '../services/error_log.dart';
import '../sync/branch_config_store.dart';
import '../sync/cloud_config_store.dart';
import '../sync/firestore_rest.dart';
import '../sync/sync_pull_plan.dart' show pullCollections;
import '../sync/sync_types.dart' show heartbeatCollection, isNetworkError;
import 'lan_doc_store.dart';
import 'lan_server.dart';

/// Main PC: WiFi server ka data <-> cloud (Firebase). Internet ho to har minute:
///  * UP   — counters ne jo likha (seq ke baad, cloud se aaya nahi) cloud par (poora document).
///  * DOWN — cloud par kisi aur ne (jaise malik ka phone ghar se) badla ho to WiFi server mein, agar wo naya hai.
/// Faisla: jis document ka `updatedAt`/`pushedAt` bara wo rehta hai. Internet na ho to counters phir bhi
/// aapas mein WiFi par chalte rehte hain; internet aate hi sab cloud tak.
class LanRelay {
  LanRelay._();
  static final LanRelay instance = LanRelay._();

  FirestoreRest get _cloud => FirestoreRest.cloud;

  Timer? _timer;
  bool _busy = false;

  final ValueNotifier<String> status = ValueNotifier('');
  int lastOkAt = 0;
  int pendingUp = 0;

  static const _kUp = 'relay.upSeq';
  static const _kDown = 'relay.downSince';
  static const _kHb = 'relay.cloudHb';
  static const overlapMs = 5 * 60 * 1000;

  void start() {
    _timer ??= Timer.periodic(const Duration(minutes: 1), (_) => runOnce());
    Timer(const Duration(seconds: 10), runOnce);
  }

  void stop() {
    _timer?.cancel();
    _timer = null;
  }

  Future<void> runOnce() async {
    if (_busy) return;
    final store = LanServer.instance.store;
    if (store == null) return;
    _busy = true;
    try {
      await _run(store);
    } catch (e, st) {
      status.value = isNetworkError(e) ? 'offline' : 'error: $e';
      if (!isNetworkError(e)) ErrorLog.note('lan relay', e, st);
      pendingUp = await store.pendingSince(int.tryParse(await store.meta(_kUp) ?? '') ?? 0);
    } finally {
      _busy = false;
    }
  }

  Future<String> _hb(String branch) async {
    final d = await _cloud.getDoc(heartbeatCollection, branch);
    return d.exists ? '${d.data()?['at']}|${d.data()?['n']}' : '';
  }

  @visibleForTesting
  Future<void> runWith(LanDocStore store) => _run(store);

  Future<void> _run(LanDocStore store) async {
    final branch = BranchConfigStore.current;
    if (branch.trim().isEmpty || (FirestoreRest.testCloudBase == null && await CloudConfigStore.get() == null)) {
      status.value = 'cloud-off';
      return;
    }
    final project = await _cloud.projectId();

    // ---------------- UP
    var upSeq = int.tryParse(await store.meta(_kUp) ?? '') ?? 0;
    var pushed = 0;
    for (;;) {
      final batch = await store.changesSince(upSeq, limit: 300);
      if (batch.isEmpty) break;
      final writes = [
        for (final d in batch)
          if (d.col != heartbeatCollection)
            {
              'update': {'name': _cloud.docName(project, d.col, d.id), 'fields': d.fields}
            }
      ];
      if (writes.isNotEmpty) await _cloud.commit(writes);
      pushed += writes.length;
      upSeq = batch.last.seq;
      await store.setMeta(_kUp, '$upSeq');
    }
    final hbBefore = await _hb(branch);
    if (pushed > 0) {
      final w = _cloud.updateWrite(project, heartbeatCollection, branch,
          {'branchId': branch, 'at': DateTime.now().millisecondsSinceEpoch}, merge: true);
      w['updateTransforms'] = [
        {
          'fieldPath': 'n',
          'increment': {'integerValue': '1'},
        }
      ];
      await _cloud.commit([w]);
    }

    // ---------------- DOWN (cloud ka heartbeat badla ho tab hi — reads bachane ke liye)
    var lastHb = await store.meta(_kHb) ?? '';
    var hb = hbBefore;
    if (pushed > 0) {
      hb = await _hb(branch);
      // Beech mein sirf hamara apna bump: kisi aur ne kuch nahi likha => pull ki zaroorat nahi.
      if (hbBefore == lastHb) {
        lastHb = hb;
        await store.setMeta(_kHb, hb);
      }
    }
    final downSince = int.tryParse(await store.meta(_kDown) ?? '') ?? 0;
    var got = 0;
    if (hb != lastHb || downSince == 0) {
      final startedAt = DateTime.now().millisecondsSinceEpoch;
      final threshold = downSince > overlapMs ? downSince - overlapMs : 0;
      for (final col in pullCollections) {
        final seen = <String, RestDoc>{};
        for (final field in const ['updatedAt', 'pushedAt']) {
          for (final d in await _cloud.query(col, [
            RestFilter('branchId', 'EQUAL', branch),
            RestFilter(field, 'GREATER_THAN', threshold),
          ])) {
            seen[d.id] = d;
          }
        }
        for (final d in seen.values) {
          final raw = d.rawFields;
          if (raw == null) continue;
          final cloudDoc = LanDoc(col, d.id, raw, '', 0, true);
          final mine = await store.get(col, d.id);
          if (mine == null || cloudDoc.stamp > mine.stamp) {
            await store.putFromCloud(col, d.id, raw);
            got++;
          }
        }
      }
      await store.setMeta(_kDown, '$startedAt');
      await store.setMeta(_kHb, hb);
      if (got > 0) {
        // Counters ko batao ke naya data hai (unka heartbeat check).
        await store.commit([
          {
            'update': {
              'name': 'projects/lan/databases/(default)/documents/$heartbeatCollection/$branch',
              'fields': {
                'branchId': {'stringValue': branch},
                'at': {'integerValue': '${DateTime.now().millisecondsSinceEpoch}'},
              },
            },
            'updateMask': {
              'fieldPaths': ['branchId', 'at']
            },
            'updateTransforms': [
              {
                'fieldPath': 'n',
                'increment': {'integerValue': '1'}
              }
            ],
          }
        ], fromCloud: true);
      }
    }
    lastOkAt = DateTime.now().millisecondsSinceEpoch;
    pendingUp = 0;
    status.value = 'ok: up $pushed, down $got';
  }
}
