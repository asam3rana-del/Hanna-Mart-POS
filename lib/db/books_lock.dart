import 'package:intl/intl.dart';
import 'package:sqflite/sqflite.dart';

import '../services/session.dart';
import '../utils/loc.dart';
import 'app_database.dart';
import 'user_repository.dart';

/// Books band ho chuki hain — purana bill / payment badla nahi ja sakta.
class BooksClosedException implements Exception {
  final int closedUntil;
  const BooksClosedException(this.closedUntil);

  @override
  String toString() {
    final d = DateFormat('dd MMM yyyy').format(DateTime.fromMillisecondsSinceEpoch(closedUntil));
    return Loc.t('Books are closed up to $d. Ask the Admin to reopen them first.',
        '$d تک کھاتے بند ہیں۔ پہلے ایڈمن سے کھلوائیں۔');
  }
}

/// DIN BAND KARNA (books lock, Dec 2026): Admin ek tareekh tak "books band" kare — us din (shamil) tak ke bill,
/// payment, return, edit, delete NAHI ho sakte (na koi naya kaam us purani tareekh par). Hisaab ka mehfooz
/// purana hissa (chalan / zakat / maheene ka hisaab) baad mein ghalti se na badle.
///  * Setting `books_closed_until` (us din ka aakhri lamha, millis; 0 = band nahi) — sab devices par sync.
///  * Sirf Admin band / khol sakta hai. Doosre device se aaya (sync) data roka NAHI jata — sirf is device par
///    user ke haath ke kaam.
///  * Default: band nahi — jab tak Admin na kare, kuch nahi badalta.
class BooksLock {
  BooksLock._();

  static const key = 'books_closed_until';

  /// PURE: [millis] wala kaam band hisse mein? ([until] 0 = kuch band nahi.)
  static bool isClosedAt(int millis, int until) => until > 0 && millis <= until;

  /// PURE: din ka aakhri lamha (23:59:59.999) — "is din tak band".
  static int endOfDay(DateTime day) => DateTime(day.year, day.month, day.day + 1).millisecondsSinceEpoch - 1;

  static Future<int> closedUntil() async =>
      int.tryParse((await UserRepository.instance.getSetting(key))?.trim() ?? '') ?? 0;

  /// Admin: [day] (shamil) tak band.
  static Future<void> closeThrough(DateTime day) async {
    _requireAdmin();
    await UserRepository.instance.setSetting(key, '${endOfDay(day)}');
  }

  /// Admin: dobara khol do (sab).
  static Future<void> reopen() async {
    _requireAdmin();
    await UserRepository.instance.setSetting(key, '0');
  }

  static void _requireAdmin() {
    if (!Session.isAdmin) throw StateError(Loc.t('Only the Admin can do this', 'یہ صرف ایڈمن کر سکتا ہے'));
  }

  /// [millis] band hisse mein ho to [BooksClosedException].
  static Future<void> ensureOpen(int millis) async {
    final until = await closedUntil();
    if (isClosedAt(millis, until)) throw BooksClosedException(until);
  }

  static Future<int?> _dateOf(String table, String col, String value) async {
    final db = await AppDatabase.instance.database;
    final r = await db.query(table, columns: ['createdAt'], where: '$col = ?', whereArgs: [value], limit: 1);
    return r.isEmpty ? null : (r.first['createdAt'] as num?)?.toInt();
  }

  /// Sale bill ki tareekh band hisse mein? (bill na mile => kuch nahi.)
  static Future<void> ensureSaleOpen(String invoice) async {
    final at = await _dateOf('sales', 'invoice', invoice);
    if (at != null) await ensureOpen(at);
  }

  static Future<void> ensurePurchaseOpen(String billNo) async {
    final at = await _dateOf('purchases', 'billNo', billNo);
    if (at != null) await ensureOpen(at);
  }

  /// Tests ke liye: seedha DB par (UserRepository ke baghair) set karo.
  static Future<void> setRawForTest(DatabaseExecutor ex, int until) =>
      ex.insert('app_settings', {'key': key, 'value': '$until'}, conflictAlgorithm: ConflictAlgorithm.replace);
}
