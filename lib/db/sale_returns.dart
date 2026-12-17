part of 'sale_repository.dart';

// SaleRepository ka hissa — sale_repository.dart se alag kiya (sirf jagah badli, code wahi; setState => _set).

extension SaleRepositoryReturns on SaleRepository {
  // ------------------------------------------------------------ Delete / Return

  /// Deletes a saved sale (admin only): gives its stock back, reverses its
  /// due/advance on the customer, and removes the bill, its items and its cash
  /// rows — one transaction. Mirrors `deleteSale()`.
  Future<void> deleteSale(String invoice) async {
    _requireAdmin();
    await BooksLock.ensureSaleOpen(invoice);
    final db = await AppDatabase.instance.database;
    Sale? deleted;
    await db.transaction((txn) async {
      final rows = await txn.query('sales', where: 'invoice=?', whereArgs: [invoice], limit: 1);
      if (rows.isEmpty) throw ArgumentError('Ye bill nahi mila');
      final sale = Sale.fromMap(rows.first);
      final itemRows = await txn.query('sale_items', where: 'invoice=?', whereArgs: [invoice]);
      final now = DateTime.now().millisecondsSinceEpoch;
      // Returned sale ka stock aur customer ka due returnSale() mein pehle hi ulta ho chuka hai —
      // delete par dobara karne se stock do baar barh jata aur customer ka balance do baar ghat jata tha.
      final alreadyReturned = sale.status == 'returned';

      if (!alreadyReturned) {
        for (final r in itemRows) {
          final si = SaleItem.fromMap(r);
          final pr = await txn.query('products', where: 'barcode=?', whereArgs: [si.barcode], limit: 1);
          final product = pr.isEmpty ? null : Product.fromMap(pr.first);
          await _increaseStock(txn, si.barcode, saleItemSmallestQty(si, product), now,
              type: MovementType.saleReversal, reference: invoice);
        }
        final outstanding = sale.total - sale.paid;
        if (sale.customerId != null && outstanding.abs() > 0.009) {
          await _adjustCustomerBalance(txn, sale.customerId!, -outstanding, now, reference: invoice);
        }
      }
      // Recycle Bin: delete se pehle poora snapshot (bill + items + cash rows + bill-linked payments).
      final linkedPays = await txn.query('payments',
          where: 'billReference = ? AND reference != ?', whereArgs: [invoice, invoice]);
      final cashRefs = <String>{
        invoice,
        if (alreadyReturned) 'return:$invoice',
        for (final p in linkedPays) (p['reference'] as String?) ?? '',
      }..remove('');
      final cashRows = await txn.query('cash_transactions',
          where: 'reference IN (${List.filled(cashRefs.length, '?').join(',')})', whereArgs: cashRefs.toList());
      String who = 'Walk-in';
      if (sale.customerId != null) {
        final cr = await txn.query('customers', columns: ['name'], where: 'id = ?', whereArgs: [sale.customerId], limit: 1);
        if (cr.isNotEmpty) who = (cr.first['name'] as String?) ?? who;
      }
      await RecycleBinRepository.record(
        txn,
        kind: RecycleBinRepository.kindSale,
        refKey: invoice,
        title: 'Sale $invoice',
        subtitle: who,
        amount: sale.total,
        rows: {
          'sales': [Map<String, Object?>.from(rows.first)],
          'sale_items': [for (final r in itemRows) Map<String, Object?>.from(r)],
          'payments': [for (final r in linkedPays) Map<String, Object?>.from(r)],
          'cash_transactions': [for (final r in cashRows) Map<String, Object?>.from(r)],
          'meta': [
            {'alreadyReturned': alreadyReturned ? 1 : 0}
          ],
        },
      );

      await txn.delete('sale_items', where: 'invoice=?', whereArgs: [invoice]);
      await txn.delete('sales', where: 'invoice=?', whereArgs: [invoice]);
      await _deleteCashByReference(txn, invoice);
      // Return ki dated reversal rows bhi: asli rows hat gayin, akeli reversal cash book ko minus kar deti.
      if (alreadyReturned) await _deleteCashByReference(txn, 'return:$invoice');
      // Bill-linked payments must not survive as orphan standalone payments.
      await _voidLinkedPayments(txn, invoice, now);
      await _enqueueSync(txn, 'sale', invoice, 'delete', {'invoice': invoice});
      deleted = sale;
    });

    await ProductRepository.instance.refresh();
    await CustomerRepository.instance.refresh();
    await _notify();
    final s = deleted;
    if (s != null) {
      await _logAudit('sale_delete', invoice,
          'total=${s.total} paid=${s.paid} customerId=${s.customerId ?? 'walk-in'}');
    }
  }

