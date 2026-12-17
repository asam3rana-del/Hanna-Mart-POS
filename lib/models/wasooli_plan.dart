import '../db/due_reminders_repository.dart';
import 'due_followup.dart';
import 'pay_schedule.dart';

/// Wasooli ek-page: har party ki SIRF EK "agli tareekh" aur teen rang (Late / Aaj / Aage).
///
/// Andar ka saara hisaab wahi (bill ki due date, wada, payment din, follow-up) — yahan sirf faisla
/// hota hai ke screen par kaunsi EK tareekh dikhe. Tarteeb (pehli jo laagu ho):
///  1. Jhagra (dispute) => Aage, "Jhagra" (roz tang na karo).
///  2. Wada (abhi ka, maujooda qarz ka) => wahi tareekh. Wada bill ki due date se zyada ahem hai: wada aage ka
///     ho to bill late hone ke bawajood party "Aage" (wade par) hai; wada toota => Late.
///  3. Warna sab se purani bill due date (bina-date bill: bill + 7 din), payment din aur agla follow-up mein se
///     sab se pehle wali. Guzri hui bill date => Late.
///
/// Sab PURE — test/wasooli_plan_test.dart.

enum WasooliUrgency { late, today, later }

enum WasooliDateKind { promise, payDay, bill, followUp, dispute }

const int _dayMs = 86400000;

int _sod(int millis) {
  final d = DateTime.fromMillisecondsSinceEpoch(millis);
  return DateTime(d.year, d.month, d.day).millisecondsSinceEpoch;
}

int _daysBetween(int fromDay, int toDay) => ((toDay - fromDay) / _dayMs).round();

/// Agle 14 din mein customer ka agla payment din (aaj shamil). Nahi => 0.
int nextPayDay(String raw, int today) {
  final s = PaySchedule.parse(raw);
  if (s == null) return 0;
  final t = DateTime.fromMillisecondsSinceEpoch(today);
  for (var i = 0; i < 32; i++) {
    final d = DateTime(t.year, t.month, t.day + i);
    if (s.isOn(d)) return d.millisecondsSinceEpoch;
  }
  return 0;
}

class WasooliRow {
  final DueParty party;
  final List<DueFollowUp> entries; // sirf maujooda qarz ki, nayi pehle
  final FollowUpState state;
  final WasooliUrgency urgency;
  final WasooliDateKind kind;

  /// Agli tareekh (din ki shuruaat). Late par = jo tareekh guzri.
  final int date;

  /// Is tareekh par kitna (wade ki raqam). 0 = poora baqi.
  final double amount;

  /// Kitni dafa wada toota (maujooda qarz mein).
  final int brokenCount;

  /// Aaj is party se rabta / payment ho chuka.
  final bool touchedToday;
  final int today;

  /// Purane (toote / khatam) wade — party screen par kati hui line mein.
  final List<DueFollowUp> pastPromises;

  /// Customer ki default udhaar muddat (din); 0 = set nahi.
  final int dueDays;

  const WasooliRow({
    required this.party,
    required this.entries,
    required this.state,
    required this.urgency,
    required this.kind,
    required this.date,
    required this.amount,
    required this.brokenCount,
    required this.touchedToday,
    required this.today,
    required this.pastPromises,
    required this.dueDays,
  });

  double get total => party.total;

  /// Late: kitne din guzre. Aage: kitne din baqi. Aaj: 0.
  int get days => urgency == WasooliUrgency.late ? _daysBetween(date, today) : _daysBetween(today, date);

  bool get hasPromise => kind == WasooliDateKind.promise;
}

