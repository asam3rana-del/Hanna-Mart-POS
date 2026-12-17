import 'package:intl/intl.dart';

import '../db/sale_repository.dart' show SaleLine;
import 'branding.dart';
import '../app_info.dart';

String _qty(double v) {
  if (v == v.truncateToDouble()) return v.toInt().toString();
  return v.toStringAsFixed(3).replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '');
}

/// PREMIUM text receipt (WhatsApp / Copy): poora bill ``` (monospace) mein jata hai taake columns seedhe rahein.
/// Bhaari lakeer `═`, halki `─`; dukaan ka naam `✦ … ✦`; title do bhaari lakeeron ke beech; TOTAL / NET apni
/// bhaari patti mein. Labels wahi (Invoice:, Customer:, TOTAL, DUE, Prev / Net Balance …) — tests aur aadat.
class ReceiptFmt {
  final int width;
  const ReceiptFmt(this.width);

  String center(String t) => t.length >= width ? t : ' ' * ((width - t.length) ~/ 2) + t;

  String row(String left, String right) {
    final space = width - left.length - right.length;
    if (space >= 1) return left + ' ' * space + right;
    return '$left\n${' ' * (width - right.length)}$right';
  }

  String get heavy => '═' * width;
  String get light => '─' * width;

  /// ✦ Dukaan ✦ / malik / phone, phir ═ TITLE ═ (title khali => sirf ek lakeer).
  void header(StringBuffer b, {required String shopName, String owner = '', String phone = '', String title = '', String subtitle = ''}) {
    final name = shopName.trim().isEmpty ? AppInfo.defaultShopName : shopName.trim();
    b.writeln(center(name.length + 4 <= width ? '✦ $name ✦' : name));
    if (owner.trim().isNotEmpty) b.writeln(center(owner.trim()));
    if (phone.trim().isNotEmpty) b.writeln(center(phone.trim()));
    b.writeln(heavy);
    if (title.isNotEmpty) {
      b.writeln(center(title));
      if (subtitle.isNotEmpty) b.writeln(center(subtitle));
      b.writeln(heavy);
    }
  }

  /// Bhaari patti mein ek ahem raqam (TOTAL / NET BILL).
  void grand(StringBuffer b, String label, String value) {
    b.writeln(heavy);
    b.writeln(row(label, value));
    b.writeln(heavy);
  }

  void thanks(StringBuffer b, String line) {
    b.writeln(light);
    b.writeln(center(line));
    powered(b);
  }

  /// Sab se neeche: Powered by Hanna Solutions + number (branding.dart).
  void powered(StringBuffer b) {
    b.writeln(center(poweredByText));
    b.writeln(center(poweredByPhone));
  }
}

String _when(DateTime d) => DateFormat('dd/MM/yyyy  hh:mm a').format(d);

/// Plain-text customer bill (32 columns — a standard 58mm thermal roll), used
/// by the Print/Share preview and as the plain-text (Copy / WhatsApp) bill.
/// Pure function so it is unit-tested.
String buildSaleBillText({
  required String shopName,
  String shopOwner = '',
  String shopPhone = '',
  required String invoice,
  required DateTime date,
  required String customer,
  required List<SaleLine> lines,
  required double subtotal,
  required double discount,
  required double total,
  required double paid,
  String paymentMethod = 'Cash',
  double? netBalance,
  int width = 32,
  List<({String name, double qty, String unit, double amount})> returns = const [],
  List<({String name, double qty, String unit})> later = const [],
}) {
  final b = StringBuffer();
  final f = ReceiptFmt(width);
  f.header(b, shopName: shopName, owner: shopOwner, phone: shopPhone, title: 'SALE INVOICE');
  b.writeln('Invoice: $invoice');
  b.writeln('Date: ${_when(date)}');
  b.writeln('Customer: ${customer.trim().isEmpty ? 'Walk-in' : customer.trim()}');
  b.writeln(f.light);
  for (var n = 0; n < lines.length; n++) {
    final l = lines[n];
    b.writeln('${n + 1}. ${l.itemName}');
    b.writeln(f.row('   ${_qty(l.qty)} ${l.unit} x ${l.unitPrice.toStringAsFixed(2)}', l.amount.round().toString()));
  }
  b.writeln(f.light);
  b.writeln('Total Items: ${lines.length}');
  b.writeln(f.row('Subtotal', subtotal.round().toString()));
  if (discount > 0.009) b.writeln(f.row('Discount', '-${discount.round()}'));
  var net = total;
  if (returns.isEmpty) {
    f.grand(b, 'TOTAL', 'Rs ${total.round()}');
  } else {
    // Poora bill upar; wapsi neeche minus, baqaya net par.
    b.writeln(f.row('Bill', total.round().toString()));
    for (final r in returns) {
      b.writeln(f.row('Return: ${r.name} ${_qty(r.qty)} ${r.unit}', '-${r.amount.round()}'));
      net -= r.amount;
    }
    f.grand(b, 'NET BILL', 'Rs ${net.round()}');
  }
  b.writeln(f.row('Paid ($paymentMethod)', paid.round().toString()));
  final due = net - paid;
  if (due > 0.009) b.writeln(f.row('DUE', due.round().toString()));
  if (netBalance != null) {
    b.writeln(f.light);
    b.writeln(f.row('Prev Balance', (netBalance - due).round().toString()));
    b.writeln(f.row('Net Balance', netBalance.round().toString()));
  }
  if (later.isNotEmpty) {
    // Bill poora laga hai; ye maal customer ko abhi diya nahi — dukaan ke zimme.
    b.writeln(f.light);
    b.writeln(f.center('BAAD MEIN DENA'));
    b.writeln(f.center('(abhi nahi diya)'));
    for (final l in later) {
      b.writeln(f.row('* ${l.name}', '${_qty(l.qty)} ${l.unit}'.trim()));
    }
  }
  f.thanks(b, 'Thank you! Please visit again.');
  return b.toString();
}

