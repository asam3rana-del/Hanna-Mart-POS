part of 'due_reminders_repository.dart';

// due_reminders_repository.dart se alag kiya (sirf jagah badli, code wahi).

// ---------------------------------------------------------------------------
// Pure helpers
// ---------------------------------------------------------------------------

/// Kotlin badge: OVERDUE / DUE TODAY / DUE SOON (3 din ke andar) / UPCOMING / No date set.
enum DueBucket { noDate, overdue, dueToday, dueSoon, upcoming }

/// Din ki shuruaat (00:00 local). Kotlin startOfToday().
int startOfDayMillis(int millis) {
  final d = DateTime.fromMillisecondsSinceEpoch(millis);
  return DateTime(d.year, d.month, d.day).millisecondsSinceEpoch;
}

/// Kotlin: today/tomorrow/in3Days `today + N * 24h` istemal karta hai; yahan calendar-din se
/// (DST wale din par bhi sahi). Normal dinon mein nateeja bilkul wahi.
DueBucket dueBucket(int dueDate, {int? nowMillis}) {
  if (dueDate <= 0) return DueBucket.noDate;
  final now = DateTime.fromMillisecondsSinceEpoch(nowMillis ?? DateTime.now().millisecondsSinceEpoch);
  final today = DateTime(now.year, now.month, now.day).millisecondsSinceEpoch;
  final tomorrow = DateTime(now.year, now.month, now.day + 1).millisecondsSinceEpoch;
  final in3Days = DateTime(now.year, now.month, now.day + 3).millisecondsSinceEpoch;
  if (dueDate < today) return DueBucket.overdue;
  if (dueDate < tomorrow) return DueBucket.dueToday;
  if (dueDate < in3Days) return DueBucket.dueSoon;
  return DueBucket.upcoming;
}

/// Ek bill jo abhi baqi hai (DueSale / DuePurchase).
class DueBill {
  final String id; // invoice / billNo
  final int? partyId;
  final String partyName;
  final String partyPhone;
  final double total;
  final double paid;
  final int dueDate;
  final int createdAt;
  final bool isSale;

  /// true => ye koi bill nahi, party ka baqi ledger balance hai jo kisi bill se nahi juda (opening
  /// balance / purana hisaab) — Party Dashboard ke "Payable" mein ginta hai, is liye yahan bhi dikhta hai.
  /// `id` mein party ka naam nahi, sirf label hota hai; date set nahi ho sakti.
  final bool isBalance;

  /// true => ulta hisaab: dukaan ko is party ko dena hai (customer ka advance / supplier ko dena nahi, balki
  /// customer ke negative closing). Party Dashboard ke total se mel ke liye dikhta hai; reminder bhejne ke liye nahi.
  final bool isAdvance;
  const DueBill({
    required this.id,
    required this.partyId,
    required this.partyName,
    required this.partyPhone,
    required this.total,
    required this.paid,
    required this.dueDate,
    required this.createdAt,
    required this.isSale,
    this.isBalance = false,
    this.isAdvance = false,
  });
  double get due => total - paid;
}

/// Kotlin renderSummary(): overdue = dueDate in 1 until today; totalDue = sum(total - paid).
({int overdue, double totalDue}) summarizeDue(Iterable<DueBill> bills, {int? nowMillis}) {
  final today = startOfDayMillis(nowMillis ?? DateTime.now().millisecondsSinceEpoch);
  var overdue = 0;
  var totalDue = 0.0;
  for (final b in bills) {
    if (b.dueDate > 0 && b.dueDate < today) overdue++;
    totalDue += b.due;
  }
  return (overdue: overdue, totalDue: totalDue);
}

/// Kotlin ORDER BY (dueDate = 0) ASC, dueDate ASC, createdAt ASC.
List<DueBill> sortDueBills(Iterable<DueBill> bills) {
  final list = bills.toList();
  list.sort((a, b) {
    final aNo = a.dueDate == 0 ? 1 : 0;
    final bNo = b.dueDate == 0 ? 1 : 0;
    if (aNo != bNo) return aNo.compareTo(bNo);
    final byDue = a.dueDate.compareTo(b.dueDate);
    if (byDue != 0) return byDue;
    return a.createdAt.compareTo(b.createdAt);
  });
  return list;
}

