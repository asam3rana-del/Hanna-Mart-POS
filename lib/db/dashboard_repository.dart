import '../models/misc_entities.dart';
import '../models/product.dart';
import '../services/demo_mode.dart';
import '../services/session.dart';
import '../utils/password_hasher.dart';
import 'app_database.dart';
import 'party_dashboard_repository.dart';
import 'reports_repository.dart' show ReportPeriod, reportRangeFor;
import 'user_repository.dart';
import '../utils/money_format.dart';

/// Ports the data side of MainActivity.kt (dashboard).
///
/// Maths / faislay PURE functions mein hain — test/dashboard_test.dart.

// ───────────────────────── pure helpers ─────────────────────────

/// Kal ke muqable aaj ki sale kitne % upar / neeche (gol). Kal 0 => null (muqabla bematlab).
int? saleChangePercent(double today, double yesterday) =>
    yesterday <= 0 ? null : ((today - yesterday) / yesterday * 100).round();

/// "+12%" / "-5%" / "0%"; null => ''.
String saleChangeText(int? pct) => pct == null ? '' : (pct > 0 ? '+$pct%' : '$pct%');

/// Kotlin dashboardColumns(): phone 2, tablet portrait 3, bara tablet / landscape 4.
int dashboardColumns(double widthDp) => widthDp >= 900 ? 4 : (widthDp >= 600 ? 3 : 2);

/// Kotlin "Rs %.2f" ya tap-to-hide par "Rs ••••••".
String dashboardAmount(double v, {bool hidden = false}) => hidden ? 'Rs ••••••' : rsText(v);

/// Live search: matchesQuery (name + searchTag), pehle [limit] (Kotlin take(6)). Khali query = kuch nahi.
List<Product> dashboardSearch(List<Product> all, String query, {int limit = 6}) {
  final q = query.trim();
  if (q.isEmpty) return const [];
  return all.where((p) => p.matchesQuery(q)).take(limit).toList();
}

/// Aaj ke [start, end] (Kotlin startOfDay .. +24h; DST-safe: agla midnight - 1ms).
({int start, int end}) todayRange(DateTime now) {
  final r = reportRangeFor(ReportPeriod.today, now);
  return (start: r.start, end: r.end);
}

/// Aaj ka profit = aaj ki sale (discount ke baad) - COGS (Kotlin FIX: pehle discount ignore hota tha).
double dashboardProfit(double sale, double cogs) => sale - cogs;