/// Plain-text supplier (purchase) bill — Kotlin BillPreviewActivity type "purchase" (party label
/// "Supplier"). Copy / WhatsApp text. Pure function => tested.
/// [lines] = (naam, qty, unit, unitCost, amount).
String buildPurchaseBillText({
  required String shopName,
  String shopOwner = '',
  String shopPhone = '',
  required String billNo,
  required DateTime date,
  required String supplier,
  required List<({String name, double qty, String unit, double unitCost, double amount})> lines,
  required double subtotal,
  required double discount,
  required double total,
  required double paid,
  String paymentMethod = 'Cash',
  double? netBalance,
  int width = 32,
}) {
  final b = StringBuffer();
  final f = ReceiptFmt(width);
  f.header(b, shopName: shopName, owner: shopOwner, phone: shopPhone, title: 'PURCHASE BILL');
  b.writeln('Bill No: $billNo');
  b.writeln('Date: ${_when(date)}');
  b.writeln('Supplier: ${supplier.trim().isEmpty ? 'Cash Purchase' : supplier.trim()}');
  b.writeln(f.light);
  for (var n = 0; n < lines.length; n++) {
    final l = lines[n];
    b.writeln('${n + 1}. ${l.name}');
    b.writeln(f.row('   ${_qty(l.qty)} ${l.unit} x ${l.unitCost.toStringAsFixed(2)}', l.amount.round().toString()));
  }
  b.writeln(f.light);
  b.writeln('Total Items: ${lines.length}');
  b.writeln(f.row('Subtotal', subtotal.round().toString()));
  if (discount > 0.009) b.writeln(f.row('Discount', '-${discount.round()}'));
  f.grand(b, 'TOTAL', 'Rs ${total.round()}');
  b.writeln(f.row('Paid ($paymentMethod)', paid.round().toString()));
  final due = total - paid;
  if (due > 0.009) b.writeln(f.row('DUE', due.round().toString()));
  if (netBalance != null) {
    b.writeln(f.light);
    b.writeln(f.row('Prev Balance', (netBalance - due).round().toString()));
    b.writeln(f.row('Net Balance', netBalance.round().toString()));
  }
  b.writeln(f.heavy);
  f.powered(b);
  return b.toString();
}

