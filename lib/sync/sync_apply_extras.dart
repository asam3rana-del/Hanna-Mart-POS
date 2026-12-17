part of 'sync_apply_rest.dart';

// sync_apply_rest.dart se alag kiya (sirf jagah badli, code wahi).

// ------------------------------------------------------------------ workers

const _workerDayStatuses = {'P', 'A', 'H', 'L'};
final _workerDayPattern = RegExp(r'^\d{4}-\d{2}-\d{2}$');

Future<void> applyWorkers(DatabaseExecutor db, List<SyncDoc> rows, {required int Function() nowMs}) async {
  final q = SyncQueueDao(db);
  for (final row in rows) {
    final serverId = _s(row['serverId']);
    if (serverId == null) continue;
    // Doosre device par worker delete hua: yahan se bhi hatao. Agar is device par uska advance/salary ka
    // hisaab ho to paisa na gum ho — worker rakho aur conflict audit likho.
    if (row['_deleted'] == true) {
      final local = await _findBy(db, 'workers', 'serverId', serverId);
      if (local == null) continue;
      if (await q.pendingCountForEntity('worker', serverId) > 0) {
        await _conflict(
          db,
          'worker:$serverId',
          'Worker "${_s(local['name']) ?? ''}" was deleted on another device while your unsynced edit was still '
          'pending — kept the worker here. Delete again yourself if the delete was correct.',
        );
        continue;
      }
      final wid = local['id'];
      final money = (Sqflite.firstIntValue(
                  await db.rawQuery('SELECT COUNT(*) FROM worker_advances WHERE workerId = ?', [wid])) ??
              0) +
          (Sqflite.firstIntValue(
                  await db.rawQuery('SELECT COUNT(*) FROM worker_salary_payments WHERE workerId = ?', [wid])) ??
              0);
      if (money > 0) {
        await _conflict(
          db,
          'worker:$serverId',
          'Worker "${_s(local['name']) ?? ''}" was deleted on another device, but this device has advance/salary '
          'records for them — kept the worker here. Mark as Left or remove the records, then delete again.',
        );
        continue;
      }
      await db.delete('worker_attendance', where: 'workerId = ?', whereArgs: [wid]);
      await db.delete('workers', where: 'id = ?', whereArgs: [wid]);
      continue;
    }
    final name = _s(row['name']);
    if (name == null) continue;
    // Is device ki anpushed edit ko purani server copy se overwrite na karo.
    if (await q.pendingCountForEntity('worker', serverId) > 0) continue;
    final createdAt = _i(row['createdAt']) ?? nowMs();
    final values = <String, Object?>{
      'name': name,
      'phone': _s(row['phone']) ?? '',
      'payType': _s(row['payType']) == 'daily' ? 'daily' : 'monthly',
      'rate': _d(row['rate']) ?? 0.0,
      'active': (_i(row['active']) ?? 1) == 0 ? 0 : 1,
      'updatedAt': _i(row['updatedAt']) ?? createdAt,
    };
    final existing = await _findBy(db, 'workers', 'serverId', serverId);
    if (existing != null) {
      await db.update('workers', values, where: 'id = ?', whereArgs: [existing['id']]);
    } else {
      await db.insert('workers', {...values, 'createdAt': createdAt, 'serverId': serverId});
    }
  }
}