/// Dashboard Party search: naam (case-insensitive) ya phone (substring); khali query = kuch nahi.
/// [customers] / [suppliers] filter chips; [canSeeSuppliers] false (cashier) => suppliers kabhi nahi.
/// Customers pehle, phir naam ke hisaab se; pehle [limit] nateeje. PURE — test ke liye.
List<PartyRow> dashboardPartySearch(
  List<PartyRow> all,
  String query, {
  bool customers = true,
  bool suppliers = true,
  bool canSeeSuppliers = true,
  int limit = 8,
}) {
  final q = query.trim();
  if (q.isEmpty) return const [];
  final qLower = q.toLowerCase();
  final list = all.where((r) {
    if (r.isCustomer ? !customers : (!suppliers || !canSeeSuppliers)) return false;
    return r.name.toLowerCase().contains(qLower) || r.phone.contains(q);
  }).toList()
    ..sort((a, b) {
      if (a.isCustomer != b.isCustomer) return a.isCustomer ? -1 : 1;
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
  return list.take(limit).toList();
}

/// Sync pending label; 0 => null (label chhupa hua).
String? syncPendingMessage(int count, {required bool urdu}) {
  // Demo dukaan kabhi sync nahi hoti — "not yet synced" ki warning wahan sirf pareshan karti.
  if (count <= 0 || DemoMode.enabled) return null;
  return urdu
      ? '⚠ $count تبدیلیاں ابھی کلاؤڈ پر نہیں پہنچیں — چیک کرنے کے لیے ٹیپ کریں'
      : '⚠ $count change(s) not yet synced to cloud — tap to check Sync History';
}

/// Dashboard ke stat cards kis role ko dikhte hain.
bool showsProfitCard(String role) => role == 'admin';

/// Logout tile dashboard par sirf manager/cashier ko (admin Settings se — Kotlin jaisa).
bool showsLogoutTile(String role) => role == 'manager' || role == 'cashier';

/// Quick Switch: sirf active users, current user list mein rehta hai (magar tap nahi hota).
List<User> switchableUsers(List<User> all) => all.where((u) => u.active).toList();

/// Role ka avatar rang (Kotlin quickSwitchRow): admin navy, manager blue, baaki orange.
int roleColorValue(String role) => role == 'admin' ? 0xFF0D1B4C : (role == 'manager' ? 0xFF2F6FED : 0xFFFF8A00);

/// Kotlin askPasswordForSwitch(): hashed => verify; purani plain-text => barabar hone par manzoor.
/// [needsMigration] true ho to caller password ko hash karke save kare (Kotlin enqueueUser).
({bool ok, bool needsMigration}) checkSwitchPassword({
  required String typed,
  required String stored,
  required bool storedIsHashed,
  required bool hashedMatches,
}) {
  if (storedIsHashed) return (ok: hashedMatches, needsMigration: false);
  final ok = stored == typed;
  return (ok: ok, needsMigration: ok);
}

// ───────────────────────── data ─────────────────────────

class DashboardTotals {
  final double sale;

  /// null => is role ko profit nahi dikhta (data layer par bhi rokta hai).
  final double? profit;
  const DashboardTotals(this.sale, this.profit);
}

/// Premium Dashboard ka "Aaj ka hisaab".
class DashboardSummary {
  final double sale;
  final int bills;

  /// null => is role ko munafa nahi dikhta (sirf admin).
  final double? profit;

  /// Aaj cash / bank mein aaya − gaya (Cash screen jaisa, sale / purchase ki rows samet).
  final double cashNet;
  final double yesterdaySale;
  const DashboardSummary({
    required this.sale,
    required this.bills,
    required this.profit,
    required this.cashNet,
    required this.yesterdaySale,
  });
  static const empty = DashboardSummary(sale: 0, bills: 0, profit: null, cashNet: 0, yesterdaySale: 0);
  int? get changePercent => saleChangePercent(sale, yesterdaySale);
}

class DashboardRepository {
  DashboardRepository._();
  static final DashboardRepository instance = DashboardRepository._();

  Future<double> _scalar(String sql, List<Object?> args) async {
    final db = await AppDatabase.instance.database;
    final rows = await db.rawQuery(sql, args);
    if (rows.isEmpty) return 0.0;
    return (rows.first.values.first as num?)?.toDouble() ?? 0.0;
  }

  /// Aaj ki sale (sab roles) aur profit (sirf admin). Returned bills bahar.
  Future<DashboardTotals> todayTotals({DateTime? now}) async {
    final r = todayRange(now ?? DateTime.now());
    final args = [r.start, r.end];
    final sale = await _scalar(
        "SELECT COALESCE(SUM(total),0) FROM sales WHERE createdAt BETWEEN ? AND ? AND status!='returned'", args);
    if (!showsProfitCard(Session.role)) return DashboardTotals(sale, null);
    final cogs = await _scalar(
        'SELECT COALESCE(SUM(si.cost),0) FROM sale_items si JOIN sales s ON si.invoice=s.invoice '
        "WHERE s.createdAt BETWEEN ? AND ? AND s.status!='returned'",
        args);
    return DashboardTotals(sale, dashboardProfit(sale, cogs));
  }

  /// Hanna AI: kisi muddat [start, end] ki sale + bills (returned bahar — todayTotals jaisa).
  Future<({double sale, int bills})> saleBetween(int start, int end) async {
    final args = [start, end];
    final sale = await _scalar(
        "SELECT COALESCE(SUM(total),0) FROM sales WHERE createdAt BETWEEN ? AND ? AND status!='returned'", args);
    final bills = await _scalar("SELECT COUNT(*) FROM sales WHERE createdAt BETWEEN ? AND ? AND status!='returned'", args);
    return (sale: sale, bills: bills.round());
  }

  /// Aaj ki sale + bills + munafa (admin) + cash (aaya − gaya) + kal ki sale (muqable ke liye).
  Future<DashboardSummary> todaySummary({DateTime? now}) async {
    final t = now ?? DateTime.now();
    final today = await todayTotals(now: t);
    final r = todayRange(t);
    final bills = await _scalar(
        "SELECT COUNT(*) FROM sales WHERE createdAt BETWEEN ? AND ? AND status!='returned'", [r.start, r.end]);
    final y = todayRange(t.subtract(const Duration(days: 1)));
    final ySale = await _scalar(
        "SELECT COALESCE(SUM(total),0) FROM sales WHERE createdAt BETWEEN ? AND ? AND status!='returned'",
        [y.start, y.end]);
    final cash = await _scalar(
        "SELECT COALESCE(SUM(CASE WHEN type='IN' THEN amount WHEN type='OUT' THEN -amount ELSE 0 END),0) "
        'FROM cash_transactions WHERE createdAt BETWEEN ? AND ?',
        [r.start, r.end]);
    return DashboardSummary(
      sale: today.sale,
      bills: bills.round(),
      profit: today.profit,
      cashNet: cash,
      yesterdaySale: ySale,
    );
  }

  /// Kam stock wale items (Stock Report jaisa: stock <= reorder level).
  Future<int> lowStockCount() async =>
      (await _scalar('SELECT COUNT(*) FROM products WHERE stock <= reorderLevel', const [])).round();

  /// You'll Get / You'll Give — Party Dashboard jaisi hi live-ledger closings (partyTotals).
  Future<({double toGet, double toGive})> partyTotalsNow() async {
    final rows = await PartyDashboardRepository.instance.loadParties();
    return partyTotals(rows);
  }

  /// sync_queue mein abhi tak na bheji hui rows (syncedAt NULL).
  Future<int> pendingSyncCount() async {
    final db = await AppDatabase.instance.database;
    final rows = await db.rawQuery('SELECT COUNT(*) FROM sync_queue WHERE syncedAt IS NULL');
    return (rows.first.values.first as num?)?.toInt() ?? 0;
  }

  Future<String> shopName() async => (await UserRepository.instance.getSetting('shop_name'))?.trim() ?? '';

  Future<List<Product>> loadProducts() async {
    final db = await AppDatabase.instance.database;
    final rows = await db.query('products', orderBy: 'name COLLATE NOCASE ASC');
    return rows.map(Product.fromMap).toList();
  }

  Future<List<User>> activeUsers() async => switchableUsers(await UserRepository.instance.all());

  /// Quick Switch ka password check. Purani plain-text password theek nikle to hash mein badal deta hai.
  Future<bool> verifySwitchPassword(User user, String typed) async {
    final hashed = PasswordHasher.isHashed(user.passwordHash);
    final matches = hashed ? await PasswordHasher.verify(typed, user.passwordHash) : false;
    final r = checkSwitchPassword(typed: typed, stored: user.passwordHash, storedIsHashed: hashed, hashedMatches: matches);
    if (r.ok && r.needsMigration) {
      await UserRepository.instance.upsert(User(
        username: user.username,
        displayName: user.displayName,
        role: user.role,
        passwordHash: await PasswordHasher.hash(typed),
        active: user.active,
        phone: user.phone,
      ));
    }
    return r.ok;
  }

  /// Kotlin completeQuickSwitch(): session badlo (username + role + displayName).
  Future<void> completeSwitch(User user) => Session.start(user);
}