/// FIX: payment bill se link na ho tab bhi payment ho chuki hoti hai — party ka `balance` ghat jata hai
/// magar bill ka `paid` wahi rehta hai, is liye bill baqi dikhta rehta tha (Due Reminders / overdue badge).
/// Ab har party ke bills ka kul baqi us party ke asli `balance` se zyada nahi dikhta: jo hissa balance se
/// zyada hai wo "ada ho chuka" maana jata hai aur SAB SE PURANE bills se kata jata hai (FIFO — bina link wali
/// payment purane bill ko pehle chukati hai). Sirf dikhane ka hisaab hai — DB / sync mein kuch nahi badalta.
/// `balances` mein na milne wali party (ya partyId null: Walk-in) ke bills jaise hain waise rehte hain.
/// Balance mein opening balance bhi hota hai, is liye balance bills ke kul se bara ho to kuch nahi katta
/// (sirf zyada dikhane se bachata hai, kam nahi dikhata).
List<DueBill> capDueByBalance(Iterable<DueBill> bills, Map<int, double> balances) {
  final out = <DueBill>[];
  final byParty = <int, List<DueBill>>{};
  for (final b in bills) {
    final id = b.partyId;
    if (id == null || !balances.containsKey(id)) {
      out.add(b);
    } else {
      (byParty[id] ??= []).add(b);
    }
  }
  for (final e in byParty.entries) {
    final balance = balances[e.key]!;
    final owed = balance > 0 ? balance : 0.0;
    final list = e.value.toList()..sort((a, b) => a.createdAt.compareTo(b.createdAt));
    var excess = list.fold<double>(0.0, (sum, b) => sum + b.due) - owed;
    for (final b in list) {
      if (excess <= 0.009) {
        out.add(b);
        continue;
      }
      final cut = b.due < excess ? b.due : excess;
      excess -= cut;
      final left = b.due - cut;
      if (left > 0.009) {
        out.add(DueBill(
          id: b.id,
          partyId: b.partyId,
          partyName: b.partyName,
          partyPhone: b.partyPhone,
          total: b.total,
          paid: b.total - left,
          dueDate: b.dueDate,
          createdAt: b.createdAt,
          isSale: b.isSale,
          isBalance: b.isBalance,
          isAdvance: b.isAdvance,
        ));
      }
    }
  }
  return sortDueBills(out);
}

/// Party Dashboard ke "Payable (You'll Give)" / "Receivable (You'll Get)" se mel (supplier: isSale=false,
/// customer: isSale=true; dono mein closing > 0 matlab baqi paisa): jis supplier ka live closing > 0 hai (dukaan ne dena hai)
/// us ka kul baqi yahan dikhna chahiye. Bills (cap ke baad) se jo hissa na dhaka ho (opening balance / bina bill
/// wala purana hisaab) wo ek alag "Previous balance" row ban kar aata hai. Bills ka kul closing se zyada nahi
/// hota (cap), is liye row kabhi negative nahi banti. `closings` = supplier id -> (naam, phone, closing).
List<DueBill> addUnbilledBalance(
  Iterable<DueBill> bills,
  Map<int, ({String name, String phone, double closing, int createdAt})> closings, {
  bool isSale = false,
}) {
  final billed = <int, double>{};
  for (final b in bills) {
    final id = b.partyId;
    if (id != null) billed[id] = (billed[id] ?? 0.0) + b.due;
  }
  final out = bills.toList();
  for (final e in closings.entries) {
    final rest = e.value.closing - (billed[e.key] ?? 0.0);
    if (e.value.closing <= 0.009 || rest <= 0.009) continue;
    out.add(DueBill(
      id: 'Previous balance',
      partyId: e.key,
      partyName: e.value.name,
      partyPhone: e.value.phone,
      total: rest,
      paid: 0.0,
      dueDate: 0,
      createdAt: e.value.createdAt,
      isSale: isSale,
      isBalance: true,
    ));
  }
  return sortDueBills(out);
}