/// Hazri: last-write-wins (`updatedAt`); is device ki anpushed tabdeeli (nishan lagana ya hatana) na toro.
Future<void> applyWorkerAttendance(DatabaseExecutor db, List<SyncDoc> rows, {required int Function() nowMs}) async {
  final q = SyncQueueDao(db);
  for (final row in rows) {
    final serverId = _s(row['serverId']);
    final workerServerId = _s(row['workerServerId']);
    final day = _s(row['day']);
    if (serverId == null || workerServerId == null || day == null) continue;
    if (!_workerDayPattern.hasMatch(day)) continue;
    final worker = await _findBy(db, 'workers', 'serverId', workerServerId);
    if (worker == null) continue;
    final workerId = (worker['id'] as num).toInt();
    if (await q.pendingCountForEntity('worker_attendance', serverId) > 0) continue;

    final incomingAt = _i(row['updatedAt']) ?? 0;
    final localRows = await db.query('worker_attendance',
        where: 'workerId = ? AND day = ?', whereArgs: [workerId, day], limit: 1);
    final localAt = localRows.isEmpty ? null : _i(localRows.first['updatedAt']);

    if (row['_deleted'] == true) {
      // Local copy naya ho (is nishan ko tombstone ke baad dobara lagaya gaya) to na hatao.
      if (localRows.isNotEmpty && (localAt ?? 0) <= incomingAt) {
        await db.delete('worker_attendance', where: 'workerId = ? AND day = ?', whereArgs: [workerId, day]);
      }
      continue;
    }
    final status = _s(row['status']);
    if (status == null || !_workerDayStatuses.contains(status)) continue;
    if (localRows.isNotEmpty && (localAt ?? 0) > incomingAt) continue;
    await db.rawInsert(
      'INSERT OR REPLACE INTO worker_attendance (workerId, day, status, updatedAt) VALUES (?, ?, ?, ?)',
      [workerId, day, status, incomingAt],
    );
  }
}

Future<void> applyWorkerAdvances(DatabaseExecutor db, List<SyncDoc> rows, {required int Function() nowMs}) async {
  for (final row in rows) {
    final serverId = _s(row['serverId']);
    if (serverId == null) continue;
    if (row['_deleted'] == true) {
      await db.delete('worker_advances', where: 'serverId = ?', whereArgs: [serverId]);
      continue;
    }
    // Advance badalta nahi (sirf banta ya hat'ta hai) — pehle se ho to chhod do.
    if (await _findBy(db, 'worker_advances', 'serverId', serverId) != null) continue;
    final workerServerId = _s(row['workerServerId']);
    final amount = _d(row['amount']);
    if (workerServerId == null || amount == null) continue;
    final worker = await _findBy(db, 'workers', 'serverId', workerServerId);
    if (worker == null) continue;
    final createdAt = _i(row['createdAt']) ?? nowMs();
    await db.insert('worker_advances', {
      'workerId': worker['id'],
      'amount': amount,
      'method': _s(row['method']) ?? 'cash',
      'note': _s(row['note']) ?? '',
      'createdAt': createdAt,
      'serverId': serverId,
      'updatedAt': _i(row['updatedAt']) ?? createdAt,
    });
  }
}

Future<void> applyWorkerSalaryPayments(DatabaseExecutor db, List<SyncDoc> rows, {required int Function() nowMs}) async {
  for (final row in rows) {
    final serverId = _s(row['serverId']);
    if (serverId == null) continue;
    if (row['_deleted'] == true) {
      await db.delete('worker_salary_payments', where: 'serverId = ?', whereArgs: [serverId]);
      continue;
    }
    if (await _findBy(db, 'worker_salary_payments', 'serverId', serverId) != null) continue;
    final workerServerId = _s(row['workerServerId']);
    final month = _s(row['month']);
    final earned = _d(row['earned']);
    if (workerServerId == null || month == null || earned == null) continue;
    final worker = await _findBy(db, 'workers', 'serverId', workerServerId);
    if (worker == null) continue;
    // Ek worker ki ek mahine ki salary ek hi: do device ne ek saath di ho to doosri chhod do (audit mein likho).
    final clash = await db.query('worker_salary_payments',
        where: 'workerId = ? AND month = ?', whereArgs: [worker['id'], month], limit: 1);
    if (clash.isNotEmpty) {
      await _conflict(
        db,
        'worker_salary:$serverId',
        'Salary for ${_s(worker['name']) ?? 'worker'} ($month) was already recorded on this device; '
        'a second payment arrived from another device and was NOT applied. Check Expenses/Cash for a double payment.',
      );
      continue;
    }
    final expenseServerId = _s(row['expenseServerId']);
    final expense = expenseServerId == null ? null : await _findBy(db, 'expenses', 'serverId', expenseServerId);
    final createdAt = _i(row['createdAt']) ?? nowMs();
    await db.insert('worker_salary_payments', {
      'workerId': worker['id'],
      'month': month,
      'earned': earned,
      'advanceCut': _d(row['advanceCut']) ?? 0.0,
      'net': _d(row['net']) ?? earned,
      'method': _s(row['method']) ?? 'cash',
      'expenseId': expense?['id'],
      'expenseServerId': expenseServerId,
      'createdAt': createdAt,
      'serverId': serverId,
      'updatedAt': _i(row['updatedAt']) ?? createdAt,
    });
  }
}

