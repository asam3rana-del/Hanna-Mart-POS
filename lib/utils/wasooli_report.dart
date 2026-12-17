import '../models/due_followup.dart';
import '../models/wasooli_plan.dart';
import 'loc.dart';

/// Raat ki wasooli report (malik ko WhatsApp): aaj kitna mila, kis ne wada kiya, kaun reh gaya, kal kis ki tareekh.
/// PURE — test/wasooli_report_test.dart.

String _rs(double v) {
  final n = v.round().abs();
  final s = n.toString();
  final b = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) b.write(',');
    b.write(s[i]);
  }
  return 'Rs ${v < 0 ? '-' : ''}$b';
}

const _mon = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
String _d(int ms) {
  final d = DateTime.fromMillisecondsSinceEpoch(ms);
  return '${d.day} ${_mon[d.month - 1]}';
}

int _sod(int ms) {
  final d = DateTime.fromMillisecondsSinceEpoch(ms);
  return DateTime(d.year, d.month, d.day).millisecondsSinceEpoch;
}

/// Aaj likha gaya wada (agar ho): (raqam, tareekh).
(double, int)? promiseMadeToday(WasooliRow r, int today) {
  for (final e in r.entries) {
    if (_sod(e.createdAt) != today) continue;
    if (e.promiseDate > 0 && (e.outcome == FollowUpOutcome.promised || e.outcome == FollowUpOutcome.partial)) {
      return (e.amount, e.promiseDate);
    }
  }
  return null;
}

String buildWasooliReport({
  required List<WasooliRow> rows,
  required Map<int, (String, double)> paidToday,
  required int nowMillis,
  String shop = '',
  int maxLines = 15,
}) {
  final today = _sod(nowMillis);
  final tomorrow = _sod(DateTime.fromMillisecondsSinceEpoch(today).add(const Duration(hours: 36)).millisecondsSinceEpoch);
  final prog = wasooliProgress(rows, paidToday);
  final b = StringBuffer();
  final title = Loc.t('Collection report', 'آج کی وصولی');
  final shopPart = shop.trim().isEmpty ? '' : ' · ${shop.trim()}';
  b.writeln('*$title — ${_d(today)}*$shopPart');
  b.writeln();

  // 1) Mila
  final paid = paidToday.entries.where((e) => e.value.$2 > 0.009).toList()
    ..sort((a, c) => c.value.$2.compareTo(a.value.$2));
  b.writeln('✅ ${Loc.t('Received', 'ملا')}: *${_rs(prog.received)}* (${paid.length})');
  for (final e in paid.take(maxLines)) {
    b.writeln('  • ${e.value.$1.isEmpty ? '#${e.key}' : e.value.$1} — ${_rs(e.value.$2)}');
  }
  if (paid.length > maxLines) b.writeln('  … +${paid.length - maxLines}');
  b.writeln();

  // 2) Kaam
  b.writeln('📋 ${Loc.t('Work done', 'کام')}: ${prog.done} / ${prog.total}');

  // 3) Aaj ke naye wade
  final promised = <(WasooliRow, double, int)>[];
  for (final r in rows) {
    final p = promiseMadeToday(r, today);
    if (p != null) promised.add((r, p.$1, p.$2));
  }
  if (promised.isNotEmpty) {
    b.writeln();
    b.writeln('🤝 ${Loc.t('Promises today', 'آج کے وعدے')} (${promised.length})');
    for (final x in promised.take(maxLines)) {
      final amt = x.$2 > 0.009 ? x.$2 : x.$1.total;
      b.writeln('  • ${x.$1.party.partyName} — ${_rs(amt)} · ${_d(x.$3)}');
    }
    if (promised.length > maxLines) b.writeln('  … +${promised.length - maxLines}');
  }

  // 4) Reh gaye
  final todo = wasooliTodo(rows, paidToday);
  if (todo.isNotEmpty) {
    b.writeln();
    b.writeln('⏳ ${Loc.t('Not done', 'رہ گئے')} (${todo.length}) — ${_rs(prog.leftAmount)}');
    for (final r in todo.take(maxLines)) {
      final when = r.urgency == WasooliUrgency.late
          ? Loc.t('${r.days} days late', '${r.days} دن لیٹ')
          : Loc.t('today', 'آج');
      b.writeln('  • ${r.party.partyName} — ${_rs(r.total)} · $when');
    }
    if (todo.length > maxLines) b.writeln('  … +${todo.length - maxLines}');
  }

  // 5) Kal
  final kal = [for (final r in rows) if (r.urgency == WasooliUrgency.later && _sod(r.date) == tomorrow) r];
  if (kal.isNotEmpty) {
    b.writeln();
    final kalAmt = kal.fold<double>(0, (a, r) => a + (r.amount > 0 ? r.amount : r.total));
    b.writeln('📅 ${Loc.t('Tomorrow', 'کل')} (${kal.length}) — ${_rs(kalAmt)}');
    for (final r in kal.take(maxLines)) {
      b.writeln('  • ${r.party.partyName} — ${_rs(r.amount > 0 ? r.amount : r.total)}');
    }
    if (kal.length > maxLines) b.writeln('  … +${kal.length - maxLines}');
  }

  // 6) Kul
  final all = rows.fold<double>(0, (a, r) => a + r.total);
  b.writeln();
  b.write('💰 ${Loc.t('Total receivable', 'کل باقی')}: ${_rs(all)} (${rows.length})');
  return b.toString();
}
