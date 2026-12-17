import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';
import 'package:intl/intl.dart';

import '../db/party_dashboard_repository.dart';
import '../models/product.dart';
import '../services/session.dart';
import '../theme/theme_manager.dart';
import '../utils/loc.dart';
import '../widgets/party_quick_add_menu.dart';
import '../widgets/role_guard.dart';
import '../db/due_reminders_repository.dart' show PartyDueStatus;
import 'amanat_loan_screen.dart';
import 'galla_screen.dart';
import 'item_search_screen.dart';
import 'login_screen.dart';
import 'party_screen.dart';
import 'edit_party_dialog.dart';
import 'party_transaction_screen.dart';
import 'product_screen.dart';
import 'purchase_history_screen.dart';
import 'purchase_screen.dart';
import 'reports_screen.dart';
import 'sale_history_screen.dart';
import 'sale_screen.dart';
import 'settings_screen.dart';
import '../services/permissions.dart';
import '../services/extra_tools.dart';
import '../services/voice_input.dart';
import '../utils/money_format.dart';
import '../widgets/app_ui.dart';
part 'party_dashboard_dialogs.dart';
part 'party_dashboard_ui.dart';

/// Mirrors PartyDashboardActivity.kt (+ PartyQuickAddMenu.kt ka "+" menu, chhota hissa).
///
/// "You'll Get / You'll Give" summary cards + Parties / Transactions / Items tabs + search +
/// neeche Add Purchase / "+" / Add Sale bar. Sab roles (Kotlin jaisa); andar ke role checks:
///  * cost / purchase data (Purchase Rate, Purchased totals) sirf admin/manager ko — cashier ke
///    liye repository load hi nahi karta (PORTING_PLAN §1).
///  * Edit Rates, Add Item, Add Purchase sirf admin.
///  * Sale row tap (edit) sirf admin — Day Book jaisa.
///
/// Abhi baaki (Phase 6 ke agle screens / Phase 7 / Phase 10):
///  * Purchase row tap => saved purchase edit (PurchaseScreen(editBillNo:), sirf admin).
///  * "+" menu: Sale/Purchase Return (History, Phase 7); Payment Received/Made abhi Payments
///    screen kholta hai (party picker + openPayment PartyQuickAddMenu.kt ke saath aayega).
///  * Overdue / Due Today badge: ab hai (DB v10 sales.dueDate).
///  * Reports (Phase 9). Share summary: share sheet (share_plus); na khule to clipboard.
class PartyDashboardScreen extends StatefulWidget {
  /// Dashboard "Payments" tile (Kotlin `quickPayment=true`): screen khulte hi Received/Made chooser,
  /// phir searchable party picker — Customers -> "+" -> Payment -> party ke 3 tap bachte hain.
  final bool quickPayment;

  const PartyDashboardScreen({super.key, this.quickPayment = false});

  @override
  State<PartyDashboardScreen> createState() => _PartyDashboardScreenState();
}

enum _Tab { parties, transactions, items }

class _SheetItem {
  final IconData icon;
  final Color color;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  const _SheetItem(this.icon, this.color, this.title, this.subtitle, this.onTap);
}

class _PartyDashboardScreenState extends State<PartyDashboardScreen> {
  /// Part files (extension) se setState.
  void _set(VoidCallback fn) => setState(fn);

  _Tab _tab = _Tab.parties;
  PartyFilter _filter = PartyFilter.all;

  List<PartyRow> _parties = const [];
  DashboardTransactions _tx = const DashboardTransactions([], {});
  List<ItemAgg> _items = const [];
  bool _loadingTab = false;

  final _partyQ = TextEditingController();
  final _txQ = TextEditingController();
  final _itemQ = TextEditingController();

  final _dateFmt = DateFormat('dd MMM yyyy');
  final _dateTimeFmt = DateFormat('dd MMM, hh:mm a');

  AppPalette get _p => ThemeManager.palette;
  Color get _green => _p.flatTealFg;
  Color get _orange => _p.flatCoralFg;
  Color get _blue => _p.flatBlueFg;
  Color get _purple => _p.flatPurpleFg;
  Color get _gold => _p.flatAmberFg;
  Color get _red => _p.red;

  bool get _canSeeCost => Session.isAdminOrManager;

  bool _quickPaymentShown = false;

  @override
  void initState() {
    super.initState();
    _loadParties();
  }