WasooliRow buildWasooliRow(
  DueParty p,
  List<DueFollowUp> allEntries, {
  required int nowMillis,
  String paySchedule = '',
  int customerDueDays = 0,
}) {
  final today = _sod(nowMillis);
  // Purane bill ka chhota bacha hua hissa (jaise Rs 60 — rounding / thori kami) party ko "late" nahi banata
  // aur purane wade wapas nahi laata: tareekh asal (bare) baqi wale bills se.
  final bills = _countingBills(p);
  var since = 0;
  for (final b in bills) {
    if (b.isBalance || b.createdAt <= 0) {
      since = 0;
      break;
    }
    if (since == 0 || b.createdAt < since) since = b.createdAt;
  }
  final entries = sortFollowUpsNewestFirst(entriesForCurrentDebt(allEntries, since));
  final st = followUpState(entries, nowMillis: nowMillis);
  // promiseRecord() toota wada 2 din baad ginta hai; abhi ka khula toota wada us se pehle bhi ginti mein aaye.
  final broken = promiseRecord(entries, nowMillis: nowMillis).broken +
      (st.promiseBroken && !_countedInRecord(st, today) ? 1 : 0);
  final touched = entries.any((e) => _sod(e.createdAt) == today);
  final past = [
    for (final e in entries)
      if (e.promiseDate > 0 && e.outcome != FollowUpOutcome.sent && !identical(e, st.promise)) e,
  ];

  WasooliRow make(WasooliUrgency u, WasooliDateKind k, int date, [double amount = 0]) => WasooliRow(
        party: p,
        entries: entries,
        state: st,
        urgency: u,
        kind: k,
        date: date,
        amount: amount,
        brokenCount: broken,
        touchedToday: touched,
        today: today,
        pastPromises: past,
        dueDays: customerDueDays,
      );

  WasooliUrgency byDate(int d) => d < today ? WasooliUrgency.late : (d == today ? WasooliUrgency.today : WasooliUrgency.later);

  if (st.dispute) return make(WasooliUrgency.later, WasooliDateKind.dispute, st.nextFollowUp > today ? st.nextFollowUp : today + 7 * _dayMs);

  final promise = st.promise;
  if (promise != null) {
    // "Paisa mila" (partial) wali entry ki raqam MILI hui hai, wade ki nahi => wada = poora baqi.
    final amt = promise.outcome == FollowUpOutcome.partial ? 0.0 : promise.amount;
    return make(byDate(promise.promiseDate), WasooliDateKind.promise, promise.promiseDate, amt);
  }

  // Bill ki tareekh: sab se purani due date; bina-date bill => bill + 7 din (tab "late" ginte hain).
  var billDate = 0;
  for (final b in bills) {
    if (b.isBalance || (b.createdAt <= 0 && b.dueDate <= 0)) continue;
    final grace = customerDueDays > 0 ? customerDueDays : DueParty.undatedGraceDays;
    final d = b.dueDate > 0 ? b.dueDate : _sod(b.createdAt) + grace * _dayMs;
    if (billDate == 0 || d < billDate) billDate = d;
  }
  if (billDate > 0 && _sod(billDate) < today) return make(WasooliUrgency.late, WasooliDateKind.bill, _sod(billDate));

  var best = billDate > 0 ? _sod(billDate) : 0;
  var kind = WasooliDateKind.bill;
  final pay = nextPayDay(paySchedule, today);
  if (pay > 0 && (best == 0 || pay < best)) {
    best = pay;
    kind = WasooliDateKind.payDay;
  }
  final fu = st.nextFollowUp;
  if (fu > 0 && (best == 0 || fu < best)) {
    best = fu < today ? today : fu;
    kind = WasooliDateKind.followUp;
  }
  // "Previous balance" (bina bill / bina tareekh) aur kuch tay nahi => aaj.
  if (best == 0) return make(WasooliUrgency.today, WasooliDateKind.bill, today);
  return make(byDate(best), kind, best);
}

/// Purane bill ka itna (ya kam) bacha hissa tareekh / late ke liye nahi gina jata (baqi ke jor mein phir bhi hai).
const double kSmallLeftover = 100;

/// Tareekh ke liye ginne wale bills: advance nahi; purane bills ka chhota bacha hissa nahi — magar sab hi chhote
/// hon to sab (warna party ki koi tareekh na bane).
List<DueBill> _countingBills(DueParty p) {
  final all = [for (final b in p.bills) if (!b.isAdvance && b.due > 0.009) b];
  final big = [for (final b in all) if (b.due >= kSmallLeftover || b.isBalance) b];
  return big.isEmpty ? all : big;
}

/// Abhi ka khula toota wada promiseRecord() mein pehle se gina gaya (2 din se purana)?
bool _countedInRecord(FollowUpState st, int today) {
  final p = st.promise;
  return p != null && p.promiseDate < today - 2 * _dayMs;
}

enum WasooliFilter { all, late, today, week }

/// Tarteeb: Late (zyada din pehle, phir zyada raqam), Aaj (zyada raqam), Aage (qareeb tareekh). Aaj jin se baat ho
/// chuki wo apne hisse mein neeche.
List<WasooliRow> sortWasooli(Iterable<WasooliRow> rows) {
  final list = rows.toList();
  int rank(WasooliRow r) => r.urgency.index;
  list.sort((a, b) {
    final u = rank(a).compareTo(rank(b));
    if (u != 0) return u;
    final t = (a.touchedToday ? 1 : 0).compareTo(b.touchedToday ? 1 : 0);
    if (t != 0) return t;
    switch (a.urgency) {
      case WasooliUrgency.late:
        final d = b.days.compareTo(a.days);
        if (d != 0) return d;
        return b.total.compareTo(a.total);
      case WasooliUrgency.today:
        return b.total.compareTo(a.total);
      case WasooliUrgency.later:
        final d = a.date.compareTo(b.date);
        return d != 0 ? d : b.total.compareTo(a.total);
    }
  });
  return list;
}

