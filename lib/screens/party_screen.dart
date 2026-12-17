import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';

import '../db/customer_repository.dart';
import '../db/due_followup_repository.dart';
import '../db/party_repository.dart';
import '../db/supplier_repository.dart';
import '../models/due_followup.dart';
import '../models/party.dart';
import '../services/contact_picker.dart';
import '../services/session.dart';
import '../theme/theme_manager.dart';
import '../utils/input_validation.dart';
import '../utils/loc.dart';
import '../widgets/party_avatar.dart';
import 'edit_party_dialog.dart';
import 'followup_sheets.dart';
import '../utils/money_format.dart';
import '../widgets/app_ui.dart';
part 'party_screen_ui.dart';

/// Mirrors PartyActivity.kt — "Customers & Suppliers": add / edit / delete, search, "Dues only",
/// tap-for-history, call, plus the maintenance chips (Fix Balances, Merge Duplicates, Cleanup
/// Payments, Cleanup Orphaned). Sab roles (same as Kotlin).
///
/// Closing figure HAMESHA live ledger balance se aata hai (PartyRepository.liveCustomerBalances),
/// stored `balance` se nahi. Stuck balance ka field sirf admin/manager ko nazar aata hai (aur
/// PartyRepository bhi cashier ke liye ise ignore karta hai).
///
/// Baaki (Phase 6 ke agle screens): party par tap abhi history dialog kholta hai; Party Dashboard /
/// Party Transaction screens port hone par yahan se link honge.
class PartyScreen extends StatefulWidget {
  const PartyScreen({super.key});

  @override
  State<PartyScreen> createState() => _PartyScreenState();
}

class _PartyScreenState extends State<PartyScreen> with WidgetsBindingObserver {
  /// Part files (extension) se setState.
  void _set(VoidCallback fn) => setState(fn);

  bool _showingCustomers = true;
  List<Customer> _customers = const [];
  List<Supplier> _suppliers = const [];
  Map<int, double> _customerBalances = const {};
  Map<int, double> _supplierBalances = const {};

  String _query = '';
  bool _duesOnly = false;
  bool _busy = false; // double-tap guard (save + maintenance actions)

  final _name = TextEditingController();
  final _phone = TextEditingController();
  final _credit = TextEditingController();
  final _opening = TextEditingController();
  final _stuck = TextEditingController();

  StreamSubscription<List<Customer>>? _custSub;
  StreamSubscription<List<Supplier>>? _suppSub;

