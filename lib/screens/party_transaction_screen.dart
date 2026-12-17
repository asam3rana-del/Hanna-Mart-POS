import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';

import '../db/app_database.dart';
import '../db/due_reminders_repository.dart' show whatsAppDigits;
import '../db/party_repository.dart';
import '../db/party_transaction_repository.dart';
import '../db/user_repository.dart';
import '../db/purchase_history_repository.dart';
import '../db/sale_history_repository.dart';
import '../db/payment_repository.dart';
import '../models/misc_entities.dart';
import '../models/party.dart';
import '../models/purchase.dart';
import '../models/return_entry.dart';
import '../models/sale.dart';
import '../services/session.dart';
import '../services/whatsapp_sender.dart';
import '../theme/theme_manager.dart';
import '../utils/bill_doc.dart';
import '../utils/loc.dart';
import '../utils/slip_pdf_data.dart';
import '../utils/slip_text.dart';
import '../db/later_goods_repository.dart';
import 'later_goods_screen.dart';
import '../utils/sale_cart.dart' show formatQty;
import '../widgets/party_avatar.dart';
import '../widgets/slip_share.dart';
import '../widgets/role_guard.dart';
import 'bill_preview_screen.dart';
import 'edit_party_dialog.dart';
import 'for_whom_screen.dart';
import 'payments_screen.dart' show showPaymentDialog;
import 'purchase_screen.dart';
import 'sale_screen.dart';
import '../widgets/contact_pick_button.dart';
import '../utils/money_format.dart';
import '../widgets/app_ui.dart';
import '../db/purchase_later_repository.dart';
import 'purchase_later_screen.dart';
import 'balance_history_screen.dart';
import '../widgets/tip_banner.dart';
part 'party_transaction_dialogs.dart';
part 'party_transaction_ui.dart';

/// Mirrors PartyTransactionActivity.kt.
///
/// Ek party (customer / supplier) ki APNI transactions: balance card (Opening + You'll Get/Give),
/// Stuck split card, stat grid (Total / Paid / Overdue / Credit Limit / Last activity), Share
/// Statement, search + All/Bills/Payments chips, aur bills + standalone payments ki merged list.
///
///  * Bill row tap => "Billed Items" dialog: har line Edit (qty/rate) / Delete — sirf admin.
///  * Payment row: Edit / Delete (admin) aur Share. Header: Edit Name, Receive/Make Payment.
///  * Balance HAMESHA live ledger se (opening + running + stuck), stored field se nahi.
///
/// Farq (Flutter):
///  * Share Statement / Share receipt: share plugin nahi, clipboard mein copy hota hai
///    (Party Dashboard ke Share summary jaisa).
///  * Payment save ke baad "Share receipt?" offer nahi — har payment row par Share chip hai.
///  * Overdue ab asli hai: bill ki `dueDate` (DB v10, Due Reminders screen se set hoti hai) guzar chuki ho
///    aur paisa baqi ho to.
///  * Supplier ki screen sirf admin/manager ke liye (cashier ko purchase data nahi milta).
class PartyTransactionScreen extends StatefulWidget {
  final int partyId;
  final String partyName;
  final bool isCustomer;

  /// Dashboard "+" menu ke Payment Received/Made ke liye: screen khulte hi payment dialog.
  final bool openPayment;

  /// Picker se aaye to party ka baqaya pehle se maloom hai (stats load hone se pehle dialog khulta hai).
  final double dueHint;

  const PartyTransactionScreen({
    super.key,
    required this.partyId,
    required this.partyName,
    required this.isCustomer,
    this.openPayment = false,
    this.dueHint = 0,
  });

  @override
  State<PartyTransactionScreen> createState() => _PartyTransactionScreenState();
}

class _PartyTransactionScreenState extends State<PartyTransactionScreen> {
  /// Part files (extension) se setState.
  void _set(VoidCallback fn) => setState(fn);

  final _repo = PartyTransactionRepository.instance;
  final _dateTimeFmt = DateFormat('dd MMM yyyy, hh:mm a');
  final _dateFmt = DateFormat('dd MMM yyyy');
  final _searchCtrl = TextEditingController();

  late String _name = widget.partyName;
  String _phone = '';
  PartyTxStats? _stats;
  List<TxEntry> _entries = const [];
  TxFilter _filter = TxFilter.all;
  // Amanat / Loan (sirf customers): party ki qism aur bachi hui raqam (signed: loan +, amanat -). Display-only.
  String _loanKind = '';
  double _loanOutstanding = 0.0;
  bool _loading = true;
  bool _hasForWhom = false; // customer ke kuch bill "kis ke liye" wale (cook / caterer)
  int _laterCount = 0; // Customer: abhi na diya maal; supplier: abhi na mila maal (lines)
  int _loadSeq = 0; // Kotlin loadJob.cancel(): purani load ka late natija naya na bigaade.

  AppPalette get _p => ThemeManager.palette;
  bool get _blocked => !widget.isCustomer && !Session.isAdminOrManager;
  Color get _accent => widget.isCustomer ? _p.flatTealFg : _p.flatCoralFg;