  /// Returns a saved sale (admin only): stock back, one `returns` row per
  /// line (so it shows in Sale Returns reports), customer due reversed, a
  /// dated cash-OUT reversal, and status -> 'returned'. The original sale's
  /// cash history is kept. Mirrors `returnSale()` (HistoryActivity).
  /// Purane FULL sale return ka undo JAB snapshot mojood NAHI (feature se pehle hua return). Bill status
  /// 'returned' hona chahiye — tab items salamat hoti hain. Bill ke apne data se return ka asar ulta:
  ///  * har item ka stock wapas kam,
  ///  * customer ka baqaya (total - paid) phir se lag jata hai,
  ///  * return ki cash reversal rows (`return:<invoice>`) hat jati hain,
  ///  * `returns` rows hat jati hain, status 'active'.
  /// NOTE: agar bill par alag se "Receive Payment" wale linked payments the jo return mein khatam hue, wo
  /// khud wapas nahi aate — unka record dobara daalna parega (balance phir bhi theek rehta hai).
  Future<bool> reconstructUndoFullReturn(String invoice) async {
    _requireAdmin();
    final db = await AppDatabase.instance.database;
    var ok = false;
    await db.transaction((txn) async {
      final rows = await txn.query('sales', where: 'invoice=?', whereArgs: [invoice], limit: 1);
      if (rows.isEmpty) return;
      final sale = Sale.fromMap(rows.first);
      if (sale.status != 'returned') return; // sirf full return ka reconstruct
      final now = DateTime.now().millisecondsSinceEpoch;
      final itemRows = await txn.query('sale_items', where: 'invoice=?', whereArgs: [invoice]);
      for (final r in itemRows) {
        final si = SaleItem.fromMap(r);
        final pr = await txn.query('products', where: 'barcode=?', whereArgs: [si.barcode], limit: 1);
        final product = pr.isEmpty ? null : Product.fromMap(pr.first);
        final smallest = saleItemSmallestQty(si, product);
        if (smallest > 0) {
          await txn.rawUpdate('UPDATE products SET stock = stock - ?, dirty = 1, updatedAt = ? WHERE barcode = ?',
              [smallest, now, si.barcode]);
          await SyncQueueHelper.enqueueStockDelta(txn, si.barcode, -smallest);
          await StockLedger.log(txn,
              barcode: si.barcode, type: MovementType.saleReversal, signedQty: -smallest, reference: invoice, now: now);
        }
      }
      final outstanding = sale.total - sale.paid;
      if (sale.customerId != null && outstanding.abs() > 0.009) {
        await _adjustCustomerBalance(txn, sale.customerId!, outstanding, now, reference: invoice);
      }
      // Return ki cash reversal rows (reference = return:<invoice>) hatao — cloud par bhi.
      await SyncQueueHelper.deleteCashTransactionsByReference(txn, 'return:$invoice');
      // `returns` rows hatao.
      final retRows = await txn.query('returns', columns: ['id', 'serverId'], where: 'reference = ? AND type = ?', whereArgs: [invoice, 'sale']);
      for (final rr in retRows) {
        final sid = (rr['serverId'] as String?)?.trim();
        await SyncQueueHelper.enqueueDelete(txn, 'return', sid != null && sid.isNotEmpty ? sid : '${rr['id']}');
      }
      await txn.delete('returns', where: 'reference = ? AND type = ?', whereArgs: [invoice, 'sale']);
      await txn.update('sales', {'status': 'active', 'updatedAt': now, 'dirty': 1}, where: 'invoice=?', whereArgs: [invoice]);
      await _enqueueSync(txn, 'sale', invoice, 'update',
          {'invoice': invoice, 'customerId': sale.customerId, 'total': sale.total, 'paid': sale.paid, 'status': 'active'});
      ok = true;
    });
    if (ok) {
      await ProductRepository.instance.refresh();
      await CustomerRepository.instance.refresh();
      await _notify();
      await _logAudit('sale_return_undo_reconstruct', invoice, '');
    }
    return ok;
  }

