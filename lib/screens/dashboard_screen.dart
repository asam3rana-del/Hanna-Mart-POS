import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData, LogicalKeyboardKey;
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/due_followup.dart';
import '../db/dashboard_repository.dart';
import '../db/due_followup_repository.dart';
import '../db/party_dashboard_repository.dart';
import '../desktop/desktop_prefs.dart';
import '../desktop/desktop_shell.dart';
import '../models/misc_entities.dart';
import '../models/product.dart';
import '../services/biometric.dart';
import '../services/app_update.dart';
import '../services/crash_handler.dart';
import '../services/crash_reporter.dart';
import '../services/permissions.dart';
import '../services/session.dart';
import '../sync/settings_sync.dart';
import '../theme/theme_manager.dart';
import '../utils/loc.dart';
import '../widgets/menu_row.dart' show IconBadge;
import '../widgets/party_quick_add_menu.dart' show showPartyPickerForPayment;
import '../widgets/role_guard.dart';
import '../widgets/todays_collection_card.dart';
import 'ai_assistant_screen.dart';
import 'amanat_loan_screen.dart';
import 'backup_export_screen.dart';
import 'daily_bills_screen.dart';
import 'daily_report_screen.dart';
import '../db/wasooli_repository.dart';
import '../models/wasooli_plan.dart' show WasooliProgress;
import 'collection_hub_screen.dart';
import 'wasooli_run_screen.dart';
import '../services/collection_actions.dart';
import 'item_search_screen.dart';
import 'items_screen.dart';
import 'login_screen.dart';
import 'party_dashboard_screen.dart';
import 'party_transaction_screen.dart';
import 'purchase_screen.dart';
import 'sale_screen.dart';
import 'settings_screen.dart';
import '../widgets/hanna_pos_logo.dart';
import 'stock_report_screen.dart';
import '../services/extra_tools.dart';
import '../services/error_log.dart';
import '../services/dashboard_prefs.dart';
import '../services/voice_input.dart';
import '../utils/money_format.dart';
import 'reports_screen.dart';
import 'galla_screen.dart';
import 'later_goods_screen.dart';
import '../db/later_goods_repository.dart';
import '../db/read_scope.dart';
import '../db/party_repository.dart';
import '../widgets/app_ui.dart';
import '../db/purchase_later_repository.dart';
import 'purchase_later_screen.dart';
import '../db/customer_order_repository.dart';
import '../models/customer_order.dart';
import 'customer_orders_screen.dart';
import '../app_info.dart';
import '../db/db_health.dart';
import 'shop_setup_screen.dart';
import '../db/user_repository.dart';
import '../mart/mart_hub_screen.dart';

part 'dashboard_home.dart';
part 'dashboard_dialogs.dart';
part 'dashboard_desktop.dart';

/// Ek dashboard card. [open] aur [onTap] dono null => abhi port nahi hua ("Coming soon").
class _Action {
  final String en, ur, subEn, subUr;
  final IconData icon;
  final Color bg, fg;
  final Widget Function()? open;
  final VoidCallback? onTap;

  /// > 0 => icon ke saath chhota laal number (jaise overdue parties ki ginti).
  final int badge;
  const _Action(this.en, this.ur, this.subEn, this.subUr, this.icon, this.bg, this.fg,
      {this.open, this.onTap, this.badge = 0});
}

