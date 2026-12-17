import 'dart:convert';
import 'dart:math' as math;

import 'package:intl/intl.dart';

import '../services/sale_hold_recall.dart';
import '../utils/discount_calculator.dart';

/// ORDER + ADVANCE (Dec 2026): customer saman ka order de kar advance de jata hai; saman baad mein.
///
/// Hisaab ka usool — naya paisa-hisaab NAHI:
/// * Advance = customer ki AAM payment (khata / cash / sync / recycle bin sab pehle jaisa). Order sirf us payment ka
///   [advanceRef] yaad rakhta hai. Is liye khata hamesha sahi: advance jama => balance minus (advance).
/// * Saman dete waqt order => Sale screen; aam (udhaar / jitna mile) sale. Advance khud kat jata hai kyunke wo
///   pehle hi khata mein hai. Sale save => order "delivered" (invoice ke saath).
/// * Cancel: advance wapas kiya => wahi payment hazf (Recycle Bin mein); warna advance khata mein jama rehta hai.
///
/// Sync: `app_settings` key `customer_order:<id>` (har order alag key — do devices takrate nahi; Firestore rules
/// mein koi tabdeeli nahi chahiye). Kabhi hazf nahi hota, sirf status badalta hai.
class CustomerOrder {
  static const keyPrefix = 'customer_order:';
  static const open = 'open', delivered = 'delivered', cancelled = 'cancelled';

  final String id;
  final int createdAt;
  final int updatedAt;
  final String customerName;
  final String phone;
  final HeldSaleDraft draft;
  final double advance;
  final String advanceMethod;
  final String advanceRef; // payments.reference ('' = advance nahi liya)
  final int deliveryDate; // din ki millis, 0 = tay nahi
  final String note;
  final String status;
  final String saleInvoice;
  final String createdBy;

  const CustomerOrder({
    required this.id,
    required this.createdAt,
    required this.updatedAt,
    required this.customerName,
    this.phone = '',
    required this.draft,
    this.advance = 0,
    this.advanceMethod = 'Cash',
    this.advanceRef = '',
    this.deliveryDate = 0,
    this.note = '',
    this.status = open,
    this.saleInvoice = '',
    this.createdBy = '',
  });

  String get key => '$keyPrefix$id';
  String get number => orderNumber(createdAt);
  bool get isOpen => status == open;

  double get subtotal => draft.lines.fold(0.0, (s, l) => s + l.amount);
  double get discountInput => double.tryParse(draft.discountText.trim()) ?? 0.0;

  /// Sale screen jaisa hisaab (discount clamp, poore rupay).
  double get total => DiscountCalculator.compute(subtotal, discountInput, 0).total;
  double get discount => DiscountCalculator.compute(subtotal, discountInput, 0).discount;

  /// Saman par baqi (advance ke baad) — kabhi minus nahi.
  double get remaining => math.max(0.0, total - advance);

  CustomerOrder copyWith({String? status, String? saleInvoice, int? updatedAt}) => CustomerOrder(
        id: id,
        createdAt: createdAt,
        updatedAt: updatedAt ?? this.updatedAt,
        customerName: customerName,
        phone: phone,
        draft: draft,
        advance: advance,
        advanceMethod: advanceMethod,
        advanceRef: advanceRef,
        deliveryDate: deliveryDate,
        note: note,
        status: status ?? this.status,
        saleInvoice: saleInvoice ?? this.saleInvoice,
        createdBy: createdBy,
      );

  Map<String, Object?> toJson() => {
        'v': 1,
        'id': id,
        'createdAt': createdAt,
        'updatedAt': updatedAt,
        'customerName': customerName,
        'phone': phone,
        'draft': encodeHold(draft),
        'advance': advance,
        'advanceMethod': advanceMethod,
        'advanceRef': advanceRef,
        'deliveryDate': deliveryDate,
        'note': note,
        'status': status,
        'saleInvoice': saleInvoice,
        'createdBy': createdBy,
      };

  String encode() => jsonEncode(toJson());

  /// Kharab / adhoori value => null (list se chup chap bahar; app na gire).
  static CustomerOrder? tryDecode(String raw) {
    try {
      final m = jsonDecode(raw);
      if (m is! Map) return null;
      final id = m['id'];
      final draftRaw = m['draft'];
      if (id is! String || id.isEmpty || draftRaw is! String) return null;
      double d(Object? v) => v is num && v.isFinite ? v.toDouble() : 0.0;
      int i(Object? v) => v is num ? v.toInt() : 0;
      String s(Object? v) => v is String ? v : '';
      final st = s(m['status']);
      return CustomerOrder(
        id: id,
        createdAt: i(m['createdAt']),
        updatedAt: i(m['updatedAt']),
        customerName: s(m['customerName']),
        phone: s(m['phone']),
        draft: decodeHold(draftRaw),
        advance: d(m['advance']),
        advanceMethod: s(m['advanceMethod']).isEmpty ? 'Cash' : s(m['advanceMethod']),
        advanceRef: s(m['advanceRef']),
        deliveryDate: i(m['deliveryDate']),
        note: s(m['note']),
        status: const {open, delivered, cancelled}.contains(st) ? st : open,
        saleInvoice: s(m['saleInvoice']),
        createdBy: s(m['createdBy']),
      );
    } catch (_) {
      return null;
    }
  }
}

/// PURE: `ORD-261210-1653`.
String orderNumber(int millis) =>
    'ORD-${DateFormat('yyMMdd-HHmm').format(DateTime.fromMillisecondsSinceEpoch(millis))}';

/// Khule pehle (jis ki tareekh pehle wo upar; tareekh na ho to neeche), phir baqi naye pehle.
List<CustomerOrder> sortOrders(Iterable<CustomerOrder> list) {
  int rank(CustomerOrder o) => o.isOpen ? 0 : 1;
  return list.toList()
    ..sort((a, b) {
      final r = rank(a).compareTo(rank(b));
      if (r != 0) return r;
      if (a.isOpen) {
        final ad = a.deliveryDate == 0 ? 8640000000000000 : a.deliveryDate;
        final bd = b.deliveryDate == 0 ? 8640000000000000 : b.deliveryDate;
        if (ad != bd) return ad.compareTo(bd);
      }
      return b.createdAt.compareTo(a.createdAt);
    });
}

// ---------------------------------------------------------------- yaad-dahani (alert)

/// PURE: calendar din ka farq (ghante nahi) — raat 11 baje bhi "kal" kal hi hai.
int orderDaysFromToday(CustomerOrder o, DateTime now) {
  final d = DateTime.fromMillisecondsSinceEpoch(o.deliveryDate);
  final a = DateTime.utc(d.year, d.month, d.day);
  final b = DateTime.utc(now.year, now.month, now.day);
  return a.difference(b).inDays;
}

/// Alert (user ki farmaish: sirf "is din dena hai"): khule orders jin ki tareekh AAJ hai. Tareekh guzar gayi aur
/// abhi diya nahi => wo bhi aaj ki list mein (alag "late" nahi — warna bhool jata). Tareekh na ho => alert nahi.
List<CustomerOrder> ordersDueToday(Iterable<CustomerOrder> all, DateTime now) => sortOrders(
    all.where((o) => o.isOpen && o.deliveryDate > 0 && orderDaysFromToday(o, now) <= 0));

/// Notification ki likhai: "Ali, Bilal, Chand +2".
String orderAlertBody(List<CustomerOrder> due, {int maxNames = 4}) {
  final shown = due.take(maxNames).map((o) => o.customerName).join(', ');
  return due.length > maxNames ? '$shown +${due.length - maxNames}' : shown;
}