  @override
  void initState() {
    super.initState();
    if (_blocked) return;
    _load();
    if (widget.openPayment) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _payment());
    }
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  // ---------------------------------------------------------------- helpers

  String _rs(double v) => rsText(v);

  void _toast(String msg) => AppToast.show(context, msg);

  bool _requireAdmin() {
    if (Session.isAdmin) return true;
    _toast(Loc.t('Only Admin can do this action', 'صرف ایڈمن یہ عمل کر سکتا ہے'));
    return false;
  }

  /// Khata adjustment (bina cash) ka unwan: musbat = balance kam, manfi = balance zyada.
  String _adjTitle(Payment pay) => pay.amount >= 0
      ? Loc.t('Adjustment (balance reduced)', 'ایڈجسٹمنٹ (بقایا کم)')
      : Loc.t('Adjustment (balance added)', 'ایڈجسٹمنٹ (بقایا زیادہ)');

  String _payLabel(Payment pay) {
    if (pay.method == adjustmentMethod) {
      return _adjTitle(pay) + (pay.note.isNotEmpty ? '  \u2022  ${pay.note}' : '');
    }
    final base = widget.isCustomer
        ? Loc.t('Payment Received', 'ادائیگی وصول ہوئی')
        : Loc.t('Payment Made', 'ادائیگی ہوئی');
    return '$base  \u2022  ${pay.method.toUpperCase()}'
        '${pay.note.isNotEmpty ? '  \u2022  ${pay.note}' : ''}'
        '${pay.billReference.isNotEmpty ? '  \u2022  ${Loc.t('Against', 'برائے راست')} ${pay.billReference}' : ''}';
  }

  // ------------------------------------------------------------ amanat / loan

  bool get _hasLoanRows => _entries.any((e) => e.isLoan);

  /// Ledger row ka naam: kind (loan / amanat) x type (given / recovered / adjusted / removed).
  String _loanLabel(ReturnLogRow r) {
    final amanat = r.kind == 'amanat';
    final String base;
    switch (r.type) {
      case kLogGiven:
        base = amanat ? Loc.t('Deposit Received', 'امانت وصول ہوئی') : Loc.t('Loan Given', 'قرض دیا');
        break;
      case kLogRecovered:
        base = amanat ? Loc.t('Deposit Returned', 'امانت واپس کی') : Loc.t('Loan Recovered', 'قرض وصول ہوا');
        break;
      case kLogRemoved:
        base = amanat ? Loc.t('Deposit Entry Removed', 'امانت کی انٹری ہٹائی') : Loc.t('Loan Entry Removed', 'قرض کی انٹری ہٹائی');
        break;
      default:
        base = amanat ? Loc.t('Deposit Adjusted', 'امانت ایڈجسٹ') : Loc.t('Loan Adjusted', 'قرض ایڈجسٹ');
    }
    return r.id == -1 ? '$base  \u2022  ${Loc.t('earlier records', 'پرانا ریکارڈ')}' : base;
  }

  String get _loanChipLabel =>
      _loanKind == 'amanat' ? Loc.t('Deposit', 'امانت') : Loc.t('Loan', 'قرض');

  // ------------------------------------------------------------------- load

  Future<void> _load() async {
    final seq = ++_loadSeq;
    try {
      final d = await _repo.load(isCustomer: widget.isCustomer, partyId: widget.partyId);
      if (!mounted || seq != _loadSeq) return;
      _hasForWhom = widget.isCustomer && d.sales.any((s) => s.status == 'active' && s.forWhom.isNotEmpty);
      try {
        // Customer: abhi na diya maal; supplier: abhi na mila maal ("baad mein aayega").
        _laterCount = widget.isCustomer
            ? await LaterGoodsRepository.instance.pendingCount(customerId: widget.partyId)
            : await PurchaseLaterRepository.instance.pendingCount(supplierId: widget.partyId);
      } catch (_) {}
      if (!mounted || seq != _loadSeq) return;

      final bills = <TxBill>[
        for (final s in d.sales) (total: s.total, paid: s.paid, status: s.status, createdAt: s.createdAt, dueDate: s.dueDate),
        for (final b in d.purchases) (total: b.total, paid: b.paid, status: b.status, createdAt: b.createdAt, dueDate: b.dueDate),
      ];
      final stats = computePartyTxStats(
        bills: bills,
        standalone: [for (final pay in d.payments) (amount: pay.amount, billReference: pay.billReference)],
        opening: d.opening,
        stuck: d.stuck,
        creditLimit: d.creditLimit,
        knownBillIds: {for (final s in d.sales) s.invoice, for (final b in d.purchases) b.billNo},
      );

      final saleLabel = Loc.t('Sale', 'سیل');
      final purchaseLabel = Loc.t('Purchase', 'خریداری');
      final entries = <TxEntry>[
        for (final s in d.sales)
          TxEntry(
            createdAt: s.createdAt,
            isPayment: false,
            sale: s,
            searchText: '${_dateTimeFmt.format(DateTime.fromMillisecondsSinceEpoch(s.createdAt))} $saleLabel ${s.total}'
                .toLowerCase(),
          ),
        for (final b in d.purchases)
          TxEntry(
            createdAt: b.createdAt,
            isPayment: false,
            purchase: b,
            searchText:
                '${_dateTimeFmt.format(DateTime.fromMillisecondsSinceEpoch(b.createdAt))} $purchaseLabel ${b.total}'
                    .toLowerCase(),
          ),
        for (final pay in d.payments)
          TxEntry(
            createdAt: pay.createdAt,
            isPayment: true,
            payment: pay,
            searchText:
                '${_dateTimeFmt.format(DateTime.fromMillisecondsSinceEpoch(pay.createdAt))} ${_payLabel(pay)} ${pay.amount} ${pay.method} ${pay.note} ${pay.billReference}'
                    .toLowerCase(),
          ),
        // Amanat / Loan: sirf dikhane wali rows (balance mein pehle se hain, dobara nahi ginti).
        if (widget.isCustomer)
          for (final r in ledgerLogRows(d.loanKind, d.loanEntries, d.loanLog))
            TxEntry(
              createdAt: r.date,
              isPayment: false,
              loan: r,
              searchText: [
                if (r.date > 0) _dateTimeFmt.format(DateTime.fromMillisecondsSinceEpoch(r.date)),
                _loanLabel(r),
                r.amount.abs().toString(),
                if (r.note.isNotEmpty) r.note,
              ].join(' ').toLowerCase(),
            ),
      ]..sort((a, b) => b.createdAt.compareTo(a.createdAt));

      setState(() {
        _phone = d.phone;
        _stats = stats;
        _loanKind = d.loanKind;
        _loanOutstanding = widget.isCustomer ? signedReturnTotal(d.loanKind, d.loanEntries) : 0.0;
        _entries = entries;
        _loading = false;
      });
    } catch (e) {
      if (!mounted || seq != _loadSeq) return;
      setState(() => _loading = false);
      _toast(e.toString());
    }
  }

  // ---------------------------------------------------------------- actions

  /// ✏️ = POORA edit (naam, phone, credit limit, opening balance, stuck, rate type…) seedha yahin se.
  /// Pehle yeh sirf naam badalta tha; opening balance ke liye wapas list > card > Edit jana padta tha.
  Future<void> _editParty() async {
    try {
      final db = await AppDatabase.instance.database;
      final rows = await db.query(widget.isCustomer ? 'customers' : 'suppliers',
          where: 'id = ?', whereArgs: [widget.partyId], limit: 1);
      if (!mounted) return;
      if (rows.isEmpty) {
        _toast(Loc.t('Party not found', 'پارٹی نہیں ملی'));
        return;
      }
      final String newName;
      if (widget.isCustomer) {
        final c = Customer.fromMap(rows.first);
        if (!await showEditCustomerDialog(context, c)) return;
        newName = (await db.query('customers', columns: ['name'], where: 'id = ?', whereArgs: [widget.partyId]))
                .firstOrNull?['name'] as String? ??
            c.name;
      } else {
        final sp = Supplier.fromMap(rows.first);
        if (!await showEditSupplierDialog(context, sp)) return;
        newName = (await db.query('suppliers', columns: ['name'], where: 'id = ?', whereArgs: [widget.partyId]))
                .firstOrNull?['name'] as String? ??
            sp.name;
      }
      if (!mounted) return;
      setState(() => _name = newName);
      await _load(); // opening / limit / phone badla ho to card turant theek ho
    } catch (e) {
      _toast('Could not edit party: $e');
    }
  }

  /// Khata adjustment (bina cash): discount / credit note / supplier ki katoti / purana hisaab.
  Future<void> _adjust() async {
    if (!_requireAdmin()) return;
    final amountCtrl = TextEditingController();
    final noteCtrl = TextEditingController();
    var reduce = true;
    final c = widget.isCustomer;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text(Loc.t('Adjust balance (no cash)', 'بقایا ایڈجسٹ کریں (بغیر کیش)')),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(
                Loc.t('Only the party account changes — no cash / bank entry.',
                    'صرف پارٹی کا کھاتہ بدلے گا — کوئی کیش / بینک اندراج نہیں۔'),
                style: const TextStyle(fontSize: 12.5),
              ),
              const SizedBox(height: 10),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(reduce ? Icons.radio_button_checked : Icons.radio_button_unchecked),
                onTap: () => setD(() => reduce = true),
                title: Text(c
                    ? Loc.t('Reduce customer due (discount / credit note)', 'گاہک کا بقایا کم کریں (رعایت / کریڈٹ نوٹ)')
                    : Loc.t('Reduce what I owe supplier (claim / discount / credit note)',
                        'سپلائر کو دینا کم کریں (کلیم / رعایت / کریڈٹ نوٹ)')),
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(!reduce ? Icons.radio_button_checked : Icons.radio_button_unchecked),
                onTap: () => setD(() => reduce = false),
                title: Text(c
                    ? Loc.t('Increase customer due (old account / charge)', 'گاہک کا بقایا بڑھائیں (پرانا حساب / چارج)')
                    : Loc.t('Increase what I owe supplier (old account / charge)', 'سپلائر کو دینا بڑھائیں (پرانا حساب / چارج)')),
              ),
              const SizedBox(height: 6),
              TextField(
                controller: amountCtrl,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(labelText: Loc.t('Amount (Rs)', 'رقم (روپے)'), border: const OutlineInputBorder()),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: noteCtrl,
                decoration: InputDecoration(
                    labelText: Loc.t('Reason (e.g. expiry claim, discount)', 'وجہ (مثلاً ایکسپائری کلیم، رعایت)'),
                    border: const OutlineInputBorder()),
              ),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(Loc.t('Cancel', 'منسوخ'))),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(Loc.t('Save', 'محفوظ کریں'))),
          ],
        ),
      ),
    );
    final amount = double.tryParse(amountCtrl.text.trim()) ?? 0;
    final note = noteCtrl.text.trim();
    amountCtrl.dispose();
    noteCtrl.dispose();
    if (ok != true) return;
    if (!amount.isFinite || amount <= 0) {
      _toast(Loc.t('Enter an amount', 'رقم لکھیں'));
      return;
    }
    try {
      await PaymentRepository.instance.saveAdjustment(
        isCustomer: c,
        partyId: widget.partyId,
        amount: reduce ? amount : -amount,
        note: note.isEmpty ? Loc.t('Adjustment', 'ایڈجسٹمنٹ') : note,
      );
      _toast(Loc.t('Balance adjusted', 'بقایا ایڈجسٹ ہو گیا'));
      _load();
    } catch (e) {
      _toast('$e'.replaceFirst('Bad state: ', ''));
    }
  }

  Future<void> _payment({Payment? existing}) async {
    if (existing != null && !_requireAdmin()) return;
    if (existing != null && existing.method == adjustmentMethod) {
      _toast(Loc.t('An adjustment cannot be edited — delete it and add a new one.',
          'ایڈجسٹمنٹ میں ترمیم نہیں ہو سکتی — اسے حذف کر کے نئی بنائیں۔'));
      return;
    }
    final saved = await showPaymentDialog(context,
        isCustomer: widget.isCustomer,
        partyId: widget.partyId,
        partyName: _name,
        existing: existing,
        due: _stats != null ? (_stats!.closing > 0 ? _stats!.closing : 0) : widget.dueHint);
    if (saved) {
      _toast(existing != null
          ? Loc.t('Payment updated', 'ادائیگی اپ ڈیٹ ہو گئی')
          : Loc.t('Payment saved', 'ادائیگی محفوظ ہو گئی'));
      _load();
    }
  }

  Future<void> _deletePayment(Payment pay) async {
    if (!_requireAdmin()) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(Loc.t('Delete Payment', 'ادائیگی ڈیلیٹ کریں')),
        content: Text(Loc.t("Delete this ${_rs(pay.amount)} payment? The party's balance will be adjusted back.",
            'کیا یہ ${_rs(pay.amount)} کی ادائیگی حذف کی جائے؟ پارٹی کا بیلنس واپس ایڈجسٹ ہو جائے گا۔')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(Loc.t('Cancel', 'منسوخ کریں'))),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: Text(Loc.t('Delete', 'حذف کریں'))),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await PaymentRepository.instance.delete(payment: pay, isCustomer: widget.isCustomer);
      _toast(Loc.t('Payment deleted', 'ادائیگی حذف ہو گئی'));
      _load();
    } catch (e) {
      _toast(e.toString());
    }
  }

  /// WhatsApp (seedha party ke number par) ya koi bhi doosri app — slip ka text [text] ke saath.
  Future<void> _sendSlip(String text, {SlipPdfData? pdf}) async {
    final choice = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
            leading: const Icon(Icons.send, color: AppTone.whatsApp),
            title: Text(Loc.t('Send on WhatsApp', 'واٹس ایپ پر بھیجیں')),
            subtitle: Text(_phone.trim().isEmpty ? Loc.t('Number will be asked', 'نمبر پوچھا جائے گا') : _phone),
            onTap: () => Navigator.pop(ctx, 'wa'),
          ),
          ListTile(
            leading: const Icon(Icons.share),
            title: Text(Loc.t('Share in another app', 'کسی اور ایپ میں شیئر کریں')),
            onTap: () => Navigator.pop(ctx, 'share'),
          ),
          if (pdf != null)
            ListTile(
              leading: const Icon(Icons.picture_as_pdf, color: AppTone.pdf),
              title: Text(Loc.t('Share as PDF', 'پی ڈی ایف شیئر کریں')),
              onTap: () => Navigator.pop(ctx, 'pdf'),
            ),
        ]),
      ),
    );
    if (choice == null || !mounted) return;
    if (choice == 'wa') {
      await sendOnWhatsApp(context, phone: _phone, text: text);
      return;
    }
    if (choice == 'pdf' && pdf != null) {
      await shareSlip(context, pdf, fallbackText: text, whatsappPhone: _phone);
      return;
    }
    try {
      await Share.share(text);
    } catch (_) {
      // Share sheet na khule (jaise kuch iPad/desktop) to clipboard par wapas.
      await Clipboard.setData(ClipboardData(text: text));
      _toast(Loc.t('Copied — paste it in WhatsApp/SMS', 'کاپی ہو گیا — واٹس ایپ/ایس ایم ایس میں پیسٹ کریں'));
    }
  }

  Future<void> _copyReceipt(Payment pay) async {
    final shop = await loadShopHeader();
    final st = _stats;
    final text = buildPaymentSlipText(
      received: widget.isCustomer,
      shopName: shop.name,
      shopPhone: shop.phone,
      partyName: _name,
      amount: pay.amount,
      date: DateTime.fromMillisecondsSinceEpoch(pay.createdAt),
      method: pay.method,
      billRef: pay.billReference,
      note: pay.note,
      slipNo: pay.reference,
      balanceNow: st?.closing,
    );
    if (!mounted) return;
    await _sendSlip(
      text,
      pdf: paymentSlipData(
        received: widget.isCustomer,
        shopName: shop.name,
        shopPhone: shop.phone,
        partyName: _name,
        amount: pay.amount,
        date: DateTime.fromMillisecondsSinceEpoch(pay.createdAt),
        method: pay.method,
        billRef: pay.billReference,
        note: pay.note,
        slipNo: pay.reference,
        balanceNow: st?.closing,
      ),
    );
  }

  Future<void> _copyStatement() async {
    final st = _stats;
    if (st == null) return;
    final give = partyGive(st.closing);
    final sb = StringBuffer()
      ..writeln(_name)
      ..writeln(widget.isCustomer ? Loc.t('Customer Statement', 'کسٹمر سٹیٹمنٹ') : Loc.t('Supplier Statement', 'سپلائر سٹیٹمنٹ'))
      ..writeln('${Loc.t('Outstanding', 'بقایا')}: ${_rs(st.closing.abs())}'
          ' (${give ? Loc.t("You'll Give", 'آپ کو دینے ہیں') : Loc.t("You'll Get", 'آپ کو ملیں گے')})');
    if (widget.isCustomer && _loanKind.isNotEmpty && _loanOutstanding.abs() > 0.009) {
      sb.writeln('${_loanKind == 'amanat' ? Loc.t('Deposit Held', 'امانت جمع') : Loc.t('Loan Outstanding', 'قرض بقایا')}: ${_rs(_loanOutstanding.abs())}');
    }
    if (st.stuck != 0) {
      sb
        ..writeln('${Loc.t('Daily Payable', 'روزانہ واجب الادا')}: ${_rs(st.daily)}')
        ..writeln('${Loc.t('Stuck (Purana)', 'اسٹک (پرانا)')}: ${_rs(st.stuck)}');
    }
    sb.writeln('----------------------------');
    final oldestFirst = [..._entries]..sort((a, b) => a.createdAt.compareTo(b.createdAt));
    for (final e in oldestFirst) {
      sb.writeln(e.createdAt > 0
          ? '${_dateTimeFmt.format(DateTime.fromMillisecondsSinceEpoch(e.createdAt))}  \u2014  ${e.searchText}'
          : e.searchText);
    }
    final shop = await loadShopHeader();
    if (!mounted) return;
    final pdf = statementSlipData(
      isCustomer: widget.isCustomer,
      partyName: _name,
      closing: st.closing,
      youGive: give,
      shopName: shop.name,
      shopPhone: shop.phone,
      loanLabel: widget.isCustomer && _loanKind.isNotEmpty
          ? (_loanKind == 'amanat' ? 'Deposit Held' : 'Loan Outstanding')
          : '',
      loanOutstanding: _loanOutstanding,
      daily: st.daily,
      stuck: st.stuck,
      entries: [for (final e in _entries) SlipStatementEntry(e.createdAt, e.searchText)],
    );
    final asPdf = await showModalBottomSheet<bool>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
            leading: const Icon(Icons.share),
            title: Text(Loc.t('Share as text', 'ٹیکسٹ شیئر کریں')),
            onTap: () => Navigator.pop(ctx, false),
          ),
          ListTile(
            leading: const Icon(Icons.picture_as_pdf, color: AppTone.pdf),
            title: Text(Loc.t('Share as PDF', 'پی ڈی ایف شیئر کریں')),
            onTap: () => Navigator.pop(ctx, true),
          ),
        ]),
      ),
    );
    if (asPdf == null || !mounted) return;
    if (asPdf) {
      await shareSlip(context, pdf, fallbackText: sb.toString());
      return;
    }
    try {
      await Share.share(sb.toString());
    } catch (_) {
      // Share sheet na khule (jaise kuch iPad/desktop) to clipboard par wapas.
      await Clipboard.setData(ClipboardData(text: sb.toString()));
      _toast(Loc.t('Statement copied — paste it in WhatsApp/SMS', 'سٹیٹمنٹ کاپی ہو گئی — واٹس ایپ/ایس ایم ایس میں پیسٹ کریں'));
    }
  }

  /// closing > 0 customer = unhone dena hai; supplier closing > 0 = humein dena hai.
  bool partyGive(double closing) => widget.isCustomer ? closing < 0 : closing > 0;

  Future<void> _openBill(TxEntry e) async {
    await showDialog<void>(
      context: context,
      builder: (_) => _BilledItemsDialog(
        isSale: e.sale != null,
        reference: e.sale?.invoice ?? e.purchase!.billNo,
        accent: _accent,
      ),
    );
    _load(); // Kotlin: dialog band hone par list dobara.
  }

  // ------------------------------------------------------------------- build

  // Ultra premium brand (AppBrand): link / icon sunehre, "Add Sale" sona, "Take Payment" navy.
  static Color get _actionBlue => AppBrand.ink;
  static Color get _actionRed => AppBrand.primary;

  BoxDecoration _cardDeco(AppPalette p) => BoxDecoration(
        color: p.cardWhite,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: p.border),
      );

  String _rs2(double v) => 'Rs ${v.toStringAsFixed(2)}';

  String _shortDate(int ms) => DateFormat('dd MMM, yy').format(DateTime.fromMillisecondsSinceEpoch(ms));

  bool get _canAddBill => widget.isCustomer || Session.isAdmin;

  // ---- new actions -------------------------------------------------------

  Future<void> _editPhone() async {
    final ctrl = TextEditingController(text: _phone);
    final v = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(Loc.t('Phone number', 'فون نمبر')),
        content: TextField(
            controller: ctrl,
            autofocus: true,
            keyboardType: TextInputType.phone,
            decoration: InputDecoration(hintText: '03001234567', suffixIcon: ContactPickButton(phone: ctrl))),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(Loc.t('Cancel', 'منسوخ کریں'))),
          TextButton(onPressed: () => Navigator.pop(ctx, ctrl.text.trim()), child: Text(Loc.t('Save', 'محفوظ کریں'))),
        ],
      ),
    );
    if (v == null) return;
    try {
      final ok = await _repo.updatePhone(isCustomer: widget.isCustomer, partyId: widget.partyId, phone: v);
      if (!mounted) return;
      if (ok) {
        setState(() => _phone = v);
        _toast(Loc.t('Phone updated', 'فون نمبر اپ ڈیٹ ہو گیا'));
      } else {
        _toast(Loc.t('Party not found', 'پارٹی نہیں ملی'));
      }
    } catch (e) {
      _toast('$e');
    }
  }

  /// Customer ne paisa dena ho aur phone maujood ho to WhatsApp reminder.
  bool get _canRemind => widget.isCustomer && _phone.trim().isNotEmpty && (_stats?.closing ?? 0) > 0.009;

  Future<void> _sendReminder() async {
    final st = _stats;
    if (st == null) return;
    final digits = whatsAppDigits(_phone);
    final msg = 'Assalam o Alaikum $_name, aapka Rs ${st.closing.round()} abhi baaki hai. '
        'Barah-e-karam jald ada karein. Shukriya!';
    try {
      final ok = await launchUrl(Uri.parse('https://wa.me/$digits?text=${Uri.encodeComponent(msg)}'),
          mode: LaunchMode.externalApplication);
      if (!ok) throw Exception('launch failed');
    } catch (_) {
      _toast('WhatsApp nahi khul saka. Installed hai?');
    }
  }

  Future<void> _addBill() async {
    await Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => widget.isCustomer
            ? SaleScreen(initialCustomer: _name)
            : RoleGuard(allowed: const {'admin'}, child: PurchaseScreen(initialSupplier: _name))));
    if (mounted) _load();
  }

  Future<void> _printBill(TxEntry e) async {
    try {
      BillDoc? doc;
      if (e.sale != null) {
        final sale = e.sale!;
        final items = await SaleHistoryRepository.instance.itemsForInvoice(sale.invoice);
        doc = BillDoc(
          isPurchase: false,
          ref: sale.invoice,
          date: DateTime.fromMillisecondsSinceEpoch(sale.createdAt),
          partyName: _name,
          partyId: widget.partyId,
          partyPhone: _phone,
          items: [for (final i in items) BillItem(name: i.product, qty: i.qty, unit: i.unit, rate: i.unitPrice, amount: i.amount)],
          subtotal: sale.subtotal,
          discount: sale.discount,
          total: sale.total,
          paid: sale.paid,
          paymentMethod: sale.paymentMethod.isEmpty
              ? ''
              : sale.paymentMethod[0].toUpperCase() + sale.paymentMethod.substring(1),
        );
      } else if (e.purchase != null) {
        final pu = e.purchase!;
        final items = await PurchaseHistoryRepository.instance.itemsForBill(pu.billNo);
        final lines = await PurchaseHistoryRepository.instance.linesForBill(pu.billNo);
        doc = BillDoc(
          isPurchase: true,
          ref: pu.billNo,
          date: DateTime.fromMillisecondsSinceEpoch(pu.createdAt),
          partyName: _name,
          partyId: widget.partyId,
          partyPhone: _phone,
          items: [
            for (var i = 0; i < items.length; i++)
              BillItem(name: lines[i].name, qty: items[i].qty, unit: lines[i].unit, rate: items[i].unitCost, amount: items[i].amount),
          ],
          subtotal: pu.subtotal,
          discount: pu.discount,
          total: pu.total,
          paid: pu.paid,
        );
      }
      if (doc == null || !mounted) return;
      await BillPreviewScreen.open(context, doc);
    } catch (err) {
      _toast('$err');
    }
  }

  /// Sale ki poori slip share karo (Bill Preview jaisi). Kamyab na ho to false => purani chhoti slip.
  Future<bool> _shareSaleSlip(TxEntry e, ShopHeader shop) async {
    try {
      final sale = e.sale!;
      final items = await SaleHistoryRepository.instance.itemsForInvoice(sale.invoice);
      final date = DateTime.fromMillisecondsSinceEpoch(sale.createdAt);
      final footer = ((await UserRepository.instance.getSetting('receipt_footer')) ?? '').trim();
      var doc = BillDoc(
        isPurchase: false,
        ref: sale.invoice,
        date: date,
        shopName: shop.name,
        shopPhone: shop.phone,
        receiptFooter: footer,
        partyName: _name,
        partyId: widget.partyId,
        partyPhone: _phone,
        items: [for (final i in items) BillItem(name: i.product, qty: i.qty, unit: i.unit, rate: i.unitPrice, amount: i.amount)],
        subtotal: sale.subtotal,
        discount: sale.discount,
        total: sale.total,
        paid: sale.paid,
        paymentMethod: sale.paymentMethod.isEmpty
            ? ''
            : sale.paymentMethod[0].toUpperCase() + sale.paymentMethod.substring(1),
      );
      final laterLines = await LaterGoodsRepository.instance.billLines(sale.invoice);
      doc = doc.copyWith(later: [
        for (final l in laterLines)
          if (l.laterQty > 0) BillLater(name: l.name, qty: l.laterQty, unit: l.unit),
      ]);
      final before = await PartyRepository.instance
          .balanceBeforeBill(isCustomer: true, partyId: widget.partyId, billRef: sale.invoice, billDate: date);
      final net = before + doc.balance;
      if (!mounted) return true;
      await _sendSlip(
        whatsAppMono(doc.toText(netBalance: net)),
        pdf: billDocSlipData(doc, netBalance: net),
      );
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<void> _shareBill(TxEntry e) async {
    final isSale = e.sale != null;
    final ref = e.sale?.invoice ?? e.purchase?.billNo ?? '';
    final paid = e.sale?.paid ?? e.purchase?.paid ?? 0.0;
    final due = e.status == 'returned' ? 0.0 : (e.amount - paid).clamp(0, double.infinity).toDouble();
    final shop = await loadShopHeader();
    // Customer ki sale: Bill Preview jaisi poori slip (items, Prev / Net Balance, shukriya).
    if (isSale && widget.isCustomer && e.status != 'returned') {
      if (await _shareSaleSlip(e, shop)) return;
    }
    final text = slipHeaderBlock(shopName: shop.name, shopPhone: shop.phone) +
        [
      _name,
      '${isSale ? Loc.t('Sale', 'سیل') : Loc.t('Purchase', 'خریداری')} $ref',
      '${Loc.t('Date', 'تاریخ')}: ${_dateFmt.format(DateTime.fromMillisecondsSinceEpoch(e.createdAt))}',
      '${Loc.t('Total', 'کل')}: ${_rs2(e.amount)}',
      '${Loc.t('Balance', 'بقایا')}: ${_rs2(due)}',
    ].join('\n');
    if (!mounted) return;
    await _sendSlip(
      text,
      pdf: purchaseSlipData(
        title: isSale ? 'SALE BILL' : 'PURCHASE BILL',
        supplier: _name,
        billNo: ref,
        total: e.amount,
        balance: due,
        date: DateTime.fromMillisecondsSinceEpoch(e.createdAt),
        shopName: shop.name,
        shopPhone: shop.phone,
      ),
    );
  }

  void _showPlusMenu() {
    final p = _p;
    Widget item(IconData icon, String label, VoidCallback onTap) => ListTile(
          leading: Icon(icon, color: p.textDark),
          title: Text(label, style: TextStyle(color: p.textDark, fontWeight: FontWeight.w600)),
          onTap: () {
            Navigator.pop(context);
            onTap();
          },
        );
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: p.cardWhite,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
      builder: (_) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const SizedBox(height: 8),
          if (_canAddBill)
            item(Icons.add_shopping_cart, widget.isCustomer ? Loc.t('Add Sale', 'سیل شامل کریں') : Loc.t('Add Purchase', 'خریداری شامل کریں'), _addBill),
          item(Icons.account_balance_wallet_outlined,
              widget.isCustomer ? Loc.t('Take Payment', 'ادائیگی وصول کریں') : Loc.t('Make Payment', 'ادائیگی کریں'), () => _payment()),
          if (Session.isAdmin)
            item(Icons.tune, Loc.t('Adjust balance (no cash)', 'بقایا ایڈجسٹ کریں (بغیر کیش)'), _adjust),
          item(Icons.description_outlined, Loc.t('Send Statement', 'سٹیٹمنٹ بھیجیں'), _copyStatement),
          const SizedBox(height: 8),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = _p;
    if (_blocked) {
      return Scaffold(
        backgroundColor: p.bg,
        appBar: AppBar(backgroundColor: p.navy, foregroundColor: Colors.white),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(28),
            child: Text(
              Loc.t('Only Admin/Manager can access this screen', 'صرف ایڈمن/منیجر اس اسکرین کو استعمال کر سکتا ہے'),
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 16, color: p.textDark),
            ),
          ),
        ),
      );
    }

    final visible = filterTxEntries(_entries, _filter, _searchCtrl.text);
    return Scaffold(
      backgroundColor: p.bg,
      appBar: AppBar(
        backgroundColor: p.cardWhite,
        foregroundColor: p.textDark,
        elevation: 0,
        scrolledUnderElevation: 1,
        title: Text(Loc.t('Party Details', 'پارٹی کی تفصیل'), style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 21)),
        actions: [
          IconButton(tooltip: Loc.t('Edit', 'ترمیم'), icon: const Icon(Icons.edit_outlined), onPressed: _editParty),
          PopupMenuButton<String>(
            onSelected: (v) {
              if (v == 'statement') _copyStatement();
              if (v == 'phone') _editPhone();
              if (v == 'history') {
                Navigator.of(context).push(MaterialPageRoute(
                    builder: (_) =>
                        BalanceHistoryScreen(isCustomer: widget.isCustomer, partyId: widget.partyId, partyName: _name)));
              }
            },
            itemBuilder: (_) => [
              PopupMenuItem(value: 'statement', child: Text(Loc.t('Send Statement', 'سٹیٹمنٹ بھیجیں'))),
              PopupMenuItem(value: 'phone', child: Text(Loc.t('Edit Phone', 'فون نمبر بدلیں'))),
              PopupMenuItem(value: 'history', child: Text(Loc.t('Balance history', 'بیلنس ہسٹری'))),
            ],
          ),
        ],
      ),
      floatingActionButtonLocation: FloatingActionButtonLocation.centerFloat,
      floatingActionButton: _loading ? null : _bottomActions(p),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(14, 14, 14, 110),
                children: [
                  _headerCard(p),
                  const SizedBox(height: 10),
                  TipBanner(
                    id: 'khata',
                    text: Loc.t(
                        '"Take Payment" = money received, "Add Sale" = new bill. Tap a bill for items / print / share. '
                            '⋮ > "Balance history" shows every change.',
                        '"Take Payment" = وصولی، "Add Sale" = نیا بل۔ بل پر ٹیپ کریں: آئٹمز / پرنٹ / شیئر۔ '
                            '⋮ > "Balance history" میں ہر تبدیلی۔'),
                  ),
                  // Baqi maal: is customer ka bill par likha lekin abhi na diya maal — bhoolna nahi.
                  if (_laterCount > 0) ...[
                    const SizedBox(height: 10),
                    Material(
                      color: widget.isCustomer ? p.flatAmberBg : AppTone.info.bg,
                      borderRadius: BorderRadius.circular(16),
                      child: ListTile(
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                        leading: Icon(widget.isCustomer ? Icons.inventory_2_outlined : Icons.local_shipping_outlined,
                            color: widget.isCustomer ? p.flatAmberFg : AppTone.info.fg),
                        title: Text(
                          widget.isCustomer
                              ? Loc.t('Goods to give: $_laterCount item(s)', 'باقی مال دینا ہے: $_laterCount آئٹم')
                              : Loc.t('Goods to receive: $_laterCount item(s)', 'مال آنا باقی: $_laterCount آئٹم'),
                          style: TextStyle(
                              fontWeight: FontWeight.w800, color: widget.isCustomer ? p.flatAmberFg : AppTone.info.fg),
                        ),
                        subtitle: Text(
                            widget.isCustomer
                                ? Loc.t('On the bill, not given yet', 'بل پر ہے، ابھی نہیں دیا')
                                : Loc.t('On the bill, not received yet', 'بل پر ہے، ابھی نہیں ملا'),
                            style: TextStyle(color: widget.isCustomer ? p.flatAmberFg : AppTone.info.fg)),
                        trailing: Icon(Icons.chevron_right, color: widget.isCustomer ? p.flatAmberFg : AppTone.info.fg),
                        onTap: () async {
                          await Navigator.of(context).push(MaterialPageRoute(
                              builder: (_) => widget.isCustomer
                                  ? LaterGoodsScreen(customerId: widget.partyId, customerName: _name)
                                  : PurchaseLaterScreen(supplierId: widget.partyId, supplierName: _name)));
                          _load();
                        },
                      ),
                    ),
                  ],
                  if (_hasForWhom) ...[
                    const SizedBox(height: 10),
                    Material(
                      color: p.cardWhite,
                      borderRadius: BorderRadius.circular(16),
                      child: ListTile(
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: p.border)),
                        leading: Icon(Icons.groups_outlined, color: p.navyInk),
                        title: Text(Loc.t('Account by name', 'نام وار حساب'), style: const TextStyle(fontWeight: FontWeight.w800)),
                        subtitle: Text(Loc.t('Whose goods, who paid, who is left', 'کس کا مال، کس نے دیا، کون باقی')),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () async {
                          await Navigator.of(context).push(MaterialPageRoute(
                              builder: (_) => ForWhomScreen(customerId: widget.partyId, customerName: _name, phone: _phone)));
                          _load();
                        },
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  if (_stats != null) ...[
                    _summaryCard(p, _stats!),
                  ],
                  const SizedBox(height: 2),
                  _searchBox(p),
                  const SizedBox(height: 10),
                  _chips(p),
                  const SizedBox(height: 12),
                  if (visible.isEmpty)
                    _placeholder(
                      p,
                      _entries.isEmpty
                          ? Loc.t('No transactions yet', 'ابھی تک کوئی لین دین نہیں ہے')
                          : Loc.t('No matching transactions', 'کوئی مماثل لین دین نہیں'),
                    )
                  else
                    for (final e in visible) _txCard(p, e),
                ],
              ),
            ),
    );
  }

}