// --------------------------------------------------------------- shop rents

final _shopRentYmPattern = RegExp(r'^\d{4}-\d{2}$');
const _shopRentKinds = {'charge', 'payment', 'advance', 'applied'};

/// Dukaan + terms. Is device ki anpushed tabdeeli purani server copy se overwrite nahi hoti; terms hamesha
/// poore badal jate hain (server doc ke `terms` map jaise). Tombstone => dukaan, uske terms aur ledger hat jate hain.
Future<void> applyShopRents(DatabaseExecutor db, List<SyncDoc> rows, {required int Function() nowMs}) async {
  final q = SyncQueueDao(db);
  for (final row in rows) {
    final serverId = _s(row['serverId']);
    if (serverId == null) continue;
    final local = await _findBy(db, 'shop_rents', 'serverId', serverId);
    if (row['_deleted'] == true) {
      if (local != null) {
        if (await q.pendingCountForEntity('shop_rent', serverId) > 0) continue;
        await db.delete('shop_rent_ledger', where: 'shopId = ?', whereArgs: [local['id']]);
        await db.delete('shop_rent_terms', where: 'shopId = ?', whereArgs: [local['id']]);
        await db.delete('shop_rents', where: 'id = ?', whereArgs: [local['id']]);
      }
      continue;
    }
    final shopName = _s(row['shopName']);
    final startYm = _s(row['startYm']);
    if (shopName == null || startYm == null || !_shopRentYmPattern.hasMatch(startYm)) continue;
    if (await q.pendingCountForEntity('shop_rent', serverId) > 0) continue;
    final createdAt = _i(row['createdAt']) ?? nowMs();
    final due = _i(row['dueDay']) ?? 1;
    final values = <String, Object?>{
      'shopName': shopName,
      'landlord': _s(row['landlord']) ?? '',
      'phone': _s(row['phone']) ?? '',
      'dueDay': due < 1 ? 1 : (due > 31 ? 31 : due),
      'startYm': startYm,
      'autoApply': (_i(row['autoApply']) ?? 1) == 0 ? 0 : 1,
      'active': (_i(row['active']) ?? 1) == 0 ? 0 : 1,
      'note': _s(row['note']) ?? '',
      'updatedAt': _i(row['updatedAt']) ?? createdAt,
    };
    final int shopId;
    if (local != null) {
      shopId = (local['id'] as num).toInt();
      await db.update('shop_rents', values, where: 'id = ?', whereArgs: [shopId]);
    } else {
      shopId = await db.insert('shop_rents', {...values, 'createdAt': createdAt, 'serverId': serverId});
    }
    final terms = row['terms'];
    if (terms is Map) {
      await db.delete('shop_rent_terms', where: 'shopId = ?', whereArgs: [shopId]);
      for (final e in terms.entries) {
        final ym = e.key.toString();
        final rent = e.value;
        if (rent is! num || !_shopRentYmPattern.hasMatch(ym)) continue;
        await db.insert('shop_rent_terms', {'shopId': shopId, 'fromYm': ym, 'monthlyRent': rent.toDouble()},
            conflictAlgorithm: ConflictAlgorithm.replace);
      }
    }
  }
}