class WasooliSummary {
  final double lateTotal;
  final int lateCount;
  final double todayTotal;
  final int todayCount;
  const WasooliSummary(this.lateTotal, this.lateCount, this.todayTotal, this.todayCount);
}

WasooliSummary summarizeWasooli(Iterable<WasooliRow> rows) {
  var lt = 0.0, tt = 0.0;
  var lc = 0, tc = 0;
  for (final r in rows) {
    if (r.urgency == WasooliUrgency.late) {
      lt += r.total;
      lc++;
    } else if (r.urgency == WasooliUrgency.today) {
      tt += r.hasPromise && r.amount > 0 ? r.amount : r.total;
      tc++;
    }
  }
  return WasooliSummary(lt, lc, tt, tc);
}

/// Jaldi wali tareekhen ("Kal", "3 din", "1 hafta", "Mahine ke aakhir").
int quickPromiseDate(String which, {int? nowMillis}) {
  final t = DateTime.fromMillisecondsSinceEpoch(nowMillis ?? DateTime.now().millisecondsSinceEpoch);
  switch (which) {
    case 'kal':
      return DateTime(t.year, t.month, t.day + 1).millisecondsSinceEpoch;
    case '3din':
      return DateTime(t.year, t.month, t.day + 3).millisecondsSinceEpoch;
    case 'hafta':
      return DateTime(t.year, t.month, t.day + 7).millisecondsSinceEpoch;
    case 'mahina':
    default:
      final end = DateTime(t.year, t.month + 1, 0);
      // Aaj hi mahine ka aakhri din ho to agle mahine ka aakhir.
      return (end.day == t.day ? DateTime(t.year, t.month + 2, 0) : end).millisecondsSinceEpoch;
  }
}

// ---------------------------------------------------------------------------
// Aaj ka kaam: kin parties par aaj kaam banta hai, kitno par ho gaya, aaj kitna mila.
// ---------------------------------------------------------------------------

/// Aaj ka kaam = Late ya Aaj wali party (Aage wali nahi — un ki tareekh nahi aayi).
bool wasooliIsWork(WasooliRow r) => r.urgency != WasooliUrgency.later;

/// Aaj is party par kaam ho chuka: rabta likha gaya (call / WhatsApp / wada / kal) ya paisa mila.
bool wasooliDoneToday(WasooliRow r, Map<int, (String, double)> paidToday) {
  final id = r.party.partyId;
  return r.touchedToday || (id != null && (paidToday[id]?.$2 ?? 0) > 0.009);
}

/// Abhi baqi kaam (tarteeb wahi jo [rows] ki).
List<WasooliRow> wasooliTodo(Iterable<WasooliRow> rows, Map<int, (String, double)> paidToday) =>
    [for (final r in rows) if (wasooliIsWork(r) && !wasooliDoneToday(r, paidToday)) r];

class WasooliProgress {
  /// Aaj customers se mila (raqam, kitni parties).
  final double received;
  final int receivedParties;

  /// Aaj ke kaam mein se kitno par ho gaya / kul.
  final int done;
  final int total;

  /// Jin par abhi kaam baqi hai un ka kul baqaya.
  final double leftAmount;
  const WasooliProgress({
    required this.received,
    required this.receivedParties,
    required this.done,
    required this.total,
    required this.leftAmount,
  });

  int get left => total - done;
  double get fraction => total == 0 ? 1.0 : done / total;
  static const empty = WasooliProgress(received: 0, receivedParties: 0, done: 0, total: 0, leftAmount: 0);
}

/// [paidToday]: partyId => (naam, aaj mila). Jo aaj poora ada kar ke list se nikal gaye wo bhi "ho gaya" mein.
WasooliProgress wasooliProgress(Iterable<WasooliRow> rows, Map<int, (String, double)> paidToday) {
  var done = 0, total = 0;
  var left = 0.0;
  final inList = <int>{};
  for (final r in rows) {
    final id = r.party.partyId;
    if (id != null) inList.add(id);
    final d = wasooliDoneToday(r, paidToday);
    if (!wasooliIsWork(r) && !d) continue;
    total++;
    if (d) {
      done++;
    } else {
      left += r.total;
    }
  }
  var received = 0.0;
  var receivedParties = 0;
  for (final e in paidToday.entries) {
    if (e.value.$2 <= 0.009) continue;
    received += e.value.$2;
    receivedParties++;
    if (!inList.contains(e.key)) {
      total++;
      done++;
    }
  }
  return WasooliProgress(
    received: received,
    receivedParties: receivedParties,
    done: done,
    total: total,
    leftAmount: left,
  );
}