  @override
  void dispose() {
    _partyQ.dispose();
    _txQ.dispose();
    _itemQ.dispose();
    super.dispose();
  }

  // ------------------------------------------------------------------ data

  Future<void> _loadParties() async {
    try {
      final rows = await PartyDashboardRepository.instance.loadParties();
      if (!mounted) return;
      setState(() => _parties = rows);
      if (widget.quickPayment && !_quickPaymentShown) {
        _quickPaymentShown = true;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _showPaymentChooser();
        });
      }
    } catch (e) {
      _toast(e.toString());
    }
  }

  Future<void> _loadTx() async {
    setState(() => _loadingTab = true);
    try {
      final data = await PartyDashboardRepository.instance.loadTransactions();
      if (!mounted) return;
      setState(() => _tx = data);
    } catch (e) {
      _toast(e.toString());
    } finally {
      if (mounted) setState(() => _loadingTab = false);
    }
  }

  Future<void> _loadItems() async {
    setState(() => _loadingTab = true);
    try {
      final data = await PartyDashboardRepository.instance.loadItems();
      if (!mounted) return;
      setState(() => _items = data);
    } catch (e) {
      _toast(e.toString());
    } finally {
      if (mounted) setState(() => _loadingTab = false);
    }
  }

  /// Kotlin onResume() + tab kholna: party balances hamesha; baaki tabs jab khule hon.
  Future<void> _reloadActive() async {
    await _loadParties();
    if (!mounted) return;
    if (_tab == _Tab.transactions) await _loadTx();
    if (_tab == _Tab.items) await _loadItems();
  }

  void _setTab(_Tab t) {
    if (_tab == t) return;
    setState(() => _tab = t);
    _reloadActive();
  }

  // ------------------------------------------------------------------ helpers

  String _rs(double v) => rsText(v);

  void _toast(String msg) => AppToast.show(context, msg);

  /// Screen kholo, wapas aane par data taza (Kotlin onResume).
  Future<void> _push(Widget page) async {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => page));
    if (mounted) _reloadActive();
  }

  BoxDecoration _cardDeco(AppPalette p) => BoxDecoration(
        color: p.cardWhite,
        borderRadius: BorderRadius.circular(20),
        boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.05), blurRadius: 6, offset: const Offset(0, 2))],
      );

  // ------------------------------------------------------------------ actions

  void _openParty(PartyRow r) {
    _push(PartyTransactionScreen(partyId: r.id, partyName: r.name, isCustomer: r.isCustomer));
  }

  /// Seedha edit (pehle: party kholo => ✏️ => dialog; ab list se ek tap).
  Future<void> _editParty(PartyRow r) async {
    try {
      final name = await editPartyById(context, id: r.id, isCustomer: r.isCustomer);
      if (name == null || !mounted) return;
      _toast(Loc.t('Saved', 'محفوظ ہو گیا'));
      await _loadParties();
    } catch (e) {
      _toast('Could not edit party: $e');
    }
  }

  void _openTx(TxRow row) {
    if (row.isSale) {
      if (!Session.isAdmin) {
        _toast(Loc.t('Only Admin can edit a sale', 'صرف ایڈمن سیل ایڈٹ کر سکتا ہے'));
        return;
      }
      _push(SaleScreen(editInvoice: row.reference));
    } else {
      if (!Session.isAdmin) {
        _toast(Loc.t('Only Admin can edit a purchase', 'صرف ایڈمن خریداری ایڈٹ کر سکتا ہے'));
        return;
      }
      _push(PurchaseScreen(editBillNo: row.reference));
    }
  }

  Future<void> _logout() async {
    await Session.clear();
    if (!mounted) return;
    Navigator.of(context)
        .pushAndRemoveUntil(MaterialPageRoute(builder: (_) => const LoginScreen()), (_) => false);
  }

  Future<void> _copySummary() async {
    final t = partyTotals(_parties);
    final text = Loc.t(
      "You'll Get: Rs ${t.toGet.round()}\nYou'll Give: Rs ${t.toGive.round()}",
      'آپ کو ملیں گے: روپے ${t.toGet.round()}\nآپ کو دینے ہیں: روپے ${t.toGive.round()}',
    );
    try {
      await Share.share(text);
    } catch (_) {
      // Share sheet na khule (jaise kuch iPad/desktop) to clipboard par wapas.
      await Clipboard.setData(ClipboardData(text: text));
      _toast(Loc.t('Summary copied', 'خلاصہ کاپی ہو گیا'));
    }
  }

  void _toggleSummaryFilter(PartyFilter target) {
    setState(() {
      _filter = _filter == target ? PartyFilter.all : target;
      _tab = _Tab.parties;
    });
    _loadParties();
  }

  // ------------------------------------------------------------------ sheets / dialogs

  Future<void> _showSheet({
    required IconData icon,
    required String title,
    required String subtitle,
    required List<_SheetItem> items,
  }) {
    final p = _p;
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: p.cardWhite,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.8),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 12),
              child: Row(children: [
                CircleAvatar(radius: 22, backgroundColor: p.navy.withValues(alpha: 0.12), child: Icon(icon, color: p.navy)),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(title, style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: p.textDark)),
                    Text(subtitle, style: TextStyle(fontSize: 12.5, color: p.textMuted)),
                  ]),
                ),
              ]),
            ),
            Divider(height: 1, color: p.border),
            Flexible(
              child: ListView.separated(
                shrinkWrap: true,
                itemCount: items.length,
                separatorBuilder: (_, __) => Divider(height: 1, color: p.border),
                itemBuilder: (_, i) {
                  final it = items[i];
                  return ListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 2),
                    leading: CircleAvatar(
                        radius: 20, backgroundColor: it.color.withValues(alpha: 0.14), child: Icon(it.icon, color: it.color, size: 20)),
                    title: Text(it.title, style: TextStyle(fontWeight: FontWeight.bold, color: p.textDark)),
                    subtitle: Text(it.subtitle, style: TextStyle(fontSize: 12.5, color: p.textMuted)),
                    trailing: Icon(Icons.chevron_right, color: p.textMuted),
                    onTap: () {
                      Navigator.pop(ctx);
                      it.onTap();
                    },
                  );
                },
              ),
            ),
          ]),
        ),
      ),
    );
  }

  void _showMainMenu() {
    _showSheet(
      icon: Icons.menu,
      title: Loc.t('Menu', 'مینو'),
      subtitle: Loc.t('Jump to any section', 'کسی بھی سیکشن پر جائیں'),
      items: [
        if (Session.isAdmin)
          _SheetItem(Icons.inventory_2_outlined, _blue, Loc.t('Products', 'پروڈکٹس'),
              Loc.t('Manage your inventory items', 'اپنے انوینٹری آئٹمز کا انتظام کریں'),
              () => _push(const RoleGuard(allowed: {'admin'}, child: ProductScreen()))),
        if (Permissions.canAnyReport())
          _SheetItem(Icons.trending_up, _purple, Loc.t('Reports', 'رپورٹس'),
              Loc.t('Sales, stock & financial overview', 'سیل، اسٹاک اور مالیاتی جائزہ'),
              () => _push(const ReportsScreen())),
        if (Permissions.can('cash_register'))
          _SheetItem(Icons.account_balance_wallet_outlined, _green, Loc.t('Cash In/Out', 'کیش ان/آؤٹ'),
              Loc.t('Record cash movements', 'کیش کی آمد و رفت درج کریں'),
              () => _push(const GallaScreen(initial: GallaTab.cash))),
        _SheetItem(Icons.search, _green, Loc.t('Item Rate Search', 'آئٹم ریٹ سرچ'),
            Loc.t("Look up any item's price", 'کسی بھی آئٹم کی قیمت دیکھیں'), () => _push(const ItemSearchScreen())),
        _SheetItem(Icons.settings_outlined, _orange, Loc.t('Settings', 'سیٹنگز'),
            Loc.t('App preferences & account', 'ایپ کی ترتیبات اور اکاؤنٹ'), () => _push(const SettingsScreen())),
        _SheetItem(Icons.logout, _red, Loc.t('Logout', 'لاگ آؤٹ'),
            Loc.t('Sign out of this session', 'اس سیشن سے سائن آؤٹ کریں'), _logout),
      ],
    );
  }

  void _showQuickAdd() {
    showPartyMenuSheet(
      context,
      icon: Icons.add,
      title: Loc.t('Quick Add', 'فوری اندراج'),
      subtitle: Loc.t('Choose an action', 'ایک عمل منتخب کریں'),
      items: [
        PartyMenuItem(Icons.receipt_long, _red, Loc.t('Add Sale', 'سیل شامل کریں'),
            Loc.t('Create a new sale invoice', 'نیا سیل انوائس بنائیں'), () => _push(const SaleScreen())),
        if (Session.isAdmin)
          PartyMenuItem(Icons.shopping_cart_outlined, _blue, Loc.t('Add Purchase', 'خریداری شامل کریں'),
              Loc.t('Create a new purchase bill', 'نیا خریداری بل بنائیں'),
              () => _push(const RoleGuard(allowed: {'admin'}, child: PurchaseScreen()))),
        // Kotlin: return History screens se hoti hai (Sale History = Return/Delete/Edit, admin-only buttons andar).
        PartyMenuItem(Icons.undo, _orange, Loc.t('Sale Return', 'سیل واپسی'),
            Loc.t('Return items from a past sale', 'پچھلی سیل سے آئٹمز واپس کریں'),
            () => _push(const SaleHistoryScreen())),
        if (Session.isAdmin)
          PartyMenuItem(Icons.undo, _green, Loc.t('Purchase Return', 'خریداری واپسی'),
              Loc.t('Return items from a past purchase', 'پچھلی خریداری سے آئٹمز واپس کریں'),
              () => _push(const PurchaseHistoryScreen())),
        PartyMenuItem(Icons.person_add_alt, _purple, Loc.t('New Party', 'نئی پارٹی'),
            Loc.t('Add a customer or supplier', 'کسٹمر یا سپلائر شامل کریں'), () => _push(const PartyScreen())),
        PartyMenuItem(Icons.account_balance_wallet_outlined, _green, Loc.t('Payment Received', 'ادائیگی وصول ہوئی'),
            Loc.t('Record money received', 'موصول ہونے والی رقم درج کریں'), () => _pickPartyForPayment(forCustomer: true)),
        // Supplier screen cashier ke liye band (PartyTransactionScreen._blocked) — menu mein bhi nahi.
        if (Session.isAdminOrManager)
          PartyMenuItem(Icons.account_balance, _gold, Loc.t('Payment Made', 'ادائیگی ہوئی'),
              Loc.t('Record money paid out', 'ادا کی گئی رقم درج کریں'), () => _pickPartyForPayment(forCustomer: false)),
      ],
    );
  }

  /// Kotlin quickPayment: sirf Payment Received / Payment Made ka chooser (Add Sale/Purchase nahi).
  void _showPaymentChooser() {
    showPartyMenuSheet(
      context,
      icon: Icons.account_balance_wallet_outlined,
      title: Loc.t('Payment', 'ادائیگی'),
      subtitle: Loc.t('Choose an action', 'ایک عمل منتخب کریں'),
      items: [
        PartyMenuItem(Icons.account_balance_wallet_outlined, _green, Loc.t('Payment Received', 'ادائیگی وصول ہوئی'),
            Loc.t('Record money received', 'موصول ہونے والی رقم درج کریں'), () => _pickPartyForPayment(forCustomer: true)),
        // Supplier screen cashier ke liye band.
        if (Session.isAdminOrManager)
          PartyMenuItem(Icons.account_balance, _gold, Loc.t('Payment Made', 'ادائیگی ہوئی'),
              Loc.t('Record money paid out', 'ادا کی گئی رقم درج کریں'), () => _pickPartyForPayment(forCustomer: false)),
      ],
    );
  }

  /// Kotlin showPartyPickerForPayment(): party chunein => PartyTransactionScreen payment dialog
  /// pehle se khuli (openPayment) — party ka ledger kholne ka ek tap bachta hai.
  void _pickPartyForPayment({required bool forCustomer}) {
    showPartyPickerForPayment(
      context,
      parties: _parties,
      forCustomer: forCustomer,
      onPicked: (r) => _push(PartyTransactionScreen(
        partyId: r.id,
        partyName: r.name,
        isCustomer: r.isCustomer,
        openPayment: true,
        dueHint: r.closing > 0 ? r.closing : 0,
      )),
    );
  }

  Future<void> _showFilterDialog() async {
    final p = _p;
    final options = <(PartyFilter, String)>[
      (PartyFilter.all, Loc.t('All Parties', 'تمام پارٹیز')),
      (PartyFilter.customers, Loc.t('Customers Only', 'صرف کسٹمرز')),
      (PartyFilter.suppliers, Loc.t('Suppliers Only', 'صرف سپلائرز')),
      (PartyFilter.receivable, Loc.t("Receivable Only (You'll Get)", 'صرف وصولی باقی (آپ کو ملیں گے)')),
      (PartyFilter.payable, Loc.t("Payable Only (You'll Give)", 'صرف ادائیگی باقی (آپ کو دینے ہیں)')),
    ];
    final picked = await showDialog<PartyFilter>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: Text(Loc.t('Filter', 'فلٹر')),
        children: [
          for (final o in options)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, o.$1),
              child: Row(children: [
                Expanded(child: Text(o.$2, style: TextStyle(color: p.textDark))),
                if (_filter == o.$1) Icon(Icons.check, color: p.flatTealFg),
              ]),
            ),
        ],
      ),
    );
    if (picked != null && mounted) setState(() => _filter = picked);
  }

  Future<void> _showItemDetail(ItemAgg c) async {
    final p = _p;
    final pr = c.product;
    Widget line(String label, String value, [Color? color]) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(children: [
            Expanded(child: Text(label, style: TextStyle(fontSize: 14, color: p.textMuted))),
            Text(value, style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: color ?? p.textDark)),
          ]),
        );

    final edit = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(pr.name),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            line(Loc.t('Category', 'کیٹگری'), pr.category.isEmpty ? '-' : pr.category),
            line(Loc.t('Unit', 'یونٹ'), pr.unit),
            line(Loc.t('Current Stock', 'موجودہ اسٹاک'), pr.formatStockBreakdown()),
            if (_canSeeCost) line(Loc.t('Purchase Rate', 'خرید ریٹ'), _rs(pr.cost), _orange),
            line(Loc.t('Retail Sale Rate', 'ریٹیل ریٹ'), _rs(pr.salePrice), _blue),
            line(Loc.t('Wholesale Rate', 'ہول سیل ریٹ'), _rs(pr.wholesalePrice), _purple),
            Divider(color: p.border),
            line(Loc.t('Total Sold (all-time)', 'کل فروخت'), '${c.soldQty} · ${_rs(c.soldAmt)}', _green),
            if (_canSeeCost)
              line(Loc.t('Total Purchased (all-time)', 'کل خریداری'), '${c.purQty} · ${_rs(c.purAmt)}', _orange),
          ]),
        ),
        actions: [
          if (Session.isAdmin) TextButton(onPressed: () => Navigator.pop(ctx, true), child: Text(Loc.t('Edit', 'ایڈٹ'))),
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(Loc.t('Close', 'بند کریں'))),
        ],
      ),
    );
    if (edit == true && mounted) _showEditRates(c);
  }

  Future<void> _showEditRates(ItemAgg c) async {
    final result = await showDialog<({double cost, double sale, double wholesale})>(
      context: context,
      builder: (_) => _EditRatesDialog(product: c.product),
    );
    if (result == null || !mounted) return;
    try {
      await PartyDashboardRepository.instance.saveRates(
        c.product.barcode,
        cost: result.cost,
        salePrice: result.sale,
        wholesalePrice: result.wholesale,
      );
      _toast(Loc.t('Rates updated', 'ریٹ اپڈیٹ ہو گئی'));
      await _loadItems();
    } catch (e) {
      _toast(e.toString());
    }
  }

  // ------------------------------------------------------------------ build

  @override
  Widget build(BuildContext context) {
    final p = _p;
    return Scaffold(
      backgroundColor: p.bg,
      body: Column(children: [
        _header(p),
        Expanded(
          child: Stack(children: [
            CustomScrollView(slivers: [
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(14, 18, 14, 0),
                sliver: SliverToBoxAdapter(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    _summaryCards(p),
                    if (Session.isAdminOrManager && ExtraTools.on(ExtraTool.amanat)) ...[
                      const SizedBox(height: 12),
                      _amanatTile(p),
                    ],
                    const SizedBox(height: 16),
                    _tabs(p),
                    const SizedBox(height: 14),
                    _searchRow(p),
                    const SizedBox(height: 14),
                  ]),
                ),
              ),
              SliverPadding(padding: const EdgeInsets.symmetric(horizontal: 14), sliver: _listSliver(p)),
              const SliverToBoxAdapter(child: SizedBox(height: 110)), // neeche wali bar se door
            ]),
            Positioned(left: 0, right: 0, bottom: 0, child: _bottomBar(p)),
          ]),
        ),
      ]),
    );
  }
}
