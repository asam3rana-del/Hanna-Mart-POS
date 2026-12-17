part of 'sale_repository.dart';

// SaleRepository ka hissa — sale_repository.dart se alag kiya (sirf jagah badli, code wahi; setState => _set).

extension SaleRepositoryQuick on SaleRepository {
  // --------------------------------------------------------- Customer's rate

  /// Last rate charged to [customerId] for [barcode] (most recent, returned
  /// sales excluded) — powers "use this customer's usual rate". Any DB error
  /// just means "no suggestion". Mirrors `lastRateForCustomerItem()`.
  Future<CustomerItemRate?> lastRateForCustomerItem(int customerId, String barcode) async {
    try {
      final db = await AppDatabase.instance.database;
      final rows = await db.rawQuery(
        'SELECT si.unitPrice AS unitPrice, si.unit AS unit, s.createdAt AS soldAt FROM sale_items si '
        'JOIN sales s ON si.invoice = s.invoice '
        "WHERE si.barcode = ? AND s.customerId = ? AND s.status != 'returned' "
        'ORDER BY s.createdAt DESC LIMIT 1',
        [barcode, customerId],
      );
      if (rows.isEmpty) return null;
      return CustomerItemRate(
        (rows.first['unitPrice'] as num).toDouble(),
        (rows.first['unit'] as String?) ?? '',
        (rows.first['soldAt'] as num?)?.toInt() ?? 0,
      );
    } catch (_) {
      return null;
    }
  }

  // ---------------------------------------------------------------- Quick Sale

  /// Mirrors `saveQuickSale()` (RoomSaleRepository): single item, retail,
  /// no discount. Blank customer = cash (fully paid); a name = 100% credit.
  /// Whole write path is one transaction. Throws [SaleStockException],
  /// [SaleCreditLimitException] (unless [overrideCreditLimit]) or
  /// [ArgumentError] for a bad qty/rate.
  Future<QuickSaleSaveResult> saveQuickSale({
    required Product product,
    required double qty,
    required double price,
    required String unit,
    required String customerName,
    bool overrideCreditLimit = false,
  }) async {
    if (!qty.isFinite || qty <= 0.0) throw ArgumentError('Qty finite aur 0 se zyada honi chahiye');
    if (!price.isFinite || price < 0.0) throw ArgumentError('Rate finite aur negative nahi ho sakta');

    final name = customerName.trim();
    final isCredit = name.isNotEmpty;
    // Bill total poore rupee par (nearest Rs), jaise saveSale() / DiscountCalculator.
    final amount = (qty * price).roundToDouble();
    if (!amount.isFinite) throw ArgumentError('Sale total finite hona chahiye');

    final db = await AppDatabase.instance.database;
    var resultInvoice = '';

    if (overrideCreditLimit && !await CreditOverridePolicy.currentUserMayOverride()) {
      throw ArgumentError('Credit limit se upar ka bill save karne ke liye admin ya manager ki ijazat zaroori hai.');
    }

    if (isCredit && !overrideCreditLimit) {
      final cr = await db.query('customers', where: 'LOWER(name) = ?', whereArgs: [name.toLowerCase()], limit: 1);
      if (cr.isNotEmpty) {
        final c = Customer.fromMap(cr.first);
        if (c.creditLimit > 0.0) {
          await _serverCreditCheck(
              customer: c,
              amount: amount,
              reservationId: 'qs:${DeviceTag.current}:${DateTime.now().microsecondsSinceEpoch}');
        }
      }
    }

    await db.transaction((txn) async {
      if (isCredit && !overrideCreditLimit) {
        final customerRows = await txn.query('customers', where: 'LOWER(name) = ?',
            whereArgs: [name.toLowerCase()], limit: 1);
        if (customerRows.isNotEmpty) {
          final existing = Customer.fromMap(customerRows.first);
          if (existing.creditLimit > 0.0) {
            final liveRunning = await PartyRepository.instance.liveCustomerBalanceIn(txn, existing.id!);
            final projected = partyClosing(opening: existing.openingBalance, running: liveRunning,
                stuck: existing.stuckBalance) + amount;
            if (projected > existing.creditLimit + 0.009) {
              throw SaleCreditLimitException(existing.name, existing.creditLimit, projected);
            }
          }
        }
      }

      final rows = await txn.query('products', where: 'barcode=?', whereArgs: [product.barcode], limit: 1);
      if (rows.isEmpty) throw SaleStockException('Stock badal gaya hai, dobara try karen');
      final current = Product.fromMap(rows.first);
      final smallest = current.toSmallestUnits(qty, unit);
      if (!hasEnoughStock(current.stock, smallest) && !await StockPolicy.readFrom(txn)) {
        throw SaleStockException('Stock badal gaya hai, dobara try karen');
      }
      if (!current.isValidSmallestQty(smallest)) {
        throw ArgumentError('Qty ($qty $unit) whole ${current.smallestUnitName()} mein convert nahi hoti');
      }

      final now = DateTime.now().millisecondsSinceEpoch;
      int? customerId;
      if (isCredit) {
        final custRows = await txn.query('customers', where: 'LOWER(name)=?', whereArgs: [name.toLowerCase()], limit: 1);
        if (custRows.isNotEmpty) {
          customerId = custRows.first['id'] as int;
        } else {
          customerId = await txn.insert('customers', {
            'name': name,
            'phone': '',
            'creditLimit': 0.0,
            'openingBalance': 0.0,
            'balance': 0.0,
            'updatedAt': now,
            'dirty': 1,
          });
          await SyncQueueHelper.enqueueCustomer(txn, customerId);
        }
      }

      final factor = current.smallestUnitFactor();
      final costPerSmallest = costPerSmallestOf(current.cost, factor);
      final lineCost = smallest * costPerSmallest;
      // costPending: stock se na dhaka hissa (ya cost 0) — purchase aane par asal cost bhari jayegi.
      final quickPending = CostBackfill.pendingForSale(
        needed: smallest,
        stockBefore: current.stock,
        costPerSmallest: costPerSmallest,
        lineCost: lineCost,
      );

      final invoice = nextInvoiceNumber(now);
      final dup = await txn.query('sales', where: 'invoice=?', whereArgs: [invoice], limit: 1);
      if (dup.isNotEmpty) {
        throw SaleStockException('Invoice number "$invoice" pehle se mojood hai. Dobara try karen.');
      }

      final paid = isCredit ? 0.0 : amount;
      final method = isCredit ? 'credit' : 'cash';

      await txn.insert(
        'sales',
        Sale(
          invoice: invoice,
          customerId: customerId,
          subtotal: amount,
          discount: 0.0,
          tax: 0.0,
          total: amount,
          paid: paid,
          paymentMethod: method,
          saleType: 'retail',
          createdAt: now,
          updatedAt: now,
        ).toMap(),
      );
      await txn.insert('sale_items', {
        'invoice': invoice,
        'barcode': current.barcode,
        'product': current.name,
        'qty': qty,
        'unit': unit,
        'unitPrice': price,
        'cost': lineCost,
        'amount': amount,
        'conversionFactor': current.smallestPerUnitOf(unit),
        'pendingQty': quickPending.pendingQty,
        'pendingEst': quickPending.pendingEst,
      });

      await txn.rawUpdate(
        'UPDATE products SET stock = stock - ?, dirty = 1, updatedAt = ? WHERE barcode = ?',
        [smallest, now, current.barcode],
      );
      await SyncQueueHelper.enqueueStockDelta(txn, current.barcode, -smallest);
      await StockLedger.log(txn,
          barcode: current.barcode, type: MovementType.sale, signedQty: -smallest, reference: invoice, now: now);
      if (isCredit && customerId != null) {
        await BalanceWriter.add(txn,
            customer: true, partyId: customerId, delta: amount, reason: BalanceReason.quickSale, reference: invoice);
      }

      await _enqueueSync(txn, 'sale', invoice, 'create', {
        'invoice': invoice,
        'customerId': customerId,
        'total': amount,
        'paid': paid,
        'itemCount': 1,
        'quick': true,
      });

      if (paid > 0) {
        final cashTx = CashTransaction(
          type: 'IN',
          method: method,
          amount: paid,
          reason: 'Quick Sale',
          reference: invoice,
          createdAt: now,
        );
        final id = await txn.insert('cash_transactions', cashTx.toMap());
        await _enqueueSync(txn, 'cash_transaction', id.toString(), 'create', cashTx.toMap());
      }
      resultInvoice = invoice;
    });

    await ProductRepository.instance.refresh();
    await CustomerRepository.instance.refresh();
    await _notify();
    return QuickSaleSaveResult(resultInvoice, isCredit);
  }