  bool get _canEditStuck => Session.isAdminOrManager;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _custSub = CustomerRepository.instance.watchAll().listen((_) => _reload());
    _suppSub = SupplierRepository.instance.watchAll().listen((_) => _reload());
    _reload();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _custSub?.cancel();
    _suppSub?.cancel();
    _name.dispose();
    _phone.dispose();
    _credit.dispose();
    _opening.dispose();
    _stuck.dispose();
    super.dispose();
  }

  // Kotlin onResume(): app wapas aane par balances dobara (payment kisi aur screen se ho sakti hai).
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _reload();
  }

  Future<void> _reload() async {
    try {
      final customers = await CustomerRepository.instance.listAll();
      final suppliers = await SupplierRepository.instance.listAll();
      final cb = await PartyRepository.instance.liveCustomerBalances();
      final sb = await PartyRepository.instance.liveSupplierBalances();
      if (!mounted) return;
      setState(() {
        _customers = customers;
        _suppliers = suppliers;
        _customerBalances = cb;
        _supplierBalances = sb;
      });
    } catch (e) {
      if (mounted) _toast(e.toString());
    }
  }

  void _toast(String msg, {int seconds = 3}) => AppToast.show(context, msg, seconds: seconds);

  String _rs(double v) => rsText(v);

  Color get _customerAccent => ThemeManager.palette.flatPinkFg;
  Color get _supplierAccent => ThemeManager.palette.flatCoralFg;
  Color get _accent => _showingCustomers ? _customerAccent : _supplierAccent;

  // ------------------------------------------------------------------ actions

  String _dupNameMsg(String name) => Loc.t(
      '"$name" already exists. Add something to tell them apart, e.g. "$name (Mohalla)".',
      '"$name" پہلے سے موجود ہے۔ فرق کے لیے کچھ ساتھ لکھیں، مثلاً "$name (محلہ)"۔');

  Future<bool> _confirm(String title, String message, String confirmLabel, {bool destructive = false}) =>
      AppDialogs.confirm(context, title: title, message: message, okLabel: confirmLabel, danger: destructive);

  Future<void> _runBusy(Future<void> Function() job) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await job();
    } catch (e) {
      if (mounted) _toast(e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _save() async {
    if (_busy) return;
    final limit = parseMoneyOrWarn(context, _credit.text, 'Credit Limit', 'کریڈٹ حد');
    if (limit == null) return;
    final opening = parseMoneyOrWarn(context, _opening.text, 'Opening Balance', 'افتتاحی بیلنس');
    if (opening == null) return;
    // Chhupa hua field hamesha khali => 0.0 (Kotlin jaisa).
    final double? stuck = (_showingCustomers && _canEditStuck)
        ? parseMoneyOrWarn(context, _stuck.text, 'Stuck Balance', 'پھنسا ہوا بیلنس')
        : 0.0;
    if (stuck == null) return;

    final name = _name.text.trim();
    if (name.isEmpty) {
      _toast(Loc.t('Name is required', 'نام ضروری ہے'));
      return;
    }

    // Ek jaisa naam ab ROKA jata hai (pehle sirf warning thi): Sale/Purchase party ko naam se dhoondte hain,
    // do "Ali" hon to har bill pehle wale ke khate mein chala jata. Farq ke liye naam mein ilaqa/dukaan likhein.
    final lower = name.toLowerCase();
    final exists = _showingCustomers
        ? _customers.any((c) => c.name.trim().toLowerCase() == lower)
        : _suppliers.any((s) => s.name.trim().toLowerCase() == lower);
    if (exists) {
      _toast(_dupNameMsg(name));
      return;
    }

    await _runBusy(() async {
      final res = _showingCustomers
          ? await PartyRepository.instance.addCustomer(
              name: name, phone: _phone.text, creditLimit: limit, openingBalance: opening, stuckBalance: stuck)
          : await PartyRepository.instance.addSupplier(name: name, phone: _phone.text, openingBalance: opening);
      if (!mounted) return;
      if (res == SavePartyResult.nameRequired) {
        _toast(Loc.t('Name is required', 'نام ضروری ہے'));
        return;
      }
      if (res == SavePartyResult.duplicateName) {
        _toast(_dupNameMsg(name));
        return;
      }
      _toast(Loc.t('Saved', 'محفوظ ہو گیا'));
      _name.clear();
      _phone.clear();
      _credit.clear();
      _opening.clear();
      _stuck.clear();
      await _reload();
    });
  }

  /// Kotlin `openContactPicker()`: fills Phone, and Name too when it is still blank.
  Future<void> _pickContact() async {
    final r = await ContactPicker.pickInApp(context);
    if (!mounted) return;
    switch (r.status) {
      case ContactPickStatus.picked:
        final c = r.contact!;
        setState(() {
          _phone.text = c.phone;
          if (_name.text.trim().isEmpty && c.name.trim().isNotEmpty) _name.text = c.name;
        });
        break;
      case ContactPickStatus.cancelled:
        break;
      case ContactPickStatus.noPhone:
        _snack(Loc.t('No phone number for this contact', 'اس رابطے کا کوئی نمبر نہیں'));
        break;
      case ContactPickStatus.permissionDenied:
        _snack(Loc.t('Contacts permission denied', 'رابطوں کی اجازت مسترد'));
        break;
      case ContactPickStatus.failed:
        _snack(Loc.t("Couldn't open contacts", 'رابطے نہیں کھل سکے'));
        break;
    }
  }

  void _snack(String msg) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));

  /// true = dialer khul gaya.
  Future<bool> _dial(String phone) async {
    if (phone.trim().isEmpty) return false;
    try {
      final ok = await launchUrl(Uri(scheme: 'tel', path: phone.trim()));
      if (!ok && mounted) _toast(Loc.t("Couldn't open dialer", 'ڈائلر نہیں کھل سکا'));
      return ok;
    } catch (_) {
      if (mounted) _toast(Loc.t("Couldn't open dialer", 'ڈائلر نہیں کھل سکا'));
      return false;
    }
  }

  /// Customer ko call: dialer khulte hi "call" ki entry (Rabta history / Collection mein) ban jati hai, aur
  /// nateeja likhne ki sheet khul jati hai — call se wapas aate hi wohi samne hoti hai (baat hui / nahi uthaya /
  /// wada + tareekh). Sheet band kar dein to entry "sent" rehti hai (koshish to hui).
  Future<void> _callCustomer(Customer c, double closing) async {
    final id = c.id;
    if (!await _dial(c.phone) || id == null || !mounted) return;
    try {
      final entryId = await DueFollowUpRepository.instance
          .add(partyId: id, partyName: c.name, method: FollowUpMethod.call, outcome: FollowUpOutcome.sent);
      final entry = await DueFollowUpRepository.instance.byId(entryId);
      if (!mounted) return;
      await showFollowUpSheet(context,
          partyId: id,
          partyName: c.name,
          existing: entry,
          method: FollowUpMethod.call,
          suggestedAmount: closing > 0 ? closing : 0);
    } catch (_) {}
  }

  /// Customer ki poori rabta history (call / WhatsApp / wade / nateeje), naya pehle.
  Future<void> _showRabta(Customer c, double closing) async {
    final id = c.id;
    if (id == null) return;
    await showFollowUpTimeline(context, partyId: id, partyName: c.name, totalDue: closing > 0 ? closing : 0);
  }

  // ------------------------------------------------------------------ edit dialogs

  // Poora edit dialog ab edit_party_dialog.dart mein hai (Party Details ka ✏️ bhi wahi kholta hai).
  Future<void> _editCustomer(Customer c) async {
    if (_busy) return;
    if (await showEditCustomerDialog(context, c) && mounted) await _reload();
  }

  Future<void> _editSupplier(Supplier s) async {
    if (_busy) return;
    if (await showEditSupplierDialog(context, s) && mounted) await _reload();
  }

  // ------------------------------------------------------------------ delete

  // Kotlin ne yahan STORED balance (c.totalPayable) dikhaya tha; hum live ledger balance dikhate hain
  // (baaki screen ke saath mel — "balance drift" fix).
  Future<void> _deleteCustomer(Customer c) async {
    final closing = partyClosing(
        opening: c.openingBalance, running: _customerBalances[c.id] ?? 0.0, stuck: c.stuckBalance);
    final String message;
    if (closing.abs() > 0.009) {
      final direction = closing > 0
          ? Loc.t("you'll get from them", 'آپ نے ان سے لینے ہیں')
          : Loc.t("you'll give to them", 'آپ نے انہیں دینے ہیں');
      final amt = closing.abs().round().toString();
      message = Loc.t(
        '${c.name} still has an outstanding balance of Rs $amt ($direction). Deleting this customer will permanently lose track of this due. Delete anyway?',
        '${c.name} کا Rs $amt ($direction) کا واجب الادا بیلنس ہے۔ اس کسٹمر کو حذف کرنے سے یہ ریکارڈ ہمیشہ کے لیے ختم ہو جائے گا۔ پھر بھی حذف کریں؟',
      );
    } else {
      message = Loc.t('Delete ${c.name}? This cannot be undone.', '${c.name} کو حذف کریں؟ اسے واپس نہیں لایا جا سکتا۔');
    }
    if (!await _confirm(Loc.t('Delete Customer', 'کسٹمر حذف کریں'), message, Loc.t('Delete', 'حذف کریں'),
        destructive: true)) {
      return;
    }
    await _runBusy(() async {
      await PartyRepository.instance.deleteCustomer(c);
      if (mounted) _toast(Loc.t('Deleted', 'حذف ہو گیا'));
      await _reload();
    });
  }

  Future<void> _deleteSupplier(Supplier s) async {
    final closing = partyClosing(opening: s.openingBalance, running: _supplierBalances[s.id] ?? 0.0);
    final String message;
    if (closing.abs() > 0.009) {
      final direction = closing > 0
          ? Loc.t("you'll give to them", 'آپ نے انہیں دینے ہیں')
          : Loc.t("you'll get from them", 'آپ نے ان سے لینے ہیں');
      final amt = closing.abs().round().toString();
      message = Loc.t(
        '${s.name} still has an outstanding balance of Rs $amt ($direction). Deleting this supplier will permanently lose track of this due. Delete anyway?',
        '${s.name} کا Rs $amt ($direction) کا واجب الادا بیلنس ہے۔ اس سپلائر کو حذف کرنے سے یہ ریکارڈ ہمیشہ کے لیے ختم ہو جائے گا۔ پھر بھی حذف کریں؟',
      );
    } else {
      message = Loc.t('Delete ${s.name}? This cannot be undone.', '${s.name} کو حذف کریں؟ اسے واپس نہیں لایا جا سکتا۔');
    }
    if (!await _confirm(Loc.t('Delete Supplier', 'سپلائر حذف کریں'), message, Loc.t('Delete', 'حذف کریں'),
        destructive: true)) {
      return;
    }
    await _runBusy(() async {
      await PartyRepository.instance.deleteSupplier(s);
      if (mounted) _toast(Loc.t('Deleted', 'حذف ہو گیا'));
      await _reload();
    });
  }

  // ------------------------------------------------------------------ maintenance chips

  Future<void> _fixBalances() async {
    final ok = await _confirm(
      Loc.t('Recalculate Balances', 'بیلنس دوبارہ شمار کریں'),
      Loc.t(
          "This checks every customer's and supplier's balance against their actual bills and payments, and fixes any that don't match. Continue?",
          'یہ ہر کسٹمر اور سپلائر کا بیلنس ان کے اصل بلوں اور ادائیگیوں سے ملا کر چیک کرے گا، اور جو میل نہیں کھاتے انہیں ٹھیک کر دے گا۔ جاری رکھیں؟'),
      Loc.t('Recalculate', 'دوبارہ شمار کریں'),
    );
    if (!ok) return;
    await _runBusy(() async {
      final r = await PartyRepository.instance.recalculateBalances();
      if (!mounted) return;
      _toast(r.customersFixed + r.suppliersFixed == 0
          ? Loc.t('All balances already correct', 'تمام بیلنس پہلے ہی درست ہیں')
          : Loc.t('Fixed ${r.customersFixed} customer(s), ${r.suppliersFixed} supplier(s)',
              '${r.customersFixed} کسٹمرز اور ${r.suppliersFixed} سپلائرز کا بیلنس ٹھیک ہو گیا'));
      await _reload();
    });
  }

  Future<void> _mergeDuplicates() async {
    final ok = await _confirm(
      Loc.t('Merge Duplicates', 'ڈپلیکیٹ ملائیں'),
      Loc.t(
          "This finds customers/suppliers that share the exact same name, combines their purchase/sale history and balance into one record, and deletes the extra copy. This can't be undone. Continue?",
          'یہ ایک جیسے نام والے کسٹمرز/سپلائرز کو ڈھونڈ کر ان کی خرید/فروخت کی تاریخ اور بیلنس ایک ریکارڈ میں ملا دے گا، اور اضافی کاپی حذف کر دے گا۔ یہ واپس نہیں ہو سکتا۔ جاری رکھیں؟'),
      Loc.t('Merge', 'ملائیں'),
      destructive: true,
    );
    if (!ok) return;
    await _runBusy(() async {
      final r = await PartyRepository.instance.mergeDuplicateParties();
      if (!mounted) return;
      _toast(r.customersMerged + r.suppliersMerged == 0
          ? Loc.t('No duplicates found', 'کوئی ڈپلیکیٹ نہیں ملا')
          : Loc.t('Merged ${r.customersMerged} customer(s), ${r.suppliersMerged} supplier(s)',
              '${r.customersMerged} کسٹمرز اور ${r.suppliersMerged} سپلائرز ملا دیے گئے'));
      await _reload();
    });
  }

  String _cleanedMessage(String enOne, String urOne, CleanupPaymentsResult r) => Loc.t(
        'Removed ${r.paymentsRemoved} $enOne payment(s). Fixed ${r.recalc.customersFixed} customer(s), ${r.recalc.suppliersFixed} supplier(s)',
        '${r.paymentsRemoved} $urOne ادائیگیاں حذف ہو گئیں۔ ${r.recalc.customersFixed} کسٹمرز اور ${r.recalc.suppliersFixed} سپلائرز کا بیلنس ٹھیک ہو گیا',
      );

  Future<void> _cleanupPayments() async {
    await _runBusy(() async {
      final groups = await PartyRepository.instance.findDuplicatePayments();
      if (!mounted) return;
      if (groups.isEmpty) {
        _toast(Loc.t('No duplicate payments found', 'کوئی ڈپلیکیٹ ادائیگی نہیں ملی'));
        return;
      }
      final totalRows = groups.fold<int>(0, (a, g) => a + g.remove.length);
      final totalAmount = groups.fold<double>(0, (a, g) => a + g.removeTotal);
      final lines = groups.map((g) {
        final ref = g.reference.length > 24 ? g.reference.substring(0, 24) : g.reference;
        return '• ${g.partyName} ($ref) — ${g.remove.length} × ${_rs(g.removeTotal / g.remove.length)}';
      }).join('\n');
      final ok = await _confirm(
        Loc.t('Cleanup Payments', 'ادائیگیاں صاف کریں'),
        Loc.t(
            "Found $totalRows leftover duplicate payment(s) totalling ${_rs(totalAmount)}:\n\n$lines\n\nEach of these is an old row a bill edit left behind before the sync fix — the one correct payment for each bill is kept, only the extra copies above are removed. Balances will be corrected afterward. This can't be undone. Continue?",
            'بل ایڈٹ کے دوران sync fix سے پہلے رہ جانے والی $totalRows پرانی ڈپلیکیٹ ادائیگیاں ملیں، مجموعی رقم ${_rs(totalAmount)}:\n\n$lines\n\nہر بل کی ایک درست ادائیگی رکھی جائے گی، صرف اضافی کاپیاں حذف ہوں گی۔ اس کے بعد بیلنس ٹھیک کر دیا جائے گا۔ یہ واپس نہیں ہو سکتا۔ جاری رکھیں؟'),
        Loc.t('Clean Up', 'صاف کریں'),
        destructive: true,
      );
      if (!ok || !mounted) return;
      // Wahi groups jo preview mein dikhaye gaye.
      final r = await PartyRepository.instance.cleanupDuplicatePayments(groups);
      if (!mounted) return;
      _toast(
          r.paymentsRemoved == 0
              ? Loc.t('No duplicate payments found', 'کوئی ڈپلیکیٹ ادائیگی نہیں ملی')
              : _cleanedMessage('duplicate', 'ڈپلیکیٹ', r),
          seconds: 5);
      await _reload();
    });
  }

  Future<void> _cleanupOrphaned() async {
    await _runBusy(() async {
      final payments = await PartyRepository.instance.findOrphanedPayments();
      if (!mounted) return;
      if (payments.isEmpty) {
        _toast(Loc.t('No orphaned payments found', 'کوئی بے مالک ادائیگی نہیں ملی'));
        return;
      }
      final cNames = {for (final c in _customers) c.id: c.name};
      final sNames = {for (final s in _suppliers) s.id: s.name};
      final total = payments.fold<double>(0, (a, p) => a + p.amount);
      final lines = payments.map((p) {
        final name = (p.partyType == 'customer' ? cNames[p.partyId] : sNames[p.partyId]) ?? '#${p.partyId}';
        final ref = p.reference.length > 24 ? p.reference.substring(0, 24) : p.reference;
        return '• $name ($ref) — ${_rs(p.amount)}';
      }).join('\n');
      final ok = await _confirm(
        Loc.t('Cleanup Orphaned Payments', 'بے مالک ادائیگیاں صاف کریں'),
        Loc.t(
            "Found ${payments.length} orphaned payment(s) totalling ${_rs(total)}:\n\n$lines\n\nEach of these is a bill-payment row whose purchase/sale bill was deleted by an old app version before it cleaned up this row too — it's being wrongly counted as real money, throwing that party's balance the wrong way. Balances will be corrected afterward. This can't be undone. Continue?",
            'ان میں سے ہر ایک اس بل کی ادائیگی ہے جس کا purchase/sale پرانی ایپ ورژن سے حذف ہوا تھا مگر یہ ادائیگی حذف نہیں ہوئی — یہ غلطی سے اصل رقم شمار ہو رہی ہے اور پارٹی کا بیلنس غلط سمت دکھا رہی ہے۔ اس کے بعد بیلنس ٹھیک کر دیا جائے گا۔ یہ واپس نہیں ہو سکتا۔ جاری رکھیں؟'),
        Loc.t('Clean Up', 'صاف کریں'),
        destructive: true,
      );
      if (!ok || !mounted) return;
      final r = await PartyRepository.instance.cleanupOrphanedPayments(payments);
      if (!mounted) return;
      _toast(
          r.paymentsRemoved == 0
              ? Loc.t('No orphaned payments found', 'کوئی بے مالک ادائیگی نہیں ملی')
              : _cleanedMessage('orphaned', 'بے مالک', r),
          seconds: 5);
      await _reload();
    });
  }

  // ------------------------------------------------------------------ history dialogs

  Future<void> _showCustomerHistory(Customer c) async {
    final sales = await PartyRepository.instance.salesByCustomer(c.id!);
    if (!mounted) return;
    await _historyDialog(
      name: c.name,
      accent: _customerAccent,
      icon: Icons.person,
      opening: c.openingBalance,
      running: _customerBalances[c.id] ?? 0.0,
      stuck: c.stuckBalance,
      emptyText: Loc.t('No sales yet', 'ابھی تک کوئی سیل نہیں ہوئی'),
      rows: [for (final s in sales) (s.createdAt, s.total, s.paid)],
    );
  }

  Future<void> _showSupplierHistory(Supplier s) async {
    final purchases = await PartyRepository.instance.purchasesBySupplier(s.id!);
    if (!mounted) return;
    await _historyDialog(
      name: s.name,
      accent: _supplierAccent,
      icon: Icons.shopping_bag,
      opening: s.openingBalance,
      running: _supplierBalances[s.id] ?? 0.0,
      stuck: 0.0,
      emptyText: Loc.t('No purchases yet', 'ابھی تک کوئی خریداری نہیں ہوئی'),
      rows: [for (final p in purchases) (p.createdAt, p.total, p.paid)],
    );
  }

  Future<void> _historyDialog({
    required String name,
    required Color accent,
    required IconData icon,
    required double opening,
    required double running,
    required double stuck,
    required String emptyText,
    required List<(int, double, double)> rows,
  }) {
    final p = ThemeManager.palette;
    final fmt = DateFormat('dd MMM yyyy, hh:mm a');
    // Newest first; bill number nahi, sirf tareekh (Kotlin jaisa).
    final sorted = [...rows]..sort((a, b) => b.$1.compareTo(a.$1));
    final hasStuck = stuck != 0.0;
    const light = Color(0xFFF2F3FF);

    return showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: p.bg,
        insetPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 24),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        clipBehavior: Clip.antiAlias,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: 520, maxHeight: MediaQuery.of(ctx).size.height * 0.8),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Container(
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [accent, Color.lerp(accent, Colors.white, 0.3)!]),
              ),
              child: Row(children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(color: p.cardWhite, shape: BoxShape.circle),
                  child: Icon(icon, color: accent, size: 18),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(name, style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold)),
                    const SizedBox(height: 6),
                    Row(children: [
                      Expanded(
                        child: Text(
                          hasStuck
                              ? '${Loc.t('Daily', 'روزانہ')}: ${_rs(opening + running)}'
                              : '${Loc.t('Opening', 'ابتدائی')}: ${_rs(opening)}',
                          style: const TextStyle(color: light, fontSize: 11.5),
                        ),
                      ),
                      Text(
                        hasStuck
                            ? '${Loc.t('Total', 'کل')}: ${_rs(opening + running + stuck)}'
                            : '${Loc.t('Closing', 'اختتامی')}: ${_rs(opening + running)}',
                        style: const TextStyle(color: Colors.white, fontSize: 12.5, fontWeight: FontWeight.bold),
                      ),
                    ]),
                    if (hasStuck)
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text('${Loc.t('Stuck', 'اسٹک')}: ${_rs(stuck)}',
                            style: const TextStyle(color: light, fontSize: 11.5)),
                      ),
                  ]),
                ),
              ]),
            ),
            Flexible(
              child: sorted.isEmpty
                  ? Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(emptyText, style: TextStyle(color: p.textMuted, fontSize: 12.5)),
                    )
                  : ListView(
                      shrinkWrap: true,
                      padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
                      children: [
                        for (final r in sorted)
                          Container(
                            margin: const EdgeInsets.only(bottom: 10),
                            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                            decoration: BoxDecoration(
                              color: p.cardWhite,
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(color: p.border),
                            ),
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Row(children: [
                                Expanded(
                                  child: Text(fmt.format(DateTime.fromMillisecondsSinceEpoch(r.$1)),
                                      style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: p.textDark)),
                                ),
                                Text(_rs(r.$2), style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: accent)),
                              ]),
                              const SizedBox(height: 4),
                              Text('${Loc.t('Paid', 'ادا شدہ')}: ${_rs(r.$3)}',
                                  style: TextStyle(fontSize: 11.5, color: p.textMuted)),
                            ]),
                          ),
                      ],
                    ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 16),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton(
                  style: FilledButton.styleFrom(
                      backgroundColor: accent,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
                  onPressed: () => Navigator.pop(ctx),
                  child: Text(Loc.t('Close', 'بند کریں')),
                ),
              ),
            ),
          ]),
        ),
      ),
    );
  }

  // ------------------------------------------------------------------ build

  @override
  Widget build(BuildContext context) {
    final p = ThemeManager.palette;
    final rows = _buildRows(p);
    return Scaffold(
      backgroundColor: p.bg,
      body: Column(children: [
        _header(p),
        Expanded(
          child: ListView(
            // Neeche 90 ka khali hissa: aakhri card gesture-nav strip se upar scroll ho sake
            // (Kotlin "TABLET/DENSITY FIX": aakhri row ka Edit/Delete nahi dabta tha).
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 90),
            children: [
              _tabs(p),
              const SizedBox(height: 16),
              _formCard(p),
              const SizedBox(height: 18),
              _listHeader(p),
              _searchField(p),
              const SizedBox(height: 10),
              _chipRow(p),
              const SizedBox(height: 12),
              ...rows,
            ],
          ),
        ),
      ]),
    );
  }

}
