import 'package:sqflite/sqflite.dart';

import '../utils/loc.dart';
import 'app_database.dart';

/// BALANCE AUDIT TRAIL (v46): customer / supplier ke balance ki HAR tabdeeli ki ek line — kitna, baad mein kitna,
/// kyun (wajah), kis bill / payment se, kis user ne, kab. `BalanceWriter.add` khud likhta hai (koi aur nahi).
/// Sirf is device ki tabdeeliyan (sync nahi hota — doosre device ki apni list); purane din ka hisaab samajhne,
/// ghalti dhoondne aur dukaan daar ko jawab dene ke liye. Sirf jama hota hai, kabhi badla / mitaya nahi jata.
class BalanceAuditEntry {
  final int id;
  final bool isCustomer;
  final int partyId;
  final double delta;
  final double balanceAfter;
  final String reason;
  final String reference;
  final String username;
  final int createdAt;
  const BalanceAuditEntry({
    required this.id,
    required this.isCustomer,
    required this.partyId,
    required this.delta,
    required this.balanceAfter,
    required this.reason,
    required this.reference,
    required this.username,
    required this.createdAt,
  });

  factory BalanceAuditEntry.fromRow(Map<String, Object?> r) => BalanceAuditEntry(
        id: (r['id'] as num).toInt(),
        isCustomer: r['partyType'] == 'customer',
        partyId: (r['partyId'] as num?)?.toInt() ?? 0,
        delta: (r['delta'] as num?)?.toDouble() ?? 0,
        balanceAfter: (r['balanceAfter'] as num?)?.toDouble() ?? 0,
        reason: r['reason'] as String? ?? '',
        reference: r['reference'] as String? ?? '',
        username: r['username'] as String? ?? '',
        createdAt: (r['createdAt'] as num?)?.toInt() ?? 0,
      );
}

/// Wajah ke code (BalanceWriter ko callers yahi dete hain).
class BalanceReason {
  BalanceReason._();
  static const sale = 'sale';
  static const quickSale = 'quick_sale';
  static const purchase = 'purchase';
  static const purchaseHistory = 'purchase_change';
  static const payment = 'payment';
  static const khata = 'khata';
  static const returnUndo = 'return_undo';
  static const recycleRestore = 'recycle_restore';
  static const rent = 'rent';
  static const recalcFix = 'recalc_fix';
  static const manual = 'manual';

  /// PURE: screen par dikhane wala naam.
  static String label(String code) => switch (code) {
        sale => Loc.t('Sale / bill change', 'سیل / بل میں تبدیلی'),
        quickSale => Loc.t('Quick sale', 'فوری سیل'),
        purchase => Loc.t('Purchase', 'خریداری'),
        purchaseHistory => Loc.t('Purchase edit / return', 'خریداری میں تبدیلی / واپسی'),
        payment => Loc.t('Payment', 'ادائیگی'),
        khata => Loc.t('Khata entry', 'کھاتہ اندراج'),
        returnUndo => Loc.t('Return undone', 'واپسی منسوخ'),
        recycleRestore => Loc.t('Restored from Recycle Bin', 'ری سائیکل بن سے واپس'),
        rent => Loc.t('Shop rent', 'دکان کا کرایہ'),
        recalcFix => Loc.t('Balance check fix', 'بیلنس چیک درستی'),
        manual => Loc.t('Manual', 'دستی'),
        _ => code.isEmpty ? Loc.t('Other', 'دیگر') : code,
      };
}

class BalanceAuditRepository {
  BalanceAuditRepository._();
  static final BalanceAuditRepository instance = BalanceAuditRepository._();

  static const createSql = <String>[
    '''
      CREATE TABLE IF NOT EXISTS balance_audit (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        partyType TEXT NOT NULL,
        partyId INTEGER NOT NULL,
        delta REAL NOT NULL,
        balanceAfter REAL NOT NULL,
        reason TEXT NOT NULL DEFAULT '',
        reference TEXT NOT NULL DEFAULT '',
        username TEXT NOT NULL DEFAULT '',
        createdAt INTEGER NOT NULL
      )
    ''',
    'CREATE INDEX IF NOT EXISTS idx_balance_audit_party ON balance_audit(partyType, partyId, createdAt)',
  ];

  /// BalanceWriter ke andar (usi transaction mein).
  static Future<void> insert(
    DatabaseExecutor ex, {
    required bool customer,
    required int partyId,
    required double delta,
    required double balanceAfter,
    required String reason,
    required String reference,
    required String username,
    required int createdAt,
  }) =>
      ex.insert('balance_audit', {
        'partyType': customer ? 'customer' : 'supplier',
        'partyId': partyId,
        'delta': delta,
        'balanceAfter': balanceAfter,
        'reason': reason,
        'reference': reference,
        'username': username,
        'createdAt': createdAt,
      });

  /// Ek party ki tareekh (naya upar).
  Future<List<BalanceAuditEntry>> forParty({required bool customer, required int partyId, int limit = 500}) async {
    final db = await AppDatabase.instance.database;
    final rows = await db.query('balance_audit',
        where: 'partyType = ? AND partyId = ?',
        whereArgs: [customer ? 'customer' : 'supplier', partyId],
        orderBy: 'createdAt DESC, id DESC',
        limit: limit);
    return rows.map(BalanceAuditEntry.fromRow).toList();
  }
}
