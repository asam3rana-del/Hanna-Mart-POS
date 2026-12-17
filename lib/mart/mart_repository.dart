import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:sqflite/sqflite.dart';

import '../db/app_database.dart';
import '../db/user_repository.dart';
import '../services/error_log.dart';
import '../services/session.dart';
import '../sync/device_tag.dart';
import '../sync/sync_queue_helper.dart';
import 'loyalty.dart';
import 'mart_config.dart';
import 'offers.dart';

/// Hanna Mart ka sara data `app_settings` ki `mart:` keys mein (sync khud — SyncQueueHelper.martKeyPrefix):
///  * `mart:config`                 — MartConfig
///  * `mart:offer:<id>`             — MartOffer
///  * `mart:redeem:<tag>-<ms>`      — loyalty points istemal (kis gahak ne, kitne, kis bill par)
///  * `mart:counter:<deviceTag>`    — counter ka naam (Counter 1, Counter 2 ...)
///  * `mart:shift:<tag>-<ms>`       — shift / counter close
/// Naya Firestore collection ya rules nahi chahiye; Hanna POS ka sync jaisa hai waisa.
class MartRepository {
  MartRepository._();
  static final MartRepository instance = MartRepository._();

  /// Is waqt ki config (sale screen foran parhti hai). [loadConfig] se taaza.
  static final ValueNotifier<MartConfig> config = ValueNotifier(const MartConfig());

  Future<Database> get _db => AppDatabase.instance.database;

  Future<List<Map<String, Object?>>> _prefixRows(String prefix) async {
    final db = await _db;
    return db.query('app_settings', columns: ['key', 'value'], where: 'key LIKE ?', whereArgs: ['$prefix%']);
  }

  Future<void> _set(String key, String value) => UserRepository.instance.setSetting(key, value);

  // ------------------------------------------------------------------ config

  Future<MartConfig> loadConfig() async {
    try {
      final c = MartConfig.decode(await UserRepository.instance.getSetting(MartConfig.key));
      config.value = c;
      return c;
    } catch (e, st) {
      ErrorLog.note('mart config load', e, st);
      return config.value;
    }
  }

  Future<void> saveConfig(MartConfig c) async {
    var next = c;
    // Loyalty pehli dafa ON => aaj se points (purane bills par nahi).
    if (c.loyaltyOn && c.loyaltyStart <= 0) next = c.copyWith(loyaltyStart: DateTime.now().millisecondsSinceEpoch);
    await _set(MartConfig.key, next.encode());
    config.value = next;
  }

  // ------------------------------------------------------------------ offers

  Future<List<MartOffer>> offers({bool includeInactive = true}) async {
    final rows = await _prefixRows(MartOffer.keyPrefix);
    final list = [
      for (final r in rows)
        if (MartOffer.tryDecode((r['value'] as String?) ?? '') case final o? when !o.deleted) o,
    ];
    list.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    return includeInactive ? list : list.where((o) => o.active).toList();
  }

  Future<void> saveOffer(MartOffer o) => _set(o.key, o.copyWith(updatedAt: DateTime.now().millisecondsSinceEpoch).encode());

  Future<void> deleteOffer(MartOffer o) =>
      _set(o.key, o.copyWith(deleted: true, active: false, updatedAt: DateTime.now().millisecondsSinceEpoch).encode());

  static String newId() => '${DeviceTag.current}-${DateTime.now().millisecondsSinceEpoch}';

  // ------------------------------------------------------------------ loyalty

  /// Gahak ki cloud pehchaan (sab devices par ek) — redemption isi se judti hai.
  Future<String?> customerKey(DatabaseExecutor ex, int customerId) async {
    final rows = await ex.query('customers', where: 'id = ?', whereArgs: [customerId], limit: 1);
    if (rows.isEmpty) return null;
    return SyncQueueHelper.customerEntityId(rows.first);
  }