/// Ledger entries. Charge ki id (dukaan + mahina) har device par ek jaisi hai; is device par usi mahine ka charge
/// pehle se ho (alag id se) to wahi adopt hota hai (unique index na toote). Ek hi mahine ka `applied` (advance se
/// kata) do device ne alag banaya ho to doosra apply NAHI hota — audit mein likha jata hai (Expense double ho sakta hai).
/// Aakhir mein jin entries ka Expense/Cash row pehle pull nahi hua tha unhein link kar diya jata hai.
Future<void> applyShopRentEntries(DatabaseExecutor db, List<SyncDoc> rows, {required int Function() nowMs}) async {
  final q = SyncQueueDao(db);
  for (final row in rows) {
    final serverId = _s(row['serverId']);
    if (serverId == null) continue;
    if (row['_deleted'] == true) {
      if (await q.pendingCountForEntity('shop_rent_entry', serverId) > 0) continue;
      await db.delete('shop_rent_ledger', where: 'serverId = ?', whereArgs: [serverId]);
      continue;
    }
    final shopSid = _s(row['shopServerId']);
    final kind = _s(row['kind']);
    final amount = _d(row['amount']);
    if (shopSid == null || kind == null || amount == null || !_shopRentKinds.contains(kind)) continue;
    final ym = kind == 'advance' ? '' : (_s(row['ym']) ?? '');
    if (kind != 'advance' && !_shopRentYmPattern.hasMatch(ym)) continue;
    final shop = await _findBy(db, 'shop_rents', 'serverId', shopSid);
    if (shop == null) continue;
    if (await q.pendingCountForEntity('shop_rent_entry', serverId) > 0) continue;
    final shopId = (shop['id'] as num).toInt();

    var local = await _findBy(db, 'shop_rent_ledger', 'serverId', serverId);
    if (local == null && kind == 'charge') {
      final byMonth = await db.query('shop_rent_ledger',
          where: "shopId = ? AND kind = 'charge' AND ym = ?", whereArgs: [shopId, ym], limit: 1);
      if (byMonth.isNotEmpty) local = byMonth.first;
    }
    if (local == null && kind == 'applied') {
      final clash = await db.query('shop_rent_ledger',
          where: "shopId = ? AND kind = 'applied' AND ym = ?", whereArgs: [shopId, ym], limit: 1);
      if (clash.isNotEmpty) {
        await _conflict(
          db,
          'shop_rent_entry:$serverId',
          'Rent for ${_s(shop['shopName']) ?? 'shop'} ($ym) was already adjusted from advance on this device; '
          'a second adjustment arrived from another device and was NOT applied. Check Expenses/Cash for a double Rent expense.',
        );
        continue;
      }
    }

    final expenseSid = _s(row['expenseServerId']);
    final cashSid = _s(row['cashServerId']);
    final expense = expenseSid == null ? null : await _findBy(db, 'expenses', 'serverId', expenseSid);
    final cash = cashSid == null ? null : await _findBy(db, 'cash_transactions', 'serverId', cashSid);
    final createdAt = _i(row['createdAt']) ?? nowMs();
    final values = <String, Object?>{
      'shopId': shopId,
      'kind': kind,
      'ym': ym,
      'amount': amount,
      'method': _s(row['method']) ?? 'cash',
      'note': _s(row['note']) ?? '',
      'expenseId': expense?['id'],
      'expenseServerId': expenseSid,
      'cashId': cash?['id'],
      'cashServerId': cashSid,
      'serverId': serverId,
      'updatedAt': _i(row['updatedAt']) ?? createdAt,
    };
    if (local != null) {
      await db.update('shop_rent_ledger', values, where: 'id = ?', whereArgs: [local['id']]);
    } else {
      await db.insert('shop_rent_ledger', {...values, 'createdAt': createdAt});
    }
  }
  // Expense/Cash baad ki pull mein aaye ho to ab link kar do (warna orphan-safai unhein hata deti).
  await db.rawUpdate(
    'UPDATE shop_rent_ledger SET expenseId = (SELECT e.id FROM expenses e WHERE e.serverId = shop_rent_ledger.expenseServerId) '
    'WHERE expenseId IS NULL AND expenseServerId IS NOT NULL',
  );
  await db.rawUpdate(
    'UPDATE shop_rent_ledger SET cashId = (SELECT c.id FROM cash_transactions c WHERE c.serverId = shop_rent_ledger.cashServerId) '
    'WHERE cashId IS NULL AND cashServerId IS NOT NULL',
  );
}

// ----------------------------------------------------------- utility bills