  Future<SaleReturnResult> returnSale(String invoice) async {
    _requireAdmin();
    await BooksLock.ensureSaleOpen(invoice);
    final db = await AppDatabase.instance.database;
    Sale? returned;
    int? customerId;
    var balanceBefore = 0.0;
    var returnedAmount = 0.0;
    await db.transaction((txn) async {
      final rows = await txn.query('sales', where: 'invoice=?', whereArgs: [invoice], limit: 1);
      if (rows.isEmpty) throw ArgumentError('Ye bill nahi mila');
      final sale = Sale.fromMap(rows.first);
      if (sale.status == 'returned') throw ArgumentError('Ye sale pehle hi return ho chuki hai');
      customerId = sale.customerId;
      returnedAmount = sale.total;
      if (customerId != null) {
        final cb = await txn.query('customers', columns: ['balance'], where: 'id=?', whereArgs: [customerId], limit: 1);
        if (cb.isNotEmpty) balanceBefore = ((cb.first['balance'] as num?) ?? 0).toDouble();
      }
      // Undo ke liye: return se pehle poore bill ka snapshot.
      final undoPre = await ReturnUndoRepository.capture(txn, type: 'sale', ref: invoice);
      final itemRows = await txn.query('sale_items', where: 'invoice=?', whereArgs: [invoice]);
      final now = DateTime.now().millisecondsSinceEpoch;

      // Line amounts discount / rounding se PEHLE ke hain; refund bill total ke mutabiq ho, is liye har line
      // total/subtotal se scale hoti hai aur aakhri line baqi farq (rounding) utha leti hai.
      final lineSum = itemRows.fold<double>(0, (sum, r) => sum + ((r['amount'] as num?)?.toDouble() ?? 0.0));
      final scale = lineSum > 0.009 ? sale.total / lineSum : 1.0;
      var returnedSoFar = 0.0;
      var lineNo = 0;
      for (final r in itemRows) {
        lineNo++;
        final si = SaleItem.fromMap(r);
        final pr = await txn.query('products', where: 'barcode=?', whereArgs: [si.barcode], limit: 1);
        final product = pr.isEmpty ? null : Product.fromMap(pr.first);
        await _increaseStock(txn, si.barcode, saleItemSmallestQty(si, product), now,
            type: MovementType.saleReversal, reference: invoice);
        final isLast = lineNo == itemRows.length;
        final retAmount = lineSum > 0.009
            ? (isLast ? sale.total - returnedSoFar : si.amount * scale)
            : si.amount;
        returnedSoFar += retAmount;
        final ret = ReturnLine(
          reference: invoice,
          type: 'sale',
          barcode: si.barcode,
          qty: si.qty,
          amount: retAmount,
          createdAt: now,
          unit: si.unit,
          lineFactor: si.conversionFactor,
        );
        final retId = await txn.insert('returns', ret.toMap());
        await _enqueueSync(txn, 'return', retId.toString(), 'create', ret.toMap());
      }

      final outstanding = sale.total - sale.paid;
      if (sale.customerId != null && outstanding.abs() > 0.009) {
        await _adjustCustomerBalance(txn, sale.customerId!, -outstanding, now, reference: invoice);
      }

      // Dated reversal instead of deleting the original cash rows: keeps the
      // sale day's history and leaves a visible trace of the return today.
      await _reverseCash(txn, invoice, sale.paid, 'OUT', 'Sale Return', now);
      // Bill-linked payments: refund (dated reversal) and drop the payment rows.
      await _voidLinkedPayments(txn, invoice, now, refundType: 'OUT', refundLabel: 'Sale Return');

      await txn.update(
        'sales',
        {'status': 'returned', 'updatedAt': now, 'dirty': 1},
        where: 'invoice=?',
        whereArgs: [invoice],
      );
      await _enqueueSync(txn, 'sale', invoice, 'update', {
        'invoice': invoice,
        'customerId': sale.customerId,
        'total': sale.total,
        'paid': sale.paid,
        'status': 'returned',
      });
      await ReturnUndoRepository.commit(txn, undoPre);
      returned = sale;
    });

    await ProductRepository.instance.refresh();
    await CustomerRepository.instance.refresh();
    await _notify();
    final s = returned;
    if (s != null) {
      await _logAudit('sale_return', invoice, 'total=${s.total} paid=${s.paid}');
    }
    return _saleReturnResult(invoice, returnedAmount, customerId, balanceBefore);
  }