/// Party Dashboard ka badge (sirf customers): aaj tak ki date wali sale kisi customer ki ho to
/// OVERDUE (agar koi aaj se pehle ki) warna DUE TODAY. Kotlin: `dueDate in 1 until tomorrow`.
enum PartyDueStatus { overdue, dueToday }

Map<int, PartyDueStatus> overdueCustomerStatus(Iterable<DueBill> sales, {int? nowMillis}) {
  final now = DateTime.fromMillisecondsSinceEpoch(nowMillis ?? DateTime.now().millisecondsSinceEpoch);
  final today = DateTime(now.year, now.month, now.day).millisecondsSinceEpoch;
  final tomorrow = DateTime(now.year, now.month, now.day + 1).millisecondsSinceEpoch;
  final byCustomer = <int, List<DueBill>>{};
  for (final s in sales) {
    final id = s.partyId;
    if (id == null || s.dueDate <= 0 || s.dueDate >= tomorrow) continue;
    (byCustomer[id] ??= []).add(s);
  }
  return {
    for (final e in byCustomer.entries)
      e.key: e.value.any((s) => s.dueDate < today) ? PartyDueStatus.overdue : PartyDueStatus.dueToday,
  };
}

/// Party Dashboard ke total (Payable = supplier > 0 + customer < 0, Receivable = customer > 0 + supplier < 0) se
/// poora mel khane ke liye: ULTE sign wali parties ke rows. `isSale` = jin parties ke rows ban rahe hain wo
/// customers hain (true) ya suppliers (false). Customer closing < 0 / supplier closing < 0 => "advance" (dukaan
/// ne dena / lena ulta hai); rows `isAdvance` hote hain aur unhe reminder nahi bheja jata.
List<DueBill> oppositeSignRows(
  Map<int, ({String name, String phone, double closing, int createdAt})> closings, {
  required bool isSale,
}) =>
    [
      for (final e in closings.entries)
        if (e.value.closing < -0.009)
          DueBill(
            id: 'Advance',
            partyId: e.key,
            partyName: e.value.name,
            partyPhone: e.value.phone,
            total: -e.value.closing,
            paid: 0.0,
            dueDate: 0,
            createdAt: e.value.createdAt,
            isSale: isSale,
            isBalance: true,
            isAdvance: true,
          ),
    ];

/// Kotlin sendWhatsAppReminder(): sirf digits; 0 se shuru => 92 (Pakistan); 92 ke baghair aur
/// <= 10 digits => 92 lagao. Khali number => ''.
String whatsAppDigits(String phone) {
  var digits = phone.replaceAll(RegExp(r'[^0-9]'), '');
  if (digits.isEmpty) return '';
  if (digits.startsWith('0')) {
    digits = '92${digits.substring(1)}';
  } else if (!digits.startsWith('92') && digits.length <= 10) {
    digits = '92$digits';
  }
  return digits;
}

/// Ek party ke SAARE baqi bills ek jagah (Due Reminders mein ek card, har bill ka alag nahi).
/// Walk-in / Cash Purchase (partyId null) ka har bill apna alag group rehta hai (koi ek party nahi).
class DueParty {
  final int? partyId;
  final String partyName;
  final String partyPhone;
  final bool isSale;
  final List<DueBill> bills;
  const DueParty({
    required this.partyId,
    required this.partyName,
    required this.partyPhone,
    required this.isSale,
    required this.bills,
  });

  /// Group ki pehchan (advance rows alag, taake bills mein na milen).
  String get key => '${partyId ?? 'x${bills.first.id}'}:${isAdvance ? 'a' : 'b'}';

  double get total => bills.fold<double>(0.0, (a, b) => a + b.due);