const _utilityBillKinds = {'electricity', 'gas', 'water', 'internet', 'phone', 'other'};
final _utilityBillMonthPattern = RegExp(r'^\d{4}-\d{2}$');

Future<void> applyUtilityBills(DatabaseExecutor db, List<SyncDoc> rows, {required int Function() nowMs}) async {
  final q = SyncQueueDao(db);
  for (final row in rows) {
    final serverId = _s(row['serverId']);
    if (serverId == null) continue;
    // Doosre device par bill hat gaya: yahan se bhi (uski payment history samet). Expense jaisi hai waisi rehti hai.
    if (row['_deleted'] == true) {
      final local = await _findBy(db, 'utility_bills', 'serverId', serverId);
      if (local == null) continue;
      // Is device ka edit pending => bill aur uski payment history mat mitao; conflict audit.
      if (await q.pendingCountForEntity('utility_bill', serverId) > 0) {
        await _conflict(
          db,
          'utility_bill:$serverId',
          'Bill "${_s(local['name']) ?? ''}" was deleted on another device while your unsynced edit was still '
          'pending — kept it here with its payment history. Delete it yourself if the delete was correct.',
        );
        continue;
      }
      await db.delete('utility_bill_payments', where: 'billId = ?', whereArgs: [local['id']]);
      await db.delete('utility_bills', where: 'id = ?', whereArgs: [local['id']]);
      continue;
    }
    final name = _s(row['name']);
    final dueDay = _i(row['dueDay']);
    if (name == null || dueDay == null) continue;
    // Is device ki anpushed edit ko purani server copy se overwrite na karo.
    if (await q.pendingCountForEntity('utility_bill', serverId) > 0) continue;
    final createdAt = _i(row['createdAt']) ?? nowMs();
    final kind = _s(row['kind']);
    final values = <String, Object?>{
      'name': name,
      'kind': kind != null && _utilityBillKinds.contains(kind) ? kind : 'other',
      'dueDay': dueDay < 1 ? 1 : (dueDay > 31 ? 31 : dueDay),
      'avgAmount': _d(row['avgAmount']) ?? 0.0,
      'reminder': (_i(row['reminder']) ?? 1) == 0 ? 0 : 1,
      'active': (_i(row['active']) ?? 1) == 0 ? 0 : 1,
      'updatedAt': _i(row['updatedAt']) ?? createdAt,
    };
    final existing = await _findBy(db, 'utility_bills', 'serverId', serverId);
    if (existing != null) {
      await db.update('utility_bills', values, where: 'id = ?', whereArgs: [existing['id']]);
    } else {
      await db.insert('utility_bills', {...values, 'createdAt': createdAt, 'serverId': serverId});
    }
  }
}

Future<void> applyUtilityBillPayments(DatabaseExecutor db, List<SyncDoc> rows, {required int Function() nowMs}) async {
  final q = SyncQueueDao(db);
  for (final row in rows) {
    final serverId = _s(row['serverId']);
    if (serverId == null) continue;
    // Is device par undo/delete abhi push nahi hua to purani cloud copy se payment wapas na lao.
    if (await q.pendingCountForEntity('utility_bill_payment', serverId) > 0) continue;
    if (row['_deleted'] == true) {
      await db.delete('utility_bill_payments', where: 'serverId = ?', whereArgs: [serverId]);
      continue;
    }
    // Payment badalti nahi (sirf banti ya hat'ti hai) — pehle se ho to chhod do.
    if (await _findBy(db, 'utility_bill_payments', 'serverId', serverId) != null) continue;
    final billServerId = _s(row['billServerId']);
    final month = _s(row['month']);
    final amount = _d(row['amount']);
    if (billServerId == null || month == null || amount == null || !_utilityBillMonthPattern.hasMatch(month)) continue;
    final bill = await _findBy(db, 'utility_bills', 'serverId', billServerId);
    if (bill == null) continue;
    // Ek bill ka ek mahina ek hi baar: is device par pehle se ho (alag id se) to doosri chhod do (audit mein likho).
    final clash = await db.query('utility_bill_payments',
        where: 'billId = ? AND month = ?', whereArgs: [bill['id'], month], limit: 1);
    if (clash.isNotEmpty) {
      await _conflict(
        db,
        'utility_bill_payment:$serverId',
        '${_s(bill['name']) ?? 'Bill'} ($month) was already marked paid on this device; a second payment arrived '
        'from another device and was NOT applied. Check Expenses/Cash for a double payment.',
      );
      continue;
    }
    final expenseServerId = _s(row['expenseServerId']);
    final expense = expenseServerId == null ? null : await _findBy(db, 'expenses', 'serverId', expenseServerId);
    final paidAt = _i(row['paidAt']) ?? nowMs();
    await db.insert('utility_bill_payments', {
      'billId': bill['id'],
      'month': month,
      'amount': amount,
      'method': _s(row['method']) == 'bank' ? 'bank' : 'cash',
      'note': _s(row['note']) ?? '',
      'expenseId': expense?['id'],
      'expenseServerId': expenseServerId,
      'paidAt': paidAt,
      'serverId': serverId,
      'updatedAt': _i(row['updatedAt']) ?? paidAt,
    });
  }
}

