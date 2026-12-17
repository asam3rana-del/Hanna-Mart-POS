import 'package:sqflite/sqflite.dart';

import '../services/error_log.dart';
import '../services/session.dart';
import '../sync/sync_queue_helper.dart';
import 'balance_audit_repository.dart';

/// HISAAB KA EK HI DARWAZA: customer / supplier ka `balance` sirf yahan se badalta hai (Dec 2026).
///
/// Pehle 14 jagah apni apni SQL likhti thi. Ab sab yahin aati hain, is liye:
///  * ek hi qaida: `balance = balance + delta`, `dirty = 1`, (chaho to) `updatedAt`;
///  * sync ka `increment_balance` saath hi (jahan pehle jata tha);
///  * `NaN` / infinity raqam par transaction ruk jati hai — SQLite NaN ko NULL bana deta, khata kharab hota;
///  * har tabdeeli `balance_audit` mein (kitna, baad mein kitna, [reason], [reference], user, waqt) — v46.
///
/// Numbers / formulas NAHI badle — wahi SQL, wahi delta. Pehra-daar: `test/balance_writer_test.dart`
/// (lib mein kahin aur `SET balance` nahi).
class BalanceWriter {
  BalanceWriter._();

  /// [delta] jama karo. [touchAt] diya ho to `updatedAt` bhi (pehle jahan lagta tha wahin). [sync] = false sirf
  /// purane `addBalance` (tests) ke liye — baqi sab ka delta doosre devices tak jata hai.
  static Future<void> add(
    DatabaseExecutor ex, {
    required bool customer,
    required int partyId,
    required double delta,
    int? touchAt,
    bool sync = true,
    String reason = '',
    String reference = '',
  }) async {
    if (!delta.isFinite) {
      throw StateError('Balance ki raqam ghalat ($delta) — khata mehfooz rakhne ke liye kaam roka gaya.');
    }
    final table = customer ? 'customers' : 'suppliers';
    if (touchAt != null) {
      await ex.rawUpdate(
        'UPDATE $table SET balance = balance + ?, dirty = 1, updatedAt = ? WHERE id = ?',
        [delta, touchAt, partyId],
      );
    } else {
      await ex.rawUpdate('UPDATE $table SET balance = balance + ?, dirty = 1 WHERE id = ?', [delta, partyId]);
    }
    if (sync) await SyncQueueHelper.enqueueBalanceDelta(ex, customer: customer, partyId: partyId, delta: delta);
    // Audit trail (v46): har tabdeeli ki line. Audit likhne mein masla => paise ka kaam NAHI rukta, sirf Error log.
    try {
      final row = await ex.query(table, columns: ['balance'], where: 'id = ?', whereArgs: [partyId], limit: 1);
      if (row.isNotEmpty) {
        await BalanceAuditRepository.insert(
          ex,
          customer: customer,
          partyId: partyId,
          delta: delta,
          balanceAfter: (row.first['balance'] as num?)?.toDouble() ?? 0,
          reason: reason,
          reference: reference,
          username: Session.displayName.trim().isNotEmpty ? Session.displayName.trim() : (Session.username ?? ''),
          createdAt: touchAt ?? DateTime.now().millisecondsSinceEpoch,
        );
      }
    } catch (e, st) {
      ErrorLog.note('balance_audit.insert', e, st);
    }
  }
}