/// Purchase RETURN receipt (supplier ko dikhane ke liye ke maal wapas hua aur uska balance minus hua).
String buildPurchaseReturnText({
  required String shopName,
  String shopOwner = '',
  String shopPhone = '',
  required String billNo,
  required DateTime date,
  required String supplier,
  required List<({String name, double qty, String unit, double unitCost, double amount})> lines,
  required double returnedTotal,
  double? balanceBefore,
  double? balanceAfter,
  double? billTotal,
  double? netTotal,
  int returnCount = 1,
  int width = 32,
}) {
  final b = StringBuffer();
  final f = ReceiptFmt(width);
  f.header(b, shopName: shopName, owner: shopOwner, phone: shopPhone, title: 'PURCHASE RETURN', subtitle: '(Maal wapsi)');
  b.writeln('Bill No: $billNo');
  b.writeln('Date: ${_when(date)}');
  b.writeln('Supplier: ${supplier.trim().isEmpty ? '-' : supplier.trim()}');
  b.writeln(f.light);
  b.writeln(f.center('RETURNED ITEMS'));
  for (var n = 0; n < lines.length; n++) {
    final l = lines[n];
    b.writeln('${n + 1}. ${l.name}');
    b.writeln(f.row('   ${_qty(l.qty)} ${l.unit} x ${l.unitCost.toStringAsFixed(2)}', '-${l.amount.round()}'));
  }
  b.writeln(f.light);
  if (returnCount > 1) b.writeln('($returnCount returns is bill par)');
  if (billTotal != null) b.writeln(f.row('Bill total', billTotal.round().toString()));
  b.writeln(f.row('Returned', '-${returnedTotal.round()}'));
  if (netTotal != null) f.grand(b, 'Net', 'Rs ${netTotal.round()}');
  if (balanceBefore != null && balanceAfter != null) {
    b.writeln(f.light);
    b.writeln(f.row('Balance before', balanceBefore.round().toString()));
    b.writeln(f.row('Balance now', balanceAfter.round().toString()));
    b.writeln(f.heavy);
    b.writeln(f.center('Supplier balance Rs ${returnedTotal.round()} kam hua'));
  }
  b.writeln(f.heavy);
  f.powered(b);
  return b.toString();
}

/// Sale RETURN receipt (customer ko dikhane ke liye ke maal wapas hua aur uska balance minus hua).
String buildSaleReturnText({
  required String shopName,
  String shopOwner = '',
  String shopPhone = '',
  required String invoice,
  required DateTime date,
  required String customer,
  required List<({String name, double qty, String unit, double rate, double amount})> lines,
  required double returnedTotal,
  double? balanceBefore,
  double? balanceAfter,
  double? billTotal,
  double? netTotal,
  int returnCount = 1,
  int width = 32,
}) {
  final b = StringBuffer();
  final f = ReceiptFmt(width);
  f.header(b, shopName: shopName, owner: shopOwner, phone: shopPhone, title: 'SALE RETURN', subtitle: '(Maal wapsi)');
  b.writeln('Invoice: $invoice');
  b.writeln('Date: ${_when(date)}');
  b.writeln('Customer: ${customer.trim().isEmpty ? 'Walk-in' : customer.trim()}');
  b.writeln(f.light);
  b.writeln(f.center('RETURNED ITEMS'));
  for (var n = 0; n < lines.length; n++) {
    final l = lines[n];
    b.writeln('${n + 1}. ${l.name}');
    b.writeln(f.row('   ${_qty(l.qty)} ${l.unit} x ${l.rate.toStringAsFixed(2)}', '-${l.amount.round()}'));
  }
  b.writeln(f.light);
  if (returnCount > 1) b.writeln('($returnCount returns is bill par)');
  if (billTotal != null) b.writeln(f.row('Bill total', billTotal.round().toString()));
  b.writeln(f.row('Returned', '-${returnedTotal.round()}'));
  if (netTotal != null) f.grand(b, 'Net', 'Rs ${netTotal.round()}');
  if (balanceBefore != null && balanceAfter != null) {
    b.writeln(f.light);
    b.writeln(f.row('Balance before', balanceBefore.round().toString()));
    b.writeln(f.row('Balance now', balanceAfter.round().toString()));
    b.writeln(f.heavy);
    b.writeln(f.center('Customer balance Rs ${returnedTotal.round()} kam hua'));
  }
  b.writeln(f.heavy);
  f.powered(b);
  return b.toString();
}

/// Kotlin sharePurchase(): chhota summary text (supplier, bill no, amount, balance, date).
String buildPurchaseShareText({
  required String supplier,
  required String billNo,
  required double total,
  required double balance,
  required DateTime date,
}) =>
    [
      'Purchase Bill',
      'Supplier: $supplier',
      'Bill No: $billNo',
      'Amount: Rs ${total.round()}',
      'Balance: Rs ${balance.round()}',
      'Date: ${DateFormat('dd MMM yyyy').format(date)}',
    ].join('\n');