  /// Sirf advance wali row(s): reminder nahi bhejna.
  bool get isAdvance => bills.isNotEmpty && bills.every((b) => b.isAdvance);

  /// Asli bills ki ginti ("Previous balance" / advance rows nahi).
  int get billCount => bills.where((b) => !b.isBalance && !b.isAdvance).length;

  bool get hasBalanceRow => bills.any((b) => b.isBalance && !b.isAdvance);

  /// Maujooda qarz kab se: bache hue (FIFO ke baad) sab se purane bill ki tareekh. Customer ne sara purana baqi
  /// chuka diya aur phir naya udhaar liya => yahan naye bill ki tareekh, purane wade / follow-up laagu nahi
  /// ([entriesForCurrentDebt]). "Previous balance" (bina bill) row ho => 0 = shuruaat maloom nahi, sab laagu.
  int get debtSince {
    var since = 0;
    for (final b in bills) {
      if (b.isAdvance) continue;
      if (b.isBalance || b.createdAt <= 0) return 0;
      if (since == 0 || b.createdAt < since) since = b.createdAt;
    }
    return since;
  }

  /// Jin asli bills par date nahi.
  int get undatedCount => bills.where((b) => !b.isBalance && !b.isAdvance && b.dueDate == 0).length;

  /// Sab se purani (overdue ho to) ya sab se qareeb date. 0 = kisi bill par date nahi.
  int get earliestDue {
    var m = 0;
    for (final b in bills) {
      if (b.isBalance || b.dueDate <= 0) continue;
      if (m == 0 || b.dueDate < m) m = b.dueDate;
    }
    return m;
  }

  int get earliestCreated => bills.map((b) => b.createdAt).reduce((a, b) => a < b ? a : b);

  /// Jin bills par date nahi, unhein bhi follow-up chahiye: itne din purane hon to "late" ginte hain.
  static const undatedGraceDays = 7;

  /// Bina-date asli bills mein sab se purane bill ki umar (din). 0 = koi bina-date bill nahi.
  int undatedAgeDays({int? nowMillis}) {
    final today = startOfDayMillis(nowMillis ?? DateTime.now().millisecondsSinceEpoch);
    var oldest = 0;
    for (final b in bills) {
      if (b.isBalance || b.isAdvance || b.dueDate > 0 || b.createdAt <= 0) continue;
      final d = ((today - startOfDayMillis(b.createdAt)) / 86400000).round();
      if (d > oldest) oldest = d;
    }
    return oldest;
  }

  /// Koi bina-date bill [graceDays] se zyada purana hai (aur abhi tak baqi).
  bool hasStaleUndated({int? nowMillis, int graceDays = undatedGraceDays}) =>
      undatedAgeDays(nowMillis: nowMillis) >= graceDays;

  /// Sab se purane baqi bill ke din: dated overdue ke din, ya (agar late ho chuka) bina-date bill ki umar.
  int oldestAgeDays({int? nowMillis}) {
    final now = nowMillis ?? DateTime.now().millisecondsSinceEpoch;
    final today = startOfDayMillis(now);
    var oldest = 0;
    if (hasOverdue(nowMillis: now) && earliestDue > 0) {
      oldest = ((today - startOfDayMillis(earliestDue)) / 86400000).round();
      if (oldest < 0) oldest = 0;
    }
    if (hasStaleUndated(nowMillis: now)) {
      final u = undatedAgeDays(nowMillis: now);
      if (u > oldest) oldest = u;
    }
    return oldest;
  }

  bool hasOverdue({int? nowMillis}) {
    final today = startOfDayMillis(nowMillis ?? DateTime.now().millisecondsSinceEpoch);
    return bills.any((b) => b.dueDate > 0 && b.dueDate < today);
  }

  /// Poore group ka ek hi reminder: total ke saath (WhatsApp message "aapke hisab mein Rs X baaki hai").
  DueBill toTotalBill() => DueBill(
        id: 'Total',
        partyId: partyId,
        partyName: partyName,
        partyPhone: partyPhone,
        total: total,
        paid: 0.0,
        dueDate: earliestDue,
        createdAt: earliestCreated,
        isSale: isSale,
        isBalance: true,
      );
}