  /// Return ke baad customer ka naam + naya balance utha kar [SaleReturnResult] banao (receipt ke liye).
  Future<SaleReturnResult> _saleReturnResult(String invoice, double returnedTotal, int? customerId, double balanceBefore) async {
    final db = await AppDatabase.instance.database;
    var name = '';
    var balanceAfter = 0.0;
    if (customerId != null) {
      final cr = await db.query('customers', columns: ['name', 'balance'], where: 'id=?', whereArgs: [customerId], limit: 1);
      if (cr.isNotEmpty) {
        name = (cr.first['name'] as String?) ?? '';
        balanceAfter = ((cr.first['balance'] as num?) ?? 0).toDouble();
      }
    }
    return SaleReturnResult(
      invoice: invoice,
      returnedTotal: returnedTotal,
      customerName: name,
      customerBalanceBefore: balanceBefore,
      customerBalanceAfter: balanceAfter,
    );
  }

  /// Partial sale return (admin). [requested] = sale_items.id -> return qty. Mirrors the purchase side
  /// (`PurchaseHistoryRepository.returnItems`): sirf wahi qty stock mein wapas aati hai, har wapas line ka
  /// `returns` row banta hai, bill ka total/paid kam hota hai, customer ka balance sirf farq se badalta hai
  /// aur jo paisa ab bill se zyada reh gaya wo dated cash-OUT reversal se wapas hota hai. Sab lines ki poori
  /// qty ho to purani poori-bill [returnSale] chalti hai (status 'returned').
  Future<SaleReturnResult> returnSaleItems(String invoice, Map<int, double> requested) async {
    _requireAdmin();
    await BooksLock.ensureSaleOpen(invoice);
    final db = await AppDatabase.instance.database;

    // Poori bill? (har line ki poori qty) => purana returnSale (exact total + status 'returned').
    final pre = await db.query('sale_items', where: 'invoice=?', whereArgs: [invoice]);
    if (pre.isNotEmpty) {
      var all = true;
      for (final r in pre) {
        final id = r['id'] as int?;
        final qty = (r['qty'] as num?)?.toDouble() ?? 0.0;
        final want = id == null ? null : requested[id];
        if (want == null || !want.isFinite || want < qty - 0.0001) {
          all = false;
          break;
        }
      }
      if (all) return returnSale(invoice);
    }

    double returnedTotal = 0;
    int? customerId;
    var balanceBefore = 0.0;
    await db.transaction((txn) async {
      final rows = await txn.query('sales', where: 'invoice=?', whereArgs: [invoice], limit: 1);
      if (rows.isEmpty) throw ArgumentError('Ye bill nahi mila');
      final sale = Sale.fromMap(rows.first);
      if (sale.status == 'returned') throw ArgumentError('Ye sale pehle hi return ho chuki hai');
      customerId = sale.customerId;
      if (customerId != null) {
        final cb = await txn.query('customers', columns: ['balance'], where: 'id=?', whereArgs: [customerId], limit: 1);
        if (cb.isNotEmpty) balanceBefore = ((cb.first['balance'] as num?) ?? 0).toDouble();
      }
      // Undo ke liye: return se pehle poore bill ka snapshot.
      final undoPre = await ReturnUndoRepository.capture(txn, type: 'sale', ref: invoice);
      final itemRows = await txn.query('sale_items', where: 'invoice=?', whereArgs: [invoice]);
      final laterById = <int, double>{
        for (final r in itemRows)
          if (((r['laterQty'] as num?)?.toDouble() ?? 0) > 0) (r['id'] as num).toInt(): (r['laterQty'] as num).toDouble(),
      };
      final now = DateTime.now().millisecondsSinceEpoch;

      // Line amounts discount / rounding se PEHLE ke hain; refund bill total ke mutabiq (full return jaisa).
      final lineSum = itemRows.fold<double>(0, (sum, r) => sum + ((r['amount'] as num?)?.toDouble() ?? 0.0));
      final scale = lineSum > 0.009 ? sale.total / lineSum : 1.0;
      var partSum = 0.0;

      for (final r in itemRows) {
        final si = SaleItem.fromMap(r);
        final want = si.id == null ? null : requested[si.id!];
        if (want == null) continue;
        // NaN / Infinity UI se bypass ho kar aaye to bhi stock / balance kharab na ho.
        if (!want.isFinite) throw ArgumentError('Return ki miqdaar darust nahi');
        if (want <= 0) continue;
        final qty = want > si.qty ? si.qty : want;
        if (qty <= 0) continue;
        final frac = si.qty > 0 ? qty / si.qty : 1.0;

        final pr = await txn.query('products', where: 'barcode=?', whereArgs: [si.barcode], limit: 1);
        final product = pr.isEmpty ? null : Product.fromMap(pr.first);
        final smallest = saleItemSmallestQty(si, product) * frac;
        if (smallest > 0) {
          await _increaseStock(txn, si.barcode, smallest, now,
              type: MovementType.saleReversal, reference: invoice);
        }

        final part = si.amount * frac;
        final retAmount = lineSum > 0.009 ? part * scale : part;
        final ret = ReturnLine(
          reference: invoice,
          type: 'sale',
          barcode: si.barcode,
          qty: qty,
          amount: retAmount,
          createdAt: now,
          unit: si.unit,
          lineFactor: si.conversionFactor,
        );
        final retId = await txn.insert('returns', ret.toMap());
        await _enqueueSync(txn, 'return', retId.toString(), 'create', ret.toMap());

        final remainingQty = si.qty - qty;
        // "Baad mein dena" bachi line se ziada na rahe (wapis aaya maal ab dena nahi).
        final laterNow = laterById[si.id] ?? 0;
        if (remainingQty > 0.0001 && laterNow > remainingQty) {
          await txn.update('sale_items', {'laterQty': remainingQty}, where: 'id=?', whereArgs: [si.id]);
        }
        if (remainingQty <= 0.0001) {
          await txn.delete('sale_items', where: 'id=?', whereArgs: [si.id]);
        } else {
          await txn.update(
            'sale_items',
            {
              'qty': remainingQty,
              'amount': si.amount - part,
              'cost': si.cost * (1 - frac),
              ...scaledPendingColumns(
                pendingQty: si.pendingQty,
                pendingEst: si.pendingEst,
                backfillLog: si.backfillLog,
                ratio: 1 - frac,
              ),
            },
            where: 'id=?',
            whereArgs: [si.id],
          );
        }
        returnedTotal += retAmount;
        partSum += part;
      }
      if (returnedTotal <= 0.009) {
        returnedTotal = 0;
        return;
      }

      final keep = lineSum > 0.009 ? ((lineSum - partSum) / lineSum).clamp(0.0, 1.0).toDouble() : 1.0;
      final newTotal = (sale.total - returnedTotal) < 0 ? 0.0 : (sale.total - returnedTotal);
      final newPaid = sale.paid.clamp(0.0, newTotal).toDouble();

      // Jo paisa ab bill se zyada hai wo wapas (dated cash-OUT): pehle bill ki apni cash rows, phir bill-linked payments.
      final refund = sale.paid - newPaid;
      if (refund > 0.009) {
        final own = await txn.rawQuery(
            'SELECT COALESCE(SUM(amount),0) AS s FROM cash_transactions WHERE reference = ?', [invoice]);
        final ownTotal = own.isEmpty ? 0.0 : ((own.first['s'] as num?)?.toDouble() ?? 0.0);
        final fromOwn = refund < ownTotal ? refund : ownTotal;
        await _reverseCash(txn, invoice, fromOwn, 'OUT', 'Sale Return', now);
        var left = refund - fromOwn;
        if (left > 0.009) {
          final linked = await txn.query('payments',
              where: 'billReference = ? AND reference != ?', whereArgs: [invoice, invoice]);
          for (final p in linked) {
            if (left <= 0.009) break;
            final amt = (p['amount'] as num?)?.toDouble() ?? 0.0;
            final cut = left < amt ? left : amt;
            if (cut <= 0.009) continue;
            await _reverseCash(txn, (p['reference'] as String?) ?? '', cut, 'OUT', 'Sale Return', now);
            if (amt - cut <= 0.009) {
              await SyncQueueHelper.deletePaymentRow(txn, Map<String, Object?>.from(p));
            } else {
              await txn.update('payments', {'amount': amt - cut, 'updatedAt': now, 'dirty': 1}, where: 'id = ?', whereArgs: [p['id']]);
              final fresh = (await txn.query('payments', where: 'id = ?', whereArgs: [p['id']], limit: 1)).first;
              await _enqueueSync(txn, 'payment', '${p['id']}', 'update', Map<String, Object?>.from(fresh));
            }
            left -= cut;
          }
        }
      }

      // Customer: sirf baqaya ka farq (poori return mein poora baqaya ulta hota hai).
      final delta = (newTotal - newPaid) - (sale.total - sale.paid);
      if (sale.customerId != null && delta.abs() > 0.009) {
        await _adjustCustomerBalance(txn, sale.customerId!, delta, now, reference: invoice);
      }

      await txn.update(
        'sales',
        {
          'subtotal': sale.subtotal * keep,
          'discount': sale.discount * keep,
          'tax': sale.tax * keep,
          'total': newTotal,
          'paid': newPaid,
          'updatedAt': now,
          'dirty': 1,
        },
        where: 'invoice=?',
        whereArgs: [invoice],
      );
      final remainingCount = (await txn.rawQuery('SELECT COUNT(*) AS c FROM sale_items WHERE invoice=?', [invoice]))
              .first['c'] as int? ??
          0;
      await _enqueueSync(txn, 'sale', invoice, 'update', {
        'invoice': invoice,
        'customerId': sale.customerId,
        'total': newTotal,
        'paid': newPaid,
        'itemCount': remainingCount,
      });
      await ReturnUndoRepository.commit(txn, undoPre);
    });

    await ProductRepository.instance.refresh();
    await CustomerRepository.instance.refresh();
    await _notify();
    if (returnedTotal > 0) await _logAudit('sale_return_partial', invoice, 'returned=$returnedTotal');
    return _saleReturnResult(invoice, returnedTotal, customerId, balanceBefore);
  }
}
