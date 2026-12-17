import 'bill_text.dart';
import '../db/sale_repository.dart' show SaleLine;

/// One printed bill row (sale ya purchase dono ke liye).
class BillItem {
  final String name;
  final double qty;
  final String unit;
  final double rate;
  final double amount;
  const BillItem({required this.name, required this.qty, required this.unit, required this.rate, required this.amount});
}

/// Bill par wapas hua maal (bill poora dikhta hai, ye neeche minus).
class BillReturn {
  final String name;
  final double qty;
  final String unit;
  final double amount;
  const BillReturn({required this.name, required this.qty, required this.unit, required this.amount});
}

/// "Baad mein dena" — bill par hai lekin customer ko abhi nahi diya (sale_items.laterQty).
class BillLater {
  final String name;
  final double qty;
  final String unit;
  const BillLater({required this.name, required this.qty, required this.unit});
}

/// Bill Preview / Print / WhatsApp ka saara data ek jagah.
/// Kotlin BillPreviewActivity ke intent extras ka Dart version.
class BillDoc {
  final bool isPurchase;
  final String shopName;
  final String shopOwner;
  final String shopPhone;
  final String receiptFooter;

  /// Invoice no (sale) ya Bill no (purchase).
  final String ref;
  final String partyName;
  final String partyPhone;
  final int? partyId;
  final DateTime date;
  final List<BillItem> items;
  final double subtotal;
  final double discount;
  final double total;
  final double paid;
  final String paymentMethod;

  /// Wapsi (sale). Ho to [items] / [subtotal] / [total] POORA bill (jaisa becha) hain; net = total - wapsi.
  final List<BillReturn> returns;

  /// Abhi na diya maal (sale) — bill ke neeche alag hissa; raqam par asar nahi (bill poora laga hai).
  final List<BillLater> later;

  const BillDoc({
    required this.isPurchase,
    required this.ref,
    required this.date,
    required this.items,
    required this.subtotal,
    required this.discount,
    required this.total,
    required this.paid,
    this.shopName = '',
    this.shopOwner = '',
    this.shopPhone = '',
    this.receiptFooter = '',
    this.partyName = '',
    this.partyPhone = '',
    this.partyId,
    this.paymentMethod = 'Cash',
    this.returns = const [],
    this.later = const [],
  });

  double get returnedTotal => returns.fold(0.0, (a, r) => a + r.amount);

  /// Wapsi ke baad bill (baqaya isi par).
  double get netTotal => total - returnedTotal;

  double get balance => netTotal - paid;

  BillDoc copyWith(
          {String? shopName,
          String? shopOwner,
          String? shopPhone,
          String? receiptFooter,
          String? partyPhone,
          int? partyId,
          List<BillLater>? later}) =>
      BillDoc(
        isPurchase: isPurchase,
        ref: ref,
        date: date,
        items: items,
        subtotal: subtotal,
        discount: discount,
        total: total,
        paid: paid,
        shopName: shopName ?? this.shopName,
        shopOwner: shopOwner ?? this.shopOwner,
        shopPhone: shopPhone ?? this.shopPhone,
        receiptFooter: receiptFooter ?? this.receiptFooter,
        partyName: partyName,
        partyPhone: partyPhone ?? this.partyPhone,
        partyId: partyId ?? this.partyId,
        paymentMethod: paymentMethod,
        returns: returns,
        later: later ?? this.later,
      );

  /// Plain 32-column text (Copy / WhatsApp).
  String toText({double? netBalance}) {
    if (isPurchase) {
      return buildPurchaseBillText(
        shopName: shopName,
        shopOwner: shopOwner,
        shopPhone: shopPhone,
        billNo: ref,
        date: date,
        supplier: partyName,
        lines: [for (final i in items) (name: i.name, qty: i.qty, unit: i.unit, unitCost: i.rate, amount: i.amount)],
        subtotal: subtotal,
        discount: discount,
        total: total,
        paid: paid,
        paymentMethod: paymentMethod,
        netBalance: netBalance,
      );
    }
    return buildSaleBillText(
      shopName: shopName,
      shopOwner: shopOwner,
      shopPhone: shopPhone,
      invoice: ref,
      date: date,
      customer: partyName,
      lines: [
        for (final i in items)
          SaleLine(itemName: i.name, barcode: '', qty: i.qty, unit: i.unit, unitPrice: i.rate, cost: 0, amount: i.amount),
      ],
      subtotal: subtotal,
      discount: discount,
      total: total,
      paid: paid,
      paymentMethod: paymentMethod,
      netBalance: netBalance,
      returns: [for (final r in returns) (name: r.name, qty: r.qty, unit: r.unit, amount: r.amount)],
      later: [for (final l in later) (name: l.name, qty: l.qty, unit: l.unit)],
    );
  }
}