  /// [customerId] ke points (kamaye − istemal), [cfg] ke mutabiq.
  Future<LoyaltyBalance> loyaltyBalance(int customerId, MartConfig cfg) async {
    final db = await _db;
    final spentRows = await db.rawQuery(
      "SELECT COALESCE(SUM(s.total),0) - COALESCE((SELECT SUM(r.amount) FROM returns r WHERE r.type='sale' "
      "AND r.reference IN (SELECT invoice FROM sales WHERE customerId = ? AND status!='returned' AND createdAt >= ?)),0) AS spent "
      "FROM sales s WHERE s.customerId = ? AND s.status!='returned' AND s.createdAt >= ?",
      [customerId, cfg.loyaltyStart, customerId, cfg.loyaltyStart],
    );
    final spent = ((spentRows.first['spent'] as num?) ?? 0).toDouble();
    final key = await customerKey(db, customerId);
    var used = 0;
    if (key != null) {
      for (final r in await _prefixRows(LoyaltyRedeem.keyPrefix)) {
        final x = LoyaltyRedeem.tryDecode((r['value'] as String?) ?? '');
        if (x != null && x.customerKey == key && !x.cancelled) used += x.points;
      }
    }
    return LoyaltyBalance(earned: pointsFor(spent, cfg), used: used, spent: spent);
  }

  /// Bill save hone ke baad: [points] istemal likho (bill par chhoot pehle hi lag chuki).
  Future<void> recordRedeem({required int customerId, required int points, required String invoice, required double value}) async {
    if (points <= 0) return;
    final db = await _db;
    final key = await customerKey(db, customerId);
    if (key == null) return;
    final at = DateTime.now().millisecondsSinceEpoch;
    final r = LoyaltyRedeem(
      id: '${DeviceTag.current}-$at',
      customerKey: key,
      points: points,
      value: value,
      invoice: invoice,
      at: at,
      by: Session.displayName.isNotEmpty ? Session.displayName : (Session.username ?? ''),
    );
    await _set(r.key, r.encode());
  }

  /// Sab gahak jin ke paas points hain (Loyalty screen). Bara pehle.
  Future<List<(int id, String name, String phone, LoyaltyBalance bal)>> loyaltyBoard(MartConfig cfg) async {
    final db = await _db;
    final custs = await db.rawQuery(
      "SELECT DISTINCT c.id, c.name, c.phone FROM customers c JOIN sales s ON s.customerId = c.id "
      "WHERE s.status!='returned' AND s.createdAt >= ?",
      [cfg.loyaltyStart],
    );
    final out = <(int, String, String, LoyaltyBalance)>[];
    for (final c in custs) {
      final id = c['id'] as int;
      final b = await loyaltyBalance(id, cfg);
      if (b.earned > 0 || b.used > 0) out.add((id, (c['name'] as String?) ?? '', (c['phone'] as String?) ?? '', b));
    }
    out.sort((a, b) => b.$4.balance.compareTo(a.$4.balance));
    return out;
  }

  // ------------------------------------------------------------------ counters

  static const counterPrefix = 'mart:counter:';
  static const shiftPrefix = 'mart:shift:';

  /// Device tag => counter ka naam (sab devices ke).
  Future<Map<String, String>> counterNames() async {
    final out = <String, String>{};
    for (final r in await _prefixRows(counterPrefix)) {
      final k = (r['key'] as String).substring(counterPrefix.length);
      final v = ((r['value'] as String?) ?? '').trim();
      if (k.isNotEmpty && v.isNotEmpty) out[k] = v;
    }
    return out;
  }

  Future<String> myCounterName() async => (await counterNames())[DeviceTag.current] ?? '';

  Future<void> setMyCounterName(String name) => _set('$counterPrefix${DeviceTag.current}', name.trim());

  /// Invoice `MMyy########-TAG` ka TAG (counter).
  static String counterTagOf(String invoice) {
    final i = invoice.lastIndexOf('-');
    return i < 0 || i == invoice.length - 1 ? '' : invoice.substring(i + 1);
  }