/// Mirrors MainActivity.kt — header (Settings / dark toggle / Quick Switch), live item-rate search,
/// Customer/Supplier search, QUICK ACTIONS grid, DUES SUMMARY (You'll get / give).
///
/// Data + faislay `lib/db/dashboard_repository.dart` mein hain (pure functions, test/dashboard_test.dart).
/// Kotlin Dashboard par sirf quick actions hain; baqi screens (Reports, Products, Zakat ...) Kotlin mein
/// Settings/Reports ke andar hain — Flutter mein bhi wahin (SettingsScreen link rows + ReportsScreen hub).
class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key});

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  static const _am = {'admin', 'manager'};
  static const _admin = {'admin'};

  // Kotlin: get/give green & red semantic hain — theme badalne par bhi wahi rehte hain.
  static const _partyGreen = Color(0xFF1B8A4A);
  static const _partyRed = Color(0xFFD32F4A);

  static const _defaultShopName = AppInfo.defaultShopName;

  AppPalette get _p => ThemeManager.palette;

  final _searchCtrl = TextEditingController();
  final _searchFocus = FocusNode(); // PC: Ctrl+F
  List<Product>? _products; // cache; doosri screen se wapas aane par reset
  List<Product> _matches = const [];
  String _query = '';

  // Party (Customer + Supplier) nateeje — ab wahi ek search bar (_searchCtrl) chalata hai.
  List<PartyRow>? _parties; // cache; doosri screen se wapas aane par reset
  List<PartyRow> _partyMatches = const [];
  bool _showCustomers = true;
  bool _showSuppliers = true;

  double _toGet = 0;
  double _toGive = 0;
  CollectionFocus? _focus; // "Aaj ki Wasooli" card (sirf jin ke paas due_reminders access hai)
  WasooliProgress? _wasooli; // card par aaj mila + kaam ki patti
  int _pending = 0;
  String _shopName = '';
  bool _syncing = false;

  // Premium Dashboard (dashboard_home.dart).
  DashboardSummary _summary = DashboardSummary.empty;
  int _lowStock = 0;
  int _laterCount = 0; // "Baad mein dena" — customers ka abhi na diya maal (lines)
  int _laterInCount = 0; // "Baad mein aayega" — suppliers se abhi na mila maal (lines)
  List<CustomerOrder> _ordersToday = const []; // advance wale orders jo AAJ dene hain
  List<String>? _dbProblems; // Database ki sehat (quick_check) — kharabi ho to laal patti
  Timer? _healthTimer;
  int _drift = 0; // Admin: kitni parties ka stored balance ledger se farq (0 = sab theek)
  final Set<String> _shown = {}; // jin cards ki chhupi raqam abhi dikh rahi hai (sale / profit / get / give)
  bool _wasooliOpen = false;

  /// Extension (dashboard_home.dart) se setState.
  void _set(VoidCallback f) => setState(f);

  @override
  void initState() {
    super.initState();
    _refresh();
    DesktopShell.rootShown.addListener(_onRootShown);
    ExtraTools.revision.addListener(_onToolsChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) => _checkLastCrash());
    // Nayi dukaan: pehli dafa Admin ko 3 qadam ka setup (naam / rang / extra hisse).
    WidgetsBinding.instance.addPostFrameCallback((_) => _maybeOfferSetup());
    // Database ki sehat: khulne ke thori der baad, ek dafa (sirf parhta hai). Timer — screen band ho to ruk jaye.
    _healthTimer = Timer(const Duration(seconds: 6), () async {
      final r = await DbHealth.check();
      if (mounted && !r.ok) setState(() => _dbProblems = r.problems);
    });
    // Naya update (har 6 ghante mein ek dafa, internet ho to) — Hanna Installment jaisa (docs/UPDATES.md).
    WidgetsBinding.instance.addPostFrameCallback((_) => Future.delayed(const Duration(seconds: 4), () {
          if (mounted) AppUpdate.checkOnStart(context);
        }));
  }

  Future<void> _maybeOfferSetup() async {
    try {
      final name = (await UserRepository.instance.getSetting('shop_name')) ?? '';
      final done = await ShopSetupScreen.alreadyDone();
      if (!mounted || !ShopSetupScreen.shouldOffer(isAdmin: Session.isAdmin, shopName: name, alreadyDone: done)) return;
      await Navigator.of(context).push(MaterialPageRoute<bool>(builder: (_) => const ShopSetupScreen()));
      if (mounted) await _refresh();
    } catch (e, st) {
      ErrorLog.note('shop_setup.offer', e, st);
    }
  }

  /// Kotlin `showCrashDialog`: pichli baar crash hui ho to log dikhao (Share / Copy / Dismiss).
  Future<void> _checkLastCrash() async {
    // Chupke se pakri ghaltiyan (khud-ba-khud backup waghera) — dialog nahi, sirf developer ko (Sync ho to).
    ErrorLog.uploadIfAny().ignore();
    final text = await CrashHandler.getLastCrash();
    if (text == null || !mounted) return;
    // Cloud Sync juda ho to developer ko khud (Firestore crash_reports) — dialog ka intezar kiye baghair.
    CrashReporter.uploadIfNew(text).ignore();
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: Text(Loc.t('App crashed last time', 'پچھلی بار ایپ کریش ہوئی تھی')),
        content: SingleChildScrollView(
          child: SelectableText(CrashHandler.preview(text), style: const TextStyle(fontSize: 12.5)),
        ),
        actions: [
          TextButton(
            onPressed: () async {
              try {
                await launchUrl(CrashReporter.whatsAppUri(text), mode: LaunchMode.externalApplication);
              } catch (_) {}
              await CrashHandler.clearLastCrash();
              if (ctx.mounted) Navigator.of(ctx).pop();
            },
            child: Text(Loc.t('Send to developer', 'ڈیولپر کو بھیجیں')),
          ),
          TextButton(
            onPressed: () async {
              await Share.share(text, subject: '${AppInfo.appName} Crash Log');
              await CrashHandler.clearLastCrash();
              if (ctx.mounted) Navigator.of(ctx).pop();
            },
            child: Text(Loc.t('Share', 'شیئر کریں')),
          ),
          TextButton(
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: text));
              if (ctx.mounted) {
                ScaffoldMessenger.of(ctx).showSnackBar(
                  SnackBar(content: Text(Loc.t('Copied', 'کاپی ہو گیا'))),
                );
              }
            },
            child: Text(Loc.t('Copy', 'کاپی')),
          ),
          TextButton(
            onPressed: () async {
              await CrashHandler.clearLastCrash();
              if (ctx.mounted) Navigator.of(ctx).pop();
            },
            child: Text(Loc.t('Dismiss', 'برخاست کریں')),
          ),
        ],
      ),
    );
  }

  @override
  void dispose() {
    _healthTimer?.cancel();
    DesktopShell.rootShown.removeListener(_onRootShown);
    ExtraTools.revision.removeListener(_onToolsChanged);
    _searchCtrl.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  // ------------------------------------------------------------------ data

  /// Kotlin onResume: loadDashboard + loadShopName + loadPartySummary + sync pending.
  /// Har hissa alag try mein — ek fail ho to baqi numbers phir bhi dikhen.
  Future<void> _refresh() => ReadScope.run(_refreshInScope);

  /// Ek daur ([ReadScope]): ledger / dueSales ek dafa bante hain, aur sab hisse SATH SATH chalte hain (pehle ek ke
  /// baad ek). Har hissa apni ghalti alag sambhalta hai — jaisa pehle tha.
  Future<void> _refreshInScope() async {
    final repo = DashboardRepository.instance;
    String? error;
    Future<T?> soft<T>(Future<T> Function() f) async {
      try {
        return await f();
      } catch (_) {
        return null; // Wasooli / aaj ka hisaab: purane number rahein, toast nahi
      }
    }

    Future<T?> loud<T>(Future<T> Function() f) async {
      try {
        return await f();
      } catch (e) {
        error ??= e.toString();
        return null;
      }
    }

    final dues = Permissions.can('due_reminders');
    final fFocus = dues ? soft(() => DueFollowUpRepository.instance.todaysFocus()) : Future<CollectionFocus?>.value();
    final fWasooli =
        dues ? soft(() async => (await WasooliRepository.instance.load()).progress) : Future<WasooliProgress?>.value();
    final fParty = loud(repo.partyTotalsNow);
    final fPending = loud(repo.pendingSyncCount);
    final fShop = loud(repo.shopName);
    final fSummary = soft(() => repo.todaySummary());
    final fLow = soft(repo.lowStockCount);
    final fLater = soft(() => LaterGoodsRepository.instance.pendingCount());
    final fLaterIn = soft(() => PurchaseLaterRepository.instance.pendingCount());
    final fOrders = soft(() async => ordersDueToday(await CustomerOrderRepository.instance.all(), DateTime.now()));
    // Hisaab ka roz ka check (sirf Admin): isi daur ka ledger — alag mehnat nahi. Sirf ginti, kuch nahi likhta.
    final fDrift = Session.isAdmin
        ? soft(() async {
            final r = await PartyRepository.instance.recalculateBalances(dryRun: true);
            return r.customersFixed + r.suppliersFixed;
          })
        : Future<int?>.value(0);

    final focus = await fFocus;
    final wasooli = await fWasooli;
    final party = await fParty;
    final pending = await fPending;
    final shop = await fShop;
    final summary = await fSummary;
    final low = await fLow;
    final later = await fLater;
    final laterIn = await fLaterIn;
    final orders = await fOrders;
    final drift = await fDrift;
    if (!mounted) return;
    setState(() {
      if (summary != null) _summary = summary;
      if (low != null) _lowStock = low;
      if (later != null) _laterCount = later;
      if (laterIn != null) _laterInCount = laterIn;
      if (orders != null) _ordersToday = orders;
      if (drift != null) _drift = drift;
      if (party != null) {
        _toGet = party.toGet;
        _toGive = party.toGive;
      }
      if (pending != null) _pending = pending;
      if (shop != null) _shopName = shop;
      _focus = focus;
      _wasooli = wasooli;
    });
    final err = error; // closure ne badla — promote ke liye local
    if (err != null) _toast(err);
  }

  /// Ek hi search bar: items (rate) AUR parties (customer / supplier) dono ek sath dhundta hai.
  Future<void> _onSearch(String q) async {
    final t = q.trim();
    setState(() => _query = t);
    if (t.isEmpty) {
      setState(() {
        _matches = const [];
        _partyMatches = const [];
      });
      return;
    }
    try {
      _products ??= await DashboardRepository.instance.loadProducts();
    } catch (e) {
      _toast(e.toString());
      return;
    }
    // Parties ka load fail ho jaye to bhi items dikhen.
    try {
      _parties ??= await PartyDashboardRepository.instance.loadParties();
    } catch (_) {}
    // Is dauran user ne aur type kar diya ho to purana jawab na dikhayen.
    if (!mounted || _searchCtrl.text.trim() != t) return;
    setState(() {
      _matches = dashboardSearch(_products!, t);
      _partyMatches = _parties == null
          ? const []
          : dashboardPartySearch(_parties!, t, customers: _showCustomers, suppliers: _showSuppliers);
    });
  }

  /// Header ka Sync button: Settings wala Sync Now (internet nahi => message). Baad mein dashboard refresh.
  Future<void> _syncNow() async {
    if (_syncing) return;
    setState(() => _syncing = true);
    try {
      final summary = await SettingsSync.syncNow();
      if (!mounted) return;
      _toast(summary ?? Loc.t('No internet connection', 'انٹرنیٹ کنکشن نہیں'));
    } catch (_) {
      if (mounted) _toast(Loc.t('Sync failed', 'سنک ناکام'));
    } finally {
      if (mounted) setState(() => _syncing = false);
    }
    if (!mounted) return;
    _products = null;
    _parties = null;
    await _refresh();
    if (_query.isNotEmpty) _onSearch(_searchCtrl.text);
  }

  bool get _canSeeSuppliers => _am.contains(Session.role); // cashier ko supplier screen band

  void _onToolsChanged() {
    if (mounted) setState(() {});
  }

  /// PC sidebar se wapas Dashboard par aaye (yahan ka `_push` nahi chala) — numbers dobara padho.
  void _onRootShown() {
    if (!mounted) return;
    _products = null;
    _parties = null;
    _refresh();
    if (_query.isNotEmpty) _onSearch(_searchCtrl.text);
  }

  // ------------------------------------------------------------ navigation

  Future<void> _push(Widget screen) async {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => screen));
    if (!mounted) return;
    _products = null; // products doosri screen par badal sakte hain
    _parties = null; // baqaya badal gaya ho sakta hai
    _refresh();
    if (_query.isNotEmpty) _onSearch(_searchCtrl.text);
  }

  /// Payment Received / Made: parties load karke seedha picker kholta hai; chunne par us party ka
  /// payment dialog (baqaya "Full due" ke saath) khulta hai.
  Future<void> _quickPayment({required bool forCustomer}) async {
    try {
      final parties = await PartyDashboardRepository.instance.loadParties();
      if (!mounted) return;
      await showPartyPickerForPayment(
        context,
        parties: parties,
        forCustomer: forCustomer,
        onPicked: (r) => _push(PartyTransactionScreen(
          partyId: r.id,
          partyName: r.name,
          isCustomer: r.isCustomer,
          openPayment: true,
          dueHint: r.closing > 0 ? r.closing : 0,
        )),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString())));
    }
  }

  void _run(_Action a) {
    if (a.onTap != null) {
      a.onTap!();
    } else if (a.open != null) {
      _push(a.open!());
    } else {
      _toast(Loc.t('Coming soon', 'جلد آ رہا ہے'));
    }
  }

  Future<void> _logout() async {
    await Session.clear();
    if (!mounted) return;
    Navigator.of(context).pushAndRemoveUntil(MaterialPageRoute(builder: (_) => const LoginScreen()), (_) => false);
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(msg)));
  }

  // ------------------------------------------------------------ quick switch

  Future<void> _openQuickSwitch() async {
    final List<User> users;
    try {
      users = await DashboardRepository.instance.activeUsers();
    } catch (e) {
      _toast(e.toString());
      return;
    }
    if (!mounted || users.isEmpty) return;
    final picked = await showDialog<User>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(Loc.t('Switch User', 'یوزر تبدیل کریں')),
        content: SizedBox(
          width: double.maxFinite,
          child: ListView(
            shrinkWrap: true,
            children: [for (final u in users) _switchRow(ctx, u)],
          ),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: Text(Loc.t('Cancel', 'منسوخ کریں')))],
      ),
    );
    if (picked == null || !mounted) return;
    await _attemptSwitch(picked);
  }

  Widget _switchRow(BuildContext ctx, User u) {
    final p = _p;
    final isCurrent = u.username == Session.username;
    final roleColor = Color(roleColorValue(u.role));
    final roleLabel = u.role.isEmpty ? '' : u.role[0].toUpperCase() + u.role.substring(1);
    return Opacity(
      opacity: isCurrent ? 0.55 : 1,
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 4),
        decoration: BoxDecoration(
          color: p.cardWhite,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: p.border),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: isCurrent ? null : () => Navigator.pop(ctx, u),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(children: [
              CircleAvatar(
                radius: 19,
                backgroundColor: roleColor,
                child: Text(
                  u.displayName.isEmpty ? '?' : u.displayName.substring(0, 1).toUpperCase(),
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(
                    isCurrent ? '${u.displayName} (${Loc.t('Current', 'موجودہ')})' : u.displayName,
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: p.textDark),
                  ),
                  const SizedBox(height: 2),
                  Text(roleLabel, style: TextStyle(fontSize: 11.5, color: roleColor)),
                ]),
              ),
              if (!isCurrent) Icon(Icons.chevron_right, color: p.textMuted),
            ]),
          ),
        ),
      ),
    );
  }

  /// Kotlin attemptQuickSwitch(): pehle fingerprint; na ho / cancel ho / fail ho to us user ka password.
  Future<void> _attemptSwitch(User user) async {
    if (await Biometric.isAvailable()) {
      final ok = await Biometric.authenticate(
        reason: Loc.t('Verify fingerprint to switch to ${user.displayName}',
            '${user.displayName} کے اکاؤنٹ پر جانے کے لیے فنگر پرنٹ سے تصدیق کریں'),
      );
      if (!mounted) return;
      if (ok) {
        await _completeSwitch(user);
        return;
      }
    }
    await _askPassword(user);
  }

  Future<void> _askPassword(User user) async {
    final typed = await showDialog<String>(context: context, builder: (_) => _PasswordDialog(name: user.displayName));
    if (typed == null || !mounted) return;
    final bool ok;
    try {
      ok = await DashboardRepository.instance.verifySwitchPassword(user, typed);
    } catch (e) {
      _toast(e.toString());
      return;
    }
    if (!mounted) return;
    if (ok) {
      await _completeSwitch(user);
    } else {
      _toast(Loc.t('Wrong password', 'غلط پاس ورڈ'));
    }
  }

  /// Kotlin completeQuickSwitch(): session badlo aur dashboard naye role ke hisaab se dobara banao (recreate()).
  Future<void> _completeSwitch(User user) async {
    await DashboardRepository.instance.completeSwitch(user);
    if (!mounted) return;
    _toast(Loc.t('Switched to ${user.displayName}', '${user.displayName} پر سوئچ ہو گیا'));
    Navigator.of(context).pushAndRemoveUntil(MaterialPageRoute(builder: (_) => const DashboardScreen()), (_) => false);
  }

  // ---------------------------------------------------------------- actions

  /// Kotlin `quickActions` list, usi tarteeb mein.
  List<_Action> _quickActions(AppPalette p) {
    final role = Session.role;
    return [
      _Action('Sale', 'سیل', 'Start a new sale', 'نئی سیل شروع کریں', Icons.shopping_cart_outlined, p.flatPurpleBg, p.flatPurpleFg,
          open: () => const SaleScreen()),
      _Action('Quick Sale', 'کوئیک سیل', 'Fast single-item sale', 'ایک آئٹم کی تیز سیل', Icons.timer_outlined, p.flatPurpleBg,
          p.flatPurpleFg,
          open: () => const SaleScreen(openQuickSale: true)),
      // Hanna Mart: counter / shift band, offers, loyalty, kanda items, category report (sab roles; andar role ke hisaab se).
      _Action('Mart Tools', 'مارٹ ٹولز', 'Counter close, offers, loyalty', 'کاؤنٹر بند، آفرز، پوائنٹس', Icons.storefront_rounded,
          p.flatAmberBg, p.flatAmberFg,
          open: () => const MartHubScreen()),
      // Hanna AI (offline): bol kar sale / purchase / hisaab — kuch khud save nahi hota.
      _Action('Hanna AI', 'حنا AI', 'Speak: sale, purchase, reports', 'بول کر: سیل، خریداری، رپورٹ', Icons.auto_awesome_rounded,
          p.flatAmberBg, p.flatAmberFg,
          open: () => const AiAssistantScreen()),
      if (role == 'admin')
        _Action('Purchase', 'خریداری', 'Record a purchase', 'خریداری درج کریں', Icons.inventory_2_outlined, p.flatCoralBg, p.flatCoralFg,
            open: () => const RoleGuard(allowed: _admin, child: PurchaseScreen())),
      // Daily Bills (admin/manager) ab seedha dashboard par; Cash in/out dashboard se hata diya
      // (Settings -> Cash & Bank aur Customers & Suppliers se ab bhi khulta hai).
      if (_am.contains(role))
        _Action('Daily Bills', 'روزانہ بلز', 'One bill per customer per day', 'ہر کسٹمر کا دن کا ایک بل', Icons.receipt_long_outlined,
            p.flatAmberBg, p.flatAmberFg,
            open: () => const DailyBillsScreen()),
      // Payments ke do alag tiles: ek tap => seedha party picker (beech ki Customers screen / chooser khatam).
      _Action('Payment\nReceived', 'ادائیگی\nوصول', 'Money received from a customer', 'کسٹمر سے رقم وصول', Icons.south_west, p.flatTealBg,
          p.flatTealFg,
          onTap: () => _quickPayment(forCustomer: true)),
      // Supplier screen cashier ke liye band (PartyTransactionScreen ki tarah).
      if (_am.contains(role))
        _Action('Payment\nMade', 'ادائیگی\nادا', 'Money paid to a supplier', 'سپلائر کو رقم ادا', Icons.north_east, p.flatCoralBg,
            p.flatCoralFg,
            onTap: () => _quickPayment(forCustomer: false)),
      if (Permissions.can('due_reminders'))
        _Action('Collection', 'وصولی', 'Remind today + all pending dues', 'آج کی یاد دہانی اور تمام بقایا', Icons.bolt_rounded,
            p.flatAmberBg, p.flatAmberFg,
            open: () => const CollectionHubScreen(), badge: _wasooli?.left ?? (_focus?.overdueCount ?? 0)),
      // Receivables (aging) ab Collection ke andar 3rd tab ("Aging") — wasooli sab ek page par.
      _Action('Customers &\nSuppliers', 'گاہک اور\nسپلائر', 'Manage ledgers & dues', 'کھاتے اور بقایا', Icons.people_outline, p.flatPinkBg,
          p.flatPinkFg,
          open: () => const PartyDashboardScreen()),
      // Amanat / Loan: ab Due Reminders se alag, seedha dashboard par (add / edit / delete wahin;
      // party 'customers' table se hi sync hoti hai, is liye baqi parties ki tarah sab devices par auto-sync).
      if (_am.contains(role) && ExtraTools.on(ExtraTool.amanat))
        _Action('Deposit / Loan', 'امانت / قرض', 'Deposits held & loans given', 'رکھوائی امانت اور دیے گئے قرض', Icons.account_balance_wallet_outlined,
            p.flatAmberBg, p.flatAmberFg,
            open: () => const AmanatLoanScreen()),
      _Action('Low Stock', 'کم اسٹاک', 'Items needing restock', 'دوبارہ منگوانے والی اشیاء', Icons.warning_amber_rounded, AppTone.bad.bg,
          _partyRed,
          open: () => const StockReportScreen(lowStockOnly: true), badge: _lowStock),
      _Action('Goods to give', 'باقی مال', 'Sold but not given yet', 'بیچا مگر ابھی نہیں دیا', Icons.inventory_2_outlined,
          p.flatAmberBg, p.flatAmberFg,
          open: () => const LaterGoodsScreen(), badge: _laterCount),
      _Action('Goods to receive', 'مال آنا باقی', 'Bought but not received yet', 'خریدا مگر ابھی نہیں ملا',
          Icons.local_shipping_outlined, p.flatBlueBg, p.flatBlueFg,
          open: () => const PurchaseLaterScreen(), badge: _laterInCount),
      if (Permissions.canAnyReport())
        _Action('Reports', 'رپورٹس', 'Sale, profit, stock & party reports', 'سیل، منافع، اسٹاک اور پارٹی رپورٹس',
            Icons.trending_up, p.flatPurpleBg, p.flatPurpleFg,
            open: () => const ReportsScreen()),
      // Kotlin jaisa: Items tile sab roles ko (koi gate nahi). ItemsScreen ke andar cashier ko cost nahi
      // dikhta aur add/edit/delete sirf admin (lib/screens/items_screen.dart, items_repository.dart).
      _Action('Items', 'آئٹمز', 'Products, categories & units', 'پروڈکٹس، کیٹیگریز اور یونٹس', Icons.list_alt, p.flatBlueBg, p.flatBlueFg,
          open: () => const ItemsScreen()),
      if (_am.contains(role))
        _Action('Backup', 'بیک اپ', 'Export data (CSV + PDF)', 'ڈیٹا ایکسپورٹ', Icons.save_outlined, p.flatBlueBg, p.flatBlueFg,
            open: () => const BackupExportScreen()),
      // Galla: Cash In/Out + Register + Day book ek jagah (neeche tab).
      _Action('Galla', 'گلہ', 'Cash, register & day book', 'کیش، رجسٹر اور روزنامچہ', Icons.menu_book_outlined, p.flatTealBg,
          p.flatTealFg,
          open: () => const GallaScreen()),
      // Din ki Report (munafa samet) — sirf jinhein Reports summary ki ijazat (Admin / Manager).
      if (Permissions.can('reports_summary'))
        _Action('Daily Report', 'روزانہ رپورٹ', 'Day / week / month summary — WhatsApp', 'دن / ہفتہ / مہینہ کا خلاصہ — واٹس ایپ',
            Icons.summarize_outlined, p.flatPurpleBg, p.flatPurpleFg,
            open: () => const DailyReportScreen()),
      if (showsLogoutTile(role))
        _Action('Logout', 'لاگ آؤٹ', 'Sign out of this session', 'اس سیشن سے سائن آؤٹ کریں', Icons.logout, AppTone.bad.bg, _partyRed,
            onTap: _logout),
    ];
  }

  // ------------------------------------------------------------------ build

  @override
  Widget build(BuildContext context) => _updateBackGuard(_buildBody(context));

  /// Update download chal raha ho to Dashboard par back dabane se app band nahi hoti (download toot jata) —
  /// sirf peeche chali jati hai (Hanna Installment wala fix).
  Widget _updateBackGuard(Widget child) => ValueListenableBuilder<double?>(
        valueListenable: AppUpdate.downloading,
        builder: (_, v, c) => PopScope(
          canPop: v == null,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop && AppUpdate.busy) AppUpdate.moveAppToBack();
          },
          child: c!,
        ),
        child: child,
      );

  Widget _buildBody(BuildContext context) {
    final p = _p;
    final mq = MediaQuery.of(context);
    if (DesktopPrefs.wide(mq.size.width)) return _desktop(p, mq);
    // Phone / tablet: naya Premium (Executive) layout — dashboard_home.dart.
    return _homeBody(p, mq);
  }

  // ------------------------------------------------------------ PC (Windows) layout

}