/// Bills ko party ke hisaab se jama karo. Sort: date wale pehle (sab se purani/qareeb date pehle),
/// phir "date nahi" wale (purane bill pehle); barabar par naam.
List<DueParty> groupDueByParty(Iterable<DueBill> bills) {
  final map = <String, List<DueBill>>{};
  final order = <String>[];
  for (final b in bills) {
    final k = b.partyId == null ? 'x${b.id}' : '${b.partyId}:${b.isAdvance ? 'a' : 'b'}';
    if (!map.containsKey(k)) order.add(k);
    (map[k] ??= []).add(b);
  }
  final out = <DueParty>[
    for (final k in order)
      DueParty(
        partyId: map[k]!.first.partyId,
        partyName: map[k]!.first.partyName,
        partyPhone: map[k]!.first.partyPhone,
        isSale: map[k]!.first.isSale,
        bills: sortDueBills(map[k]!),
      ),
  ];
  out.sort((a, b) {
    final ae = a.earliestDue, be = b.earliestDue;
    final aNo = ae == 0 ? 1 : 0, bNo = be == 0 ? 1 : 0;
    if (aNo != bNo) return aNo.compareTo(bNo);
    if (ae != be) return ae.compareTo(be);
    final c = a.earliestCreated.compareTo(b.earliestCreated);
    return c != 0 ? c : a.partyName.toLowerCase().compareTo(b.partyName.toLowerCase());
  });
  return out;
}

/// Search: naam, phone (sirf digits se bhi) ya kisi bhi bill ka invoice / bill number. Khali => sab.
bool dueMatches(DueParty g, String query) {
  final q = query.trim().toLowerCase();
  if (q.isEmpty) return true;
  if (g.partyName.toLowerCase().contains(q)) return true;
  final qd = q.replaceAll(RegExp(r'[^0-9]'), '');
  if (qd.isNotEmpty && g.partyPhone.replaceAll(RegExp(r'[^0-9]'), '').contains(qd)) return true;
  return g.bills.any((b) => !b.isBalance && !b.isAdvance && b.id.toLowerCase().contains(q));
}

/// Kotlin message (Roman Urdu, jaisa Android mein hai). Rs poore rupay (%.0f).
/// [partyTotal]: party ka kul baqi. "Previous balance" wali row ka reminder bhi poora balance batata hai
/// (warna party ko sirf bina-bill hissa, jaise 35350, likha jata tha jab ke asal balance 75866 hota).
String reminderMessage(DueBill b, {double? partyTotal}) {
  final rs = (b.isBalance && partyTotal != null ? partyTotal : b.due).toStringAsFixed(0);
  if (b.isBalance && b.isSale) {
    return 'Assalam o Alaikum ${b.partyName}, aapke hisab mein Rs $rs abhi baaki hai. Barah-e-karam jald ada karein. Shukriya!';
  }
  if (b.isBalance) {
    return 'Assalam o Alaikum ${b.partyName}, humare hisab mein Rs $rs abhi baaki hai. Barah-e-karam jald ada karenge. Shukriya!';
  }
  return b.isSale
      ? 'Assalam o Alaikum ${b.partyName}, aapka bill (Invoice ${b.id}) mein Rs $rs abhi baaki hai. Barah-e-karam jald ada karein. Shukriya!'
      : 'Assalam o Alaikum ${b.partyName}, humare bill (Bill ${b.id}) mein Rs $rs abhi baaki hai. Barah-e-karam jald ada karenge. Shukriya!';
}

Uri whatsAppUri(DueBill b, {double? partyTotal}) {
  final digits = whatsAppDigits(b.partyPhone);
  return Uri.parse('https://wa.me/$digits?text=${Uri.encodeComponent(reminderMessage(b, partyTotal: partyTotal))}');
}