  /// [from]..[to] ke darmiyan har counter ki sale / wasooli.
  Future<List<CounterTotals>> counterReport(int from, int to) async {
    final db = await _db;
    final sales = await db.rawQuery(
      "SELECT invoice, total, paid, discount FROM sales WHERE status!='returned' AND createdAt BETWEEN ? AND ?", [from, to]);
    final cash = await db.rawQuery(
      "SELECT type, method, amount, reference FROM cash_transactions WHERE reference != '' AND createdAt BETWEEN ? AND ? "
      "AND (reason = 'Sale' OR reason = 'Sale Return')",
      [from, to]);
    final names = await counterNames();
    final map = <String, CounterTotals>{};
    CounterTotals of(String tag) => map.putIfAbsent(tag, () => CounterTotals(tag, names[tag] ?? ''));
    for (final s in sales) {
      final t = of(counterTagOf((s['invoice'] as String?) ?? ''));
      final total = ((s['total'] as num?) ?? 0).toDouble();
      final paid = ((s['paid'] as num?) ?? 0).toDouble();
      t.bills++;
      t.sale += total;
      t.discount += ((s['discount'] as num?) ?? 0).toDouble();
      if (total - paid > 0.009) t.credit += total - paid;
    }
    for (final c in cash) {
      final t = of(counterTagOf((c['reference'] as String?) ?? ''));
      final amt = ((c['amount'] as num?) ?? 0).toDouble();
      final isCash = ((c['method'] as String?) ?? '').toLowerCase() == 'cash';
      final sign = (c['type'] as String?) == 'OUT' ? -1 : 1;
      if (sign < 0) t.refunds += amt;
      if (isCash) {
        t.cash += sign * amt;
      } else {
        t.bank += sign * amt;
      }
    }
    final list = map.values.where((t) => t.tag.isNotEmpty).toList()
      ..sort((a, b) => (a.name.isEmpty ? a.tag : a.name).compareTo(b.name.isEmpty ? b.tag : b.name));
    return list;
  }

  // ------------------------------------------------------------------ shifts

  Future<List<ShiftClose>> shifts({int since = 0}) async {
    final list = [
      for (final r in await _prefixRows(shiftPrefix))
        if (ShiftClose.tryDecode((r['value'] as String?) ?? '') case final s? when s.closedAt >= since) s,
    ]..sort((a, b) => b.closedAt.compareTo(a.closedAt));
    return list;
  }

  /// Is counter ki aakhri shift kab band hui (aaj ke andar), warna aaj ki shuruaat.
  Future<int> myShiftStart() async {
    final now = DateTime.now();
    final dayStart = DateTime(now.year, now.month, now.day).millisecondsSinceEpoch;
    var start = dayStart;
    for (final s in await shifts(since: dayStart)) {
      if (s.tag == DeviceTag.current && s.closedAt > start) start = s.closedAt;
    }
    return start;
  }

  Future<ShiftClose> closeShift({
    required int from,
    required CounterTotals totals,
    required double opening,
    required double counted,
    String note = '',
  }) async {
    final at = DateTime.now().millisecondsSinceEpoch;
    final s = ShiftClose(
      id: '${DeviceTag.current}-$at',
      tag: DeviceTag.current,
      counter: await myCounterName(),
      cashier: Session.displayName.isNotEmpty ? Session.displayName : (Session.username ?? ''),
      openedAt: from,
      closedAt: at,
      bills: totals.bills,
      sale: totals.sale,
      cash: totals.cash,
      bank: totals.bank,
      credit: totals.credit,
      opening: opening,
      counted: counted,
      note: note.trim(),
    );
    await _set(s.key, s.encode());
    return s;
  }

  // ------------------------------------------------------------------ category report