// ------------------------------------------------------------ due follow-ups

const _followupMethods = {'whatsapp', 'call', 'visit', 'sms', 'note'};
const _followupOutcomes = {'sent', 'paid', 'promised', 'partial', 'no_answer', 'refused', 'dispute', 'note'};

/// Due Reminders follow-up log (collection `due_followups`). Entry badal bhi sakti hai (nateeja / wada / agla
/// follow-up / note), is liye: is device ki unpushed edit na dabao, aur purani cloud copy naye local ko na dabaye.
Future<void> applyDueFollowups(DatabaseExecutor db, List<SyncDoc> rows, {required int Function() nowMs}) async {
  final q = SyncQueueDao(db);
  for (final row in rows) {
    final serverId = _s(row['serverId']);
    if (serverId == null) continue;
    // Is device par is entry ka koi edit / delete abhi push nahi hua => purani cloud copy se overwrite / wapas na lao.
    if (await q.pendingCountForEntity('due_followup', serverId) > 0) continue;
    if (row['_deleted'] == true) {
      await db.delete('due_followups', where: 'serverId = ?', whereArgs: [serverId]);
      continue;
    }
    final createdAt = _i(row['createdAt']);
    if (createdAt == null) continue;
    final updatedAt = _i(row['updatedAt']) ?? createdAt;
    final psid = _s(row['partyServerId']);
    final partyServerId = (psid != null && psid.trim().isNotEmpty) ? psid : null;
    final party = partyServerId == null ? null : await _findBy(db, 'customers', 'serverId', partyServerId);
    final method = _s(row['method']);
    final outcome = _s(row['outcome']);
    final values = <String, Object?>{
      'partyId': (party?['id'] as num?)?.toInt() ?? 0,
      'partyServerId': partyServerId,
      'partyName': _s(row['partyName']) ?? (party == null ? '' : (_s(party['name']) ?? '')),
      'method': method != null && _followupMethods.contains(method) ? method : 'note',
      'outcome': outcome != null && _followupOutcomes.contains(outcome) ? outcome : 'note',
      'amount': _d(row['amount']) ?? 0.0,
      'promiseDate': _i(row['promiseDate']) ?? 0,
      'nextFollowUp': _i(row['nextFollowUp']) ?? 0,
      'note': _s(row['note']) ?? '',
      'staff': _s(row['staff']) ?? '',
      'updatedAt': updatedAt,
    };
    final existing = await _findBy(db, 'due_followups', 'serverId', serverId);
    if (existing != null) {
      // Is device ki copy naye waqt ki hai (pull ka overlap purani doc dobara laata hai) => na chhedo.
      if (((existing['updatedAt'] as num?)?.toInt() ?? 0) > updatedAt) continue;
      await db.update('due_followups', values, where: 'id = ?', whereArgs: [existing['id']]);
    } else {
      await db.insert('due_followups', {...values, 'createdAt': createdAt, 'serverId': serverId});
    }
  }
}
