import '../models/customer_order.dart';
import '../models/misc_entities.dart';
import '../services/sale_hold_recall.dart';
import '../services/session.dart';
import '../sync/device_tag.dart';
import 'app_database.dart';
import 'party_repository.dart';
import 'payment_repository.dart';
import 'user_repository.dart';

/// Order + Advance — dekhein `models/customer_order.dart` (hisaab ka usool aur sync).
class CustomerOrderRepository {
  CustomerOrderRepository._();
  static final CustomerOrderRepository instance = CustomerOrderRepository._();

  Future<List<CustomerOrder>> all() async {
    final db = await AppDatabase.instance.database;
    final rows = await db.query('app_settings',
        columns: ['value'], where: "key LIKE '${CustomerOrder.keyPrefix}%'");
    return sortOrders([
      for (final r in rows)
        if (CustomerOrder.tryDecode((r['value'] as String?) ?? '') case final o?) o,
    ]);
  }

  Future<CustomerOrder?> byId(String id) async {
    final db = await AppDatabase.instance.database;
    final rows = await db.query('app_settings',
        columns: ['value'], where: 'key = ?', whereArgs: ['${CustomerOrder.keyPrefix}$id'], limit: 1);
    return rows.isEmpty ? null : CustomerOrder.tryDecode((rows.first['value'] as String?) ?? '');
  }

  Future<int> openCount() async => (await all()).where((o) => o.isOpen).length;

  // setSetting = app_settings + sync queue (key prefix whitelist: SyncQueueHelper.isSyncedAppSettingKey).
  Future<void> _write(CustomerOrder o) => UserRepository.instance.setSetting(o.key, o.encode());

  /// Customer ka id (naam se, case / khali jagah ignore); na ho to naya customer (sync ke saath) banta hai.
  Future<int> _customerId(String name, String phone) async {
    final db = await AppDatabase.instance.database;
    Future<int?> find() async {
      final r = await db.rawQuery(
          'SELECT id FROM customers WHERE LOWER(TRIM(name)) = ? LIMIT 1', [name.trim().toLowerCase()]);
      return r.isEmpty ? null : r.first['id'] as int;
    }

    final found = await find();
    if (found != null) return found;
    await PartyRepository.instance
        .addCustomer(name: name, phone: phone, creditLimit: 0, openingBalance: 0);
    final made = await find();
    if (made == null) throw StateError('Customer nahi ban saka: $name');
    return made;
  }

  /// Naya order. [advance] > 0 => pehle customer ki aam payment (khata / cash), phir order.
  /// Payment ho jaye aur order save na ho (bohat kam) => paisa phir bhi khata mein advance — hisaab sahi rehta hai.
  Future<CustomerOrder> create({
    required HeldSaleDraft draft,
    String phone = '',
    double advance = 0,
    String advanceMethod = 'Cash',
    int deliveryDate = 0,
    String note = '',
    DateTime? now,
  }) async {
    final name = draft.customerName.trim();
    if (name.isEmpty) throw ArgumentError('Order ke liye customer ka naam zaroori hai');
    if (draft.lines.isEmpty) throw ArgumentError('Order mein kam az kam ek item chahiye');
    if (!advance.isFinite || advance < 0) throw ArgumentError('Advance ghalat hai');
    final at = (now ?? DateTime.now()).millisecondsSinceEpoch;
    final id = '${DeviceTag.current}-$at';
    var order = CustomerOrder(
      id: id,
      createdAt: at,
      updatedAt: at,
      customerName: name,
      phone: phone.trim(),
      draft: draft,
      advance: advance,
      advanceMethod: advanceMethod,
      deliveryDate: deliveryDate,
      note: note.trim(),
      createdBy: Session.username ?? '',
    );
    if (advance > order.total + 0.009) {
      throw ArgumentError('Advance order ki raqam se ziada nahi ho sakta');
    }
    if (advance > 0.009) {
      final partyId = await _customerId(name, phone);
      final payNote = 'Order advance ${order.number}';
      await PaymentRepository.instance.save(
        isCustomer: true,
        partyId: partyId,
        partyName: name,
        amount: advance,
        method: advanceMethod,
        note: payNote,
        dateMillis: at,
      );
      final db = await AppDatabase.instance.database;
      final p = await db.query('payments',
          columns: ['reference'],
          where: "partyType = 'customer' AND partyId = ? AND note = ?",
          whereArgs: [partyId, payNote],
          orderBy: 'id DESC',
          limit: 1);
      order = CustomerOrder(
        id: id,
        createdAt: at,
        updatedAt: at,
        customerName: name,
        phone: order.phone,
        draft: draft,
        advance: advance,
        advanceMethod: advanceMethod,
        advanceRef: p.isEmpty ? '' : (p.first['reference'] as String? ?? ''),
        deliveryDate: deliveryDate,
        note: order.note,
        createdBy: order.createdBy,
      );
    }
    await _write(order);
    return order;
  }

  /// Sale save ho gayi => order poora.
  Future<void> markDelivered(String id, String invoice) async {
    final o = await byId(id);
    if (o == null || !o.isOpen) return;
    await _write(o.copyWith(
        status: CustomerOrder.delivered, saleInvoice: invoice, updatedAt: DateTime.now().millisecondsSinceEpoch));
  }

  /// Cancel. [refundAdvance] => advance wali payment hazf (Admin; Recycle Bin se wapas aa sakti hai). Warna advance
  /// customer ke khata mein jama rehta hai (agli khareedari mein kat jayega).
  Future<void> cancel(String id, {required bool refundAdvance}) async {
    final o = await byId(id);
    if (o == null || !o.isOpen) return;
    if (refundAdvance && o.advanceRef.isNotEmpty) {
      final db = await AppDatabase.instance.database;
      final rows = await db.query('payments', where: 'reference = ?', whereArgs: [o.advanceRef], limit: 1);
      if (rows.isNotEmpty) {
        await PaymentRepository.instance.delete(payment: Payment.fromMap(rows.first), isCustomer: true);
      }
    }
    await _write(o.copyWith(status: CustomerOrder.cancelled, updatedAt: DateTime.now().millisecondsSinceEpoch));
  }
}