  /// Category-war sale aur munafa ([from]..[to]). Line ki raqam (bill ki chhoot se pehle); chhoot alag.
  Future<CategoryReport> categoryReport(int from, int to) async {
    final db = await _db;
    final rows = await db.rawQuery(
      "SELECT COALESCE(NULLIF(TRIM(p.category),''),'—') AS cat, COUNT(DISTINCT si.invoice) AS bills, "
      "COALESCE(SUM(si.amount),0) AS amount, COALESCE(SUM(si.cost),0) AS cost, COUNT(*) AS lines "
      "FROM sale_items si JOIN sales s ON s.invoice = si.invoice LEFT JOIN products p ON p.barcode = si.barcode "
      "WHERE s.status!='returned' AND s.createdAt BETWEEN ? AND ? GROUP BY cat ORDER BY amount DESC",
      [from, to],
    );
    final disc = await db.rawQuery(
        "SELECT COALESCE(SUM(discount),0) AS d FROM sales WHERE status!='returned' AND createdAt BETWEEN ? AND ?", [from, to]);
    return CategoryReport(
      [
        for (final r in rows)
          CategoryRow(
            (r['cat'] as String?) ?? '—',
            ((r['amount'] as num?) ?? 0).toDouble(),
            ((r['cost'] as num?) ?? 0).toDouble(),
            (r['bills'] as num?)?.toInt() ?? 0,
            (r['lines'] as num?)?.toInt() ?? 0,
          ),
      ],
      ((disc.first['d'] as num?) ?? 0).toDouble(),
    );
  }
}

class CounterTotals {
  final String tag;
  final String name;
  int bills = 0;
  double sale = 0, cash = 0, bank = 0, credit = 0, discount = 0, refunds = 0;
  CounterTotals(this.tag, this.name);

  String get label => name.isEmpty ? 'Counter $tag' : name;
}

class CategoryRow {
  final String category;
  final double amount;
  final double cost;
  final int bills;
  final int lines;
  const CategoryRow(this.category, this.amount, this.cost, this.bills, this.lines);
  double get profit => amount - cost;
  double get marginPct => amount <= 0 ? 0 : profit / amount * 100;
}

class CategoryReport {
  final List<CategoryRow> rows;
  final double billDiscount;
  const CategoryReport(this.rows, this.billDiscount);
  double get amount => rows.fold(0.0, (s, r) => s + r.amount);
  double get profit => rows.fold(0.0, (s, r) => s + r.profit);
}

/// Ek counter ki shift band (cashier ne galla gin kar).
class ShiftClose {
  final String id, tag, counter, cashier, note;
  final int openedAt, closedAt, bills;
  final double sale, cash, bank, credit, opening, counted;
  const ShiftClose({
    required this.id,
    required this.tag,
    required this.counter,
    required this.cashier,
    required this.openedAt,
    required this.closedAt,
    required this.bills,
    required this.sale,
    required this.cash,
    required this.bank,
    required this.credit,
    required this.opening,
    required this.counted,
    this.note = '',
  });

  String get key => '${MartRepository.shiftPrefix}$id';

  /// Galle mein hona chahiye = shuru ki raqam + naqad wasooli (wapsi minus).
  double get expected => opening + cash;
  double get difference => counted - expected;

  Map<String, Object?> toJson() => {
        'id': id,
        'tag': tag,
        'counter': counter,
        'cashier': cashier,
        'openedAt': openedAt,
        'closedAt': closedAt,
        'bills': bills,
        'sale': sale,
        'cash': cash,
        'bank': bank,
        'credit': credit,
        'opening': opening,
        'counted': counted,
        'note': note,
      };

  String encode() => jsonEncode(toJson());

  static ShiftClose? tryDecode(String s) {
    try {
      final m = jsonDecode(s);
      if (m is! Map) return null;
      double d(String k) => (m[k] is num) ? (m[k] as num).toDouble() : 0;
      int i(String k) => (m[k] is num) ? (m[k] as num).toInt() : 0;
      String t(String k) => m[k] is String ? m[k] as String : '';
      if (t('id').isEmpty) return null;
      return ShiftClose(
        id: t('id'),
        tag: t('tag'),
        counter: t('counter'),
        cashier: t('cashier'),
        openedAt: i('openedAt'),
        closedAt: i('closedAt'),
        bills: i('bills'),
        sale: d('sale'),
        cash: d('cash'),
        bank: d('bank'),
        credit: d('credit'),
        opening: d('opening'),
        counted: d('counted'),
        note: t('note'),
      );
    } catch (_) {
      return null;
    }
  }
}