  /// Best-selling product names over the last 30 days (top 5), used to put
  /// them first in the Quick Sale item list. Mirrors `topProductNames()`;
  /// any DB error just returns an empty list, like the Kotlin version.
  Future<List<String>> topProductNames() async {
    try {
      final db = await AppDatabase.instance.database;
      final now = DateTime.now().millisecondsSinceEpoch;
      final since = now - const Duration(days: 30).inMilliseconds;
      final rows = await db.rawQuery(
        "SELECT product, SUM(qty) AS totalQty FROM sale_items "
        "WHERE invoice IN (SELECT invoice FROM sales WHERE createdAt BETWEEN ? AND ? AND status != 'returned') "
        "GROUP BY product ORDER BY totalQty DESC LIMIT 5",
        [since, now],
      );
      return rows.map((r) => r['product'] as String).toList();
    } catch (_) {
      return const [];
    }
  }

  // ------------------------------------------------------------ Hold / Recall

  /// Sale holds only (`HOLD...`), newest first. Purchase holds (`PHOLD...`)
  /// live in the same table and must never show up here.
  Future<List<HeldBill>> heldBills() async {
    final db = await AppDatabase.instance.database;
    final rows = await db.query(
      'held_bills',
      where: "holdId LIKE 'HOLD%'",
      orderBy: 'createdAt DESC',
    );
    return rows.map(HeldBill.fromMap).toList();
  }

  /// Mirrors HoldBillUseCase: id = "HOLD" + millis.
  Future<void> holdBill(String payload) async {
    final db = await AppDatabase.instance.database;
    final now = DateTime.now().millisecondsSinceEpoch;
    await db.insert('held_bills', HeldBill(holdId: 'HOLD$now', payload: payload, createdAt: now).toMap());
  }

  Future<void> deleteHeldBill(HeldBill bill) async {
    final db = await AppDatabase.instance.database;
    await db.delete('held_bills', where: 'holdId=?', whereArgs: [bill.holdId]);
  }

  /// SyncQueueHelper.enqueueLegacy: asal payload DB se (Android shape) — hamesha data likhne ke BAAD.
  Future<void> _enqueueSync(Transaction txn, String entityType, String entityId, String operation,
          Map<String, Object?> payload) =>
      SyncQueueHelper.enqueueLegacy(txn, entityType, entityId, operation, payload);

  String _trimNum(double v) => v == v.truncateToDouble() ? v.toInt().toString() : v.toString();
}
