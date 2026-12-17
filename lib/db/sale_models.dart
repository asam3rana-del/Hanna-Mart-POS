part of 'sale_repository.dart';

// sale_repository.dart se alag kiya (sirf jagah badli, code wahi).

/// One line the user has added to the sale bill before saving — mirrors
/// `SaleLine` (domain) used by SaleActivity.kt's `lines` list. The unit
/// ladder fields are snapshotted so a held bill can be recalled later even if
/// the product's units were edited in between (same as the Kotlin app).
class SaleLine {
  final String itemName;
  final String barcode;
  final double qty;
  final String unit;
  final double unitPrice;
  final double cost;
  final double amount;
  final String mainUnit;
  final String secondaryUnit;
  final double secondaryUnitQty;
  final String tertiaryUnit;
  final double tertiaryUnitQty;

  const SaleLine({
    required this.itemName,
    required this.barcode,
    required this.qty,
    required this.unit,
    required this.unitPrice,
    required this.cost,
    required this.amount,
    this.mainUnit = '',
    this.secondaryUnit = '',
    this.secondaryUnitQty = 0.0,
    this.tertiaryUnit = '',
    this.tertiaryUnitQty = 0.0,
  });

  SaleLine copyWith({double? qty, String? unit, double? unitPrice, double? cost, double? amount}) => SaleLine(
        itemName: itemName,
        barcode: barcode,
        qty: qty ?? this.qty,
        unit: unit ?? this.unit,
        unitPrice: unitPrice ?? this.unitPrice,
        cost: cost ?? this.cost,
        amount: amount ?? this.amount,
        mainUnit: mainUnit,
        secondaryUnit: secondaryUnit,
        secondaryUnitQty: secondaryUnitQty,
        tertiaryUnit: tertiaryUnit,
        tertiaryUnitQty: tertiaryUnitQty,
      );
}

/// Thrown to abort the transaction early (e.g. stock changed under us) —
/// mirrors SaveAbortedException in SaleActivity.kt.
class SaleStockException implements Exception {
  final String message;
  SaleStockException(this.message);
  @override
  String toString() => message;
}

/// Thrown BEFORE anything is written when a credit bill would push a known
/// customer past their credit limit. The screen shows a confirm dialog and,
/// only if the cashier agrees, saves again with `overrideCreditLimit: true`.
/// Mirrors SaveSaleResult / QuickSaleResult.CreditLimitExceeded.
class SaleCreditLimitException implements Exception {
  final String customerName;
  final double creditLimit;
  final double projectedBalance;
  SaleCreditLimitException(this.customerName, this.creditLimit, this.projectedBalance);
  @override
  String toString() =>
      '$customerName ki credit limit ${creditLimit.toStringAsFixed(0)} hai, is bill ke baad balance ${projectedBalance.toStringAsFixed(0)} ho jayega';
}

/// Server-side (cross-device) credit pre-check. No-op unless "Server credit-limit check" is ON and the
/// device is online; any failure => proceed on the local check (fail-open, see CreditGuard).
Future<void> _serverCreditCheck({
  required Customer customer,
  required double amount,
  required String reservationId,
}) async {
  if (amount <= 0.009) return;
  final r = await CreditGuard.instance.reserve(
    customerId: SyncQueueHelper.customerEntityId(customer.toMap()),
    amount: amount,
    reservationId: reservationId,
  );
  if (r.status == CreditCheckStatus.blocked) {
    throw SaleCreditLimitException(customer.name, r.creditLimit ?? customer.creditLimit, r.projected ?? 0.0);
  }
}

/// Mirrors QuickSaleSaveResult.
class QuickSaleSaveResult {
  final String invoice;
  final bool isCredit;
  const QuickSaleSaveResult(this.invoice, this.isCredit);
}

/// Everything the Sale screen needs to re-open a saved bill for editing.
/// Mirrors `SaleForEdit`.
class SaleForEdit {
  final Sale sale;
  final List<SaleItem> items;
  final String customerName;
  final List<SaleLine> lines;

  /// Non-empty only when the bill was saved with 2+ payment rows, so the
  /// screen can re-open the Split Payment dialog pre-filled.
  final List<PayEntry> payments;
  const SaleForEdit(this.sale, this.items, this.customerName, this.lines, [this.payments = const []]);
}

/// Last rate charged to a customer for an item. Mirrors `CustomerItemRate`.
class CustomerItemRate {
  final double unitPrice;
  final String unit;

  /// Us sale ka waqt (ms) jis par ye rate laga tha; 0 = pata nahi.
  final int soldAt;
  const CustomerItemRate(this.unitPrice, this.unit, [this.soldAt = 0]);
}

/// Removes [linkedPaid] (money already recorded by bill-linked payments, each
/// with its own cash row) from the front of the bill's cash-in [rows], so an
/// edited bill never counts it twice. Rows that reach zero are dropped.
/// Mirrors the `linkedToSkip` loop in Kotlin `RoomSaleRepository.saveSale()`.
List<PayEntry> subtractLinkedPaid(List<PayEntry> rows, double linkedPaid) {
  var skip = linkedPaid;
  final out = <PayEntry>[];
  for (final row in rows) {
    var amount = row.amount;
    if (skip > 0.009) {
      final cut = skip < amount ? skip : amount;
      amount -= cut;
      skip -= cut;
    }
    if (amount <= 0.009) continue;
    out.add(PayEntry(row.method, amount));
  }
  return out;
}

/// Sale return ke baad receipt banane ke liye natija.
class SaleReturnResult {
  final String invoice;
  final double returnedTotal;
  final String customerName;
  final double customerBalanceBefore;

  /// Customer ka naya balance (musbat = us ne dena hai). Return se ye kam hota hai.
  final double customerBalanceAfter;
  const SaleReturnResult({
    required this.invoice,
    required this.returnedTotal,
    required this.customerName,
    required this.customerBalanceBefore,
    required this.customerBalanceAfter,
  });
}
