import '../models/wasooli_plan.dart';
import 'app_database.dart';
import 'read_scope.dart';
import 'due_followup_repository.dart';
import 'due_reminders_repository.dart';
import '../services/error_log.dart';

class WasooliDay {
  final List<WasooliRow> rows;
  final WasooliSummary summary;

  /// Aaj customers se jitna mila.
  final double collectedToday;

  /// Aaj kis kis se kitna mila: partyId => (naam, raqam).
  final Map<int, (String, double)> paidToday;
  const WasooliDay(this.rows, this.summary, this.collectedToday, {this.paidToday = const {}});

  /// Abhi baqi kaam (Late / Aaj, jin par aaj kuch nahi hua).
  List<WasooliRow> get todo => wasooliTodo(rows, paidToday);

  WasooliProgress get progress => wasooliProgress(rows, paidToday);
}

/// Wasooli ek-page ka data: sirf customers (Sales) ke baqi, har party ki ek "agli tareekh".
class WasooliRepository {
  WasooliRepository._();
  static final WasooliRepository instance = WasooliRepository._();

  Future<Map<int, String>> _paySchedules() async {
    try {
      final db = await AppDatabase.instance.database;
      final rows = await db.query('customers', columns: ['id', 'paySchedule'], where: "paySchedule != ''");
      return {for (final r in rows) r['id'] as int: (r['paySchedule'] as String?) ?? ''};
    } catch (_) {
      return const {};
    }
  }

  /// Ek [ReadScope] daur mein (dueSales / ledger ek dafa).
  Future<WasooliDay> load({int? nowMillis}) => ReadScope.run(() => _load(nowMillis: nowMillis));

  Future<WasooliDay> _load({int? nowMillis}) async {
    final now = nowMillis ?? DateTime.now().millisecondsSinceEpoch;
    final bills = await DueRemindersRepository.instance.dueSales();
    final followUps = await DueFollowUpRepository.instance.allByParty(backfillSync: true);
    final pay = await _paySchedules();
    final dueDays = await DueRemindersRepository.instance.customerDueDaysMap();
    final rows = <WasooliRow>[];
    for (final p in groupDueByParty(bills)) {
      final id = p.partyId;
      if (!p.isSale || id == null || p.isAdvance || p.total <= 0.009) continue;
      rows.add(buildWasooliRow(
        p,
        followUps[id] ?? const [],
        nowMillis: now,
        paySchedule: pay[id] ?? '',
        customerDueDays: dueDays[id] ?? 0,
      ));
    }
    final sorted = sortWasooli(rows);

    var collected = 0.0;
    final paid = <int, (String, double)>{};
    try {
      final db = await AppDatabase.instance.database;
      final start = startOfDayMillis(now);
      final r = await db.rawQuery(
        "SELECT p.partyId AS id, COALESCE(c.name, '') AS name, COALESCE(SUM(p.amount), 0) AS s FROM payments p "
        "LEFT JOIN customers c ON c.id = p.partyId "
        "WHERE p.partyType = 'customer' AND p.amount > 0 AND p.method != 'adjustment' AND p.createdAt >= ? AND p.createdAt < ? "
        "GROUP BY p.partyId",
        [start, start + 86400000],
      );
      for (final m in r) {
        final amt = ((m['s'] as num?) ?? 0).toDouble();
        collected += amt;
        final id = (m['id'] as num?)?.toInt();
        if (id != null) paid[id] = ((m['name'] as String?) ?? '', amt);
      }
    } catch (e, st) {
      // Wasooli ka jor ghalat (0) na dikhe chupke se — Error log mein khabar.
      ErrorLog.note('wasooli.collected', e, st);
    }
    return WasooliDay(sorted, summarizeWasooli(sorted), collected, paidToday: paid);
  }

  /// Ek party ki taaza row (party screen par kaam ke baad).
  Future<WasooliRow?> row(int partyId, {int? nowMillis}) async {
    final day = await load(nowMillis: nowMillis);
    for (final r in day.rows) {
      if (r.party.partyId == partyId) return r;
    }
    return null;
  }
}