/// Amanat / Loan party ka reminder (Customer.kind + returnDate). `closing` = LIVE party balance
/// (opening + ledger + stuck), sirf dikhane ke liye.
class ReturnReminder {
  final int partyId;
  final String partyName;
  final String partyPhone;
  final String kind; // 'amanat' | 'loan'
  final int returnDate; // 0 = set nahi
  final double closing;

  /// Customer ka opening balance (entries is mein jama hoti hain) aur alag alag entries.
  final double opening;
  final List<ReturnEntry> entries;

  const ReturnReminder({
    required this.partyId,
    required this.partyName,
    required this.partyPhone,
    required this.kind,
    required this.returnDate,
    required this.closing,
    this.opening = 0,
    this.entries = const [],
  });

  bool get isAmanat => kind == 'amanat';

  /// Entries ka kul (musbat) — kitni baar kitna liya / diya.
  double get entriesTotal => entries.fold<double>(0.0, (a, e) => a + e.amount);

  /// Entries ke bahar ka (purana / opening) hissa, musbat amount. 0 = koi nahi.
  double get baseAmount {
    final base = opening - signedReturnTotal(kind, entries);
    return base.abs() < 0.009 ? 0.0 : base.abs();
  }
}

enum ReturnEntryResult { ok, notFound, kindMismatch, invalidAmount, nothingToSettle }

/// Sort: date wale pehle (purani date pehle), phir "date nahi" wale (naam se).
List<ReturnReminder> sortReturnReminders(List<ReturnReminder> list) {
  final out = [...list];
  out.sort((a, b) {
    final aNo = a.returnDate <= 0, bNo = b.returnDate <= 0;
    if (aNo != bNo) return aNo ? 1 : -1;
    final c = a.returnDate.compareTo(b.returnDate);
    return c != 0 ? c : a.partyName.toLowerCase().compareTo(b.partyName.toLowerCase());
  });
  return out;
}

/// English message: amanat (deposit) => "time to return your deposit", loan => "loan repayment is due".
String returnReminderMessage(ReturnReminder r) {
  return r.isAmanat
      ? 'Assalam o Alaikum ${r.partyName}, it is time to return your deposit. Please contact us. Thank you!'
      : 'Assalam o Alaikum ${r.partyName}, your loan repayment is due. Please pay as soon as possible. Thank you!';
}

Uri returnWhatsAppUri(ReturnReminder r) {
  final digits = whatsAppDigits(r.partyPhone);
  return Uri.parse('https://wa.me/$digits?text=${Uri.encodeComponent(returnReminderMessage(r))}');
}

/// Wapsi ki tarikh AAJ ya guzar chuki wali Amanat / Loan parties (tarikh set ho). Purani pehle.
/// Roz ki notification (`ReturnAlertService`) isi se tay hoti hai; tarikh na ho to notification nahi.
List<ReturnReminder> returnDueNow(List<ReturnReminder> all, {required int nowMillis}) {
  final d = DateTime.fromMillisecondsSinceEpoch(nowMillis);
  final tomorrow = DateTime(d.year, d.month, d.day + 1).millisecondsSinceEpoch;
  return sortReturnReminders([
    for (final r in all)
      if (r.returnDate > 0 && r.returnDate < tomorrow) r,
  ]);
}

/// Notification ka matan: kitni parties, pehle 3 ke naam, aur kitni ki tarikh guzar chuki.
String returnAlertBody(List<ReturnReminder> due, {required int nowMillis}) {
  final today = startOfDayMillis(nowMillis);
  final overdue = due.where((r) => r.returnDate < today).length;
  final names = due.take(3).map((r) => r.partyName).join(', ');
  final more = due.length > 3 ? ' +${due.length - 3}' : '';
  final b = StringBuffer('${due.length} Deposit/Loan return dates are due: $names$more');
  if (overdue > 0) b.write(' ($overdue overdue)');
  b.write('. Tap to view.');
  return b.toString();
}
