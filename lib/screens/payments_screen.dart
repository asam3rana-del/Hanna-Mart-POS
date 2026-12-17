import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../db/customer_repository.dart';
import '../db/party_repository.dart';
import '../db/for_whom_repository.dart';
import '../db/payment_repository.dart';
import '../db/supplier_repository.dart';
import '../models/misc_entities.dart';
import '../services/session.dart';
import '../services/whatsapp_sender.dart';
import '../utils/loc.dart';
import '../theme/theme_manager.dart';
import '../utils/money_format.dart';
import '../widgets/app_ui.dart';
import '../services/error_log.dart';

/// Home-screen "Payments" tile (Kotlin: PartyDashboardActivity quickPayment +
/// PartyTransactionActivity.showPaymentDialog + PaymentsReportActivity).
///
/// Tab 1 "Record"  — all roles: pick Received (customer) / Made (supplier),
///                   search a party, tap it, fill the payment dialog.
/// Tab 2 "History" — admin/manager only (Kotlin PaymentsReportActivity):
///                   period totals + list. Edit/Delete are admin only.
class PaymentsScreen extends StatefulWidget {
  const PaymentsScreen({super.key});

  @override
  State<PaymentsScreen> createState() => _PaymentsScreenState();
}

class _PaymentsScreenState extends State<PaymentsScreen> {
  // Bumped after every save/edit/delete so the History tab reloads.
  final _reload = ValueNotifier<int>(0);

  @override
  void dispose() {
    _reload.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final showHistory = Session.isAdminOrManager;
    final tabs = <Tab>[
      Tab(text: Loc.t('Record', 'درج کریں')),
      if (showHistory) Tab(text: Loc.t('History', 'ہسٹری')),
    ];
    return DefaultTabController(
      length: tabs.length,
      child: Scaffold(
        backgroundColor: ThemeManager.palette.bg,
        appBar: AppBar(
          backgroundColor: ThemeManager.palette.navy,
          foregroundColor: Colors.white,
          title: Text(Loc.t('Payments', 'ادائیگیاں')),
          bottom: showHistory
              ? TabBar(
                  indicatorColor: ThemeManager.palette.teal,
                  labelColor: Colors.white,
                  unselectedLabelColor: ThemeManager.palette.headerSubtitleColor,
                  tabs: tabs,
                )
              : null,
        ),
        body: TabBarView(
          children: [
            _RecordTab(onChanged: () => _reload.value++),
            if (showHistory) _HistoryTab(reload: _reload),
          ],
        ),
      ),
    );
  }
}

String _rs(num v) => rsText(v);

// ---------------------------------------------------------------------------
// Payment dialog (Receive / Make / Edit)
// ---------------------------------------------------------------------------

/// Returns true if a payment was saved/updated.
/// Pichli dafa chuna hua ذریعہ (cash/bank) — naya payment usi par shuru hota hai (app chalte tak yaad).
String _lastPaymentMethod = 'cash';

/// [due]: party ka abhi ka baqaya (customer se lena / supplier ko dena). > 0 ho to amount ke neeche
/// "Full due" ka button aata hai jo poora baqaya ek tap mein bhar deta hai.
Future<bool> showPaymentDialog(
  BuildContext context, {
  required bool isCustomer,
  required int partyId,
  required String partyName,
  Payment? existing,
  double due = 0,
  String initialForWhom = '',
}) async {
  final bills = await PaymentRepository.instance.billOptions(
      isCustomer: isCustomer, partyId: partyId, alsoInclude: existing?.billReference ?? '');
  // "Kis ke liye": customer (cook / caterer) ne kis party ki raqam di — usi naam ke baqi bills par (purane pehle).
  var forWhomRows = const <ForWhomRow>[];
  if (isCustomer && existing == null) {
    try {
      forWhomRows = (await ForWhomRepository.instance.forCustomer(partyId)).where((r) => !r.clear).toList();
    } catch (e, st) {
      ErrorLog.note('payment.forWhom', e, st);
    }
  }
  if (!context.mounted) return false;
  var receiptFor = ''; // naam-war wasooli save hui => raseed ke liye
  var receiptAmt = 0.0;
  var forWhom = forWhomRows.any((r) => forWhomKey(r.name) == forWhomKey(initialForWhom))
      ? forWhomRows.firstWhere((r) => forWhomKey(r.name) == forWhomKey(initialForWhom)).name
      : '';

  final amountCtrl = TextEditingController(
    text: existing == null
        ? ''
        : (existing.amount == existing.amount.roundToDouble()
            ? existing.amount.toStringAsFixed(0)
            : existing.amount.toString()),
  );
  final noteCtrl = TextEditingController(text: existing?.note ?? '');
  var date = existing != null ? DateTime.fromMillisecondsSinceEpoch(existing.createdAt) : DateTime.now();
  var method = existing != null ? ((existing.method.toLowerCase() == 'bank') ? 'bank' : 'cash') : _lastPaymentMethod;
  String billRef = existing != null && bills.any((b) => b.ref == existing.billReference) ? existing.billReference : '';
  String? error;
  var saving = false; // double-tap par do payments / do cash rows na banen
  // Split: ek payment cash + bank mein (sirf naya payment; edit mein ek hi method).
  var split = false;
  final splitCashCtrl = TextEditingController();
  final splitBankCtrl = TextEditingController();

  final saved = await showDialog<bool>(
    context: context,
    builder: (ctx) => StatefulBuilder(builder: (ctx, setS) {
      final title = existing != null
          ? Loc.t('Edit Payment', 'ادائیگی میں ترمیم')
          : isCustomer
              ? Loc.t('Receive Payment', 'ادائیگی وصول کریں')
              : Loc.t('Make Payment', 'ادائیگی کریں');
      double splitVal(TextEditingController c) => double.tryParse(c.text.trim()) ?? 0;
      Future<void> submit() async {
              final amt = split ? splitVal(splitCashCtrl) + splitVal(splitBankCtrl) : double.tryParse(amountCtrl.text.trim());
              if (amt == null || !amt.isFinite || amt <= 0 || (split && (splitVal(splitCashCtrl) < 0 || splitVal(splitBankCtrl) < 0))) {
                setS(() => error = Loc.t('Enter a valid amount', 'صحیح رقم لکھیں'));
                return;
              }
              // Keep the picked day, but use the current time-of-day so several
              // payments on one day keep their order.
              final now = DateTime.now();
              final when = DateTime(date.year, date.month, date.day, now.hour, now.minute, now.second)
                  .millisecondsSinceEpoch;
              final note = noteCtrl.text.trim();
              setS(() { saving = true; error = null; });
              try {
                if (existing != null) {
                  await PaymentRepository.instance.update(
                    original: existing,
                    isCustomer: isCustomer,
                    partyName: partyName,
                    newAmount: amt,
                    newMethod: method,
                    newNote: note,
                    newDateMillis: when,
                    newBillRef: billRef,
                  );
                } else if (forWhom.isNotEmpty && !split) {
                  final row = forWhomRows.firstWhere((r) => r.name == forWhom);
                  final (shares, left) = allocateToBills(row.bills, amt);
                  await PaymentRepository.instance.saveAllocated(
                    isCustomer: true,
                    partyId: partyId,
                    partyName: partyName,
                    shares: shares,
                    generalAmount: left,
                    method: method,
                    note: note.isEmpty ? '${Loc.t('For', 'برائے')}: $forWhom' : '$note · ${Loc.t('For', 'برائے')}: $forWhom',
                    dateMillis: when,
                  );
                  receiptFor = forWhom;
                  receiptAmt = amt;
                } else if (split) {
                  await PaymentRepository.instance.saveSplit(
                    isCustomer: isCustomer,
                    partyId: partyId,
                    partyName: partyName,
                    parts: [
                      if (splitVal(splitCashCtrl) > 0) ('cash', splitVal(splitCashCtrl)),
                      if (splitVal(splitBankCtrl) > 0) ('bank', splitVal(splitBankCtrl)),
                    ],
                    note: note,
                    dateMillis: when,
                    billRef: billRef,
                  );
                } else {
                  await PaymentRepository.instance.save(
                    isCustomer: isCustomer,
                    partyId: partyId,
                    partyName: partyName,
                    amount: amt,
                    method: method,
                    note: note,
                    dateMillis: when,
                    billRef: billRef,
                  );
                }
                if (existing == null && !split) _lastPaymentMethod = method;
                if (ctx.mounted) Navigator.pop(ctx, true);
              } catch (e) {
                if (ctx.mounted) {
                  setS(() {
                    saving = false;
                    error = e is StateError || e is ArgumentError ? e.toString() : Loc.t('Could not save: $e', 'محفوظ نہیں ہو سکا: $e');
                  });
                }
              }
                  }
      return AlertDialog(
        title: Text(title),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(partyName, style: TextStyle(fontWeight: FontWeight.bold, color: ThemeManager.palette.textDark)),
            const SizedBox(height: 10),
            if (split) ...[
              TextField(
                controller: splitCashCtrl,
                autofocus: true,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                onChanged: (_) => setS(() => error = null),
                decoration: InputDecoration(labelText: Loc.t('Cash amount', 'کیش رقم')),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: splitBankCtrl,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                onChanged: (_) => setS(() => error = null),
                decoration: InputDecoration(labelText: Loc.t('Bank amount', 'بینک رقم'), errorText: error),
              ),
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  '${Loc.t('Total', 'کل')}: Rs ${(splitVal(splitCashCtrl) + splitVal(splitBankCtrl)).toStringAsFixed(2)}',
                  style: TextStyle(fontWeight: FontWeight.bold, color: ThemeManager.palette.textDark),
                ),
              ),
            ] else
            TextField(
              controller: amountCtrl,
              autofocus: true,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              textInputAction: TextInputAction.done,
              onSubmitted: (_) {
                if (!saving) submit(); // Enter = save
              },
              decoration: InputDecoration(labelText: Loc.t('Amount', 'رقم'), errorText: error),
            ),
            if (existing == null && !split && due > 0.009)
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: ActionChip(
                    avatar: const Icon(Icons.done_all, size: 16),
                    label: Text('${Loc.t('Full due', 'پورا بقایا')}  Rs ${due == due.roundToDouble() ? due.toStringAsFixed(0) : due.toStringAsFixed(2)}'),
                    onPressed: () => setS(() {
                      amountCtrl.text = due == due.roundToDouble() ? due.toStringAsFixed(0) : due.toStringAsFixed(2);
                      amountCtrl.selection = TextSelection.collapsed(offset: amountCtrl.text.length);
                      error = null;
                    }),
                  ),
                ),
              ),
            const SizedBox(height: 8),
            InkWell(
              onTap: () async {
                final picked = await showDatePicker(
                  context: ctx,
                  initialDate: date,
                  firstDate: DateTime(2000),
                  lastDate: DateTime.now(), // a payment can't be in the future
                );
                if (picked != null) setS(() => date = picked);
              },
              child: InputDecorator(
                decoration: InputDecoration(labelText: Loc.t('Date', 'تاریخ'), prefixIcon: const Icon(Icons.calendar_today, size: 18)),
                child: Text(DateFormat('dd MMM yyyy').format(date)),
              ),
            ),
            if (existing == null)
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton.icon(
                  icon: Icon(split ? Icons.close : Icons.call_split, size: 18),
                  label: Text(split ? Loc.t('Single payment', 'ایک ہی ادائیگی') : Loc.t('+ Split Payment (Cash + Bank)', '+ اسپلٹ ادائیگی (کیش + بینک)')),
                  onPressed: () => setS(() {
                    if (!split) {
                      // Maujooda amount aur ذریعہ se split fields pehle se bhar do.
                      final cur = amountCtrl.text.trim();
                      splitCashCtrl.text = method == 'cash' ? cur : '';
                      splitBankCtrl.text = method == 'bank' ? cur : '';
                    } else {
                      final sum = splitVal(splitCashCtrl) + splitVal(splitBankCtrl);
                      amountCtrl.text = sum > 0 ? (sum == sum.roundToDouble() ? sum.toStringAsFixed(0) : sum.toStringAsFixed(2)) : '';
                    }
                    split = !split;
                    error = null;
                  }),
                ),
              ),
            if (!split) ...[
            const SizedBox(height: 8),
            DropdownButtonFormField<String>(
              value: method,
              decoration: InputDecoration(labelText: Loc.t('Method', 'ذریعہ')),
              items: [
                DropdownMenuItem(value: 'cash', child: Text(Loc.t('cash', 'کیش'))),
                DropdownMenuItem(value: 'bank', child: Text(Loc.t('bank', 'بینک'))),
              ],
              onChanged: (v) => setS(() => method = v ?? 'cash'),
            ),
            ],
            if (forWhomRows.isNotEmpty && !split) ...[
              const SizedBox(height: 8),
              DropdownButtonFormField<String>(
                value: forWhom,
                isExpanded: true,
                decoration: InputDecoration(labelText: Loc.t('Paid for whom?', 'کس کی طرف سے / کس کے لیے؟')),
                items: [
                  DropdownMenuItem(value: '', child: Text(Loc.t('General (oldest dues first)', 'عام (پرانا بقایا پہلے)'))),
                  for (final r in forWhomRows)
                    DropdownMenuItem(
                      value: r.name,
                      child: Text('${r.name} — ${Loc.t('due', 'باقی')} Rs ${r.due.round()}', overflow: TextOverflow.ellipsis),
                    ),
                ],
                onChanged: (v) => setS(() {
                  forWhom = v ?? '';
                  if (forWhom.isNotEmpty) billRef = '';
                }),
              ),
              if (forWhom.isNotEmpty)
                Builder(builder: (_) {
                  final r = forWhomRows.firstWhere((x) => x.name == forWhom);
                  return Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Row(children: [
                      Expanded(
                        child: Text(
                          Loc.t('Goes to $forWhom\'s bills (oldest first). Extra = general.',
                              'رقم $forWhom کے بلوں پر (پرانا پہلے)۔ زائد = عام۔'),
                          style: TextStyle(fontSize: 11.5, color: ThemeManager.palette.textMuted),
                        ),
                      ),
                      TextButton(
                        onPressed: () => setS(() => amountCtrl.text = r.due.round().toString()),
                        child: Text('Rs ${r.due.round()}'),
                      ),
                    ]),
                  );
                }),
            ],
            if (forWhom.isEmpty || split) ...[
            const SizedBox(height: 8),
            DropdownButtonFormField<String>(
              value: billRef,
              isExpanded: true,
              decoration: InputDecoration(labelText: Loc.t('Link to a bill', 'بل سے جوڑیں')),
              items: [
                DropdownMenuItem(value: '', child: Text(Loc.t('General (not linked to a bill)', 'عام (کسی بل سے منسلک نہیں)'))),
                for (final b in bills) DropdownMenuItem(value: b.ref, child: Text(b.label, overflow: TextOverflow.ellipsis)),
              ],
              onChanged: (v) => setS(() => billRef = v ?? ''),
            ),
            ],
            const SizedBox(height: 8),
            TextField(controller: noteCtrl, decoration: InputDecoration(labelText: Loc.t('Note (optional)', 'نوٹ (اختیاری)'))),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(Loc.t('Cancel', 'منسوخ کریں'))),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppBrand.primary),
            onPressed: saving ? null : submit,
            child: Text(Loc.t('Save', 'محفوظ کریں')),
          ),
        ],
      );
    }),
  );

  // controllers jaan boojh kar dispose nahi: dialog band hone ki animation abhi unhein use kar rahi hoti hai
  // ("used after being disposed" crash — login_screen jaisa); GC khud saaf kar deta hai.
  // Naam-war wasooli: cook ko raseed (kis naam ki kitni mili, ab kitna baqi) — poochh kar WhatsApp.
  if (saved == true && receiptFor.isNotEmpty && context.mounted) {
    await _offerForWhomReceipt(context, partyId: partyId, partyName: partyName, name: receiptFor, amount: receiptAmt);
  }
  if (saved == true && context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(existing != null
          ? Loc.t('Payment updated', 'ادائیگی اپ ڈیٹ ہو گئی')
          : Loc.t('Payment saved', 'ادائیگی محفوظ ہو گئی')),
    ));
  }
  return saved == true;
}

Future<void> _offerForWhomReceipt(
  BuildContext context, {
  required int partyId,
  required String partyName,
  required String name,
  required double amount,
}) async {
  try {
    final rows = await ForWhomRepository.instance.forCustomer(partyId);
    final shop = await loadShopHeader();
    final c = (await CustomerRepository.instance.listAll()).where((x) => x.id == partyId).firstOrNull;
    final text = forWhomReceiptText(customer: partyName, name: name, received: amount, rowsAfter: rows, shop: shop.name);
    if (!context.mounted) return;
    final send = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(Loc.t('Send receipt?', 'رسید بھیجیں؟')),
        content: SingleChildScrollView(child: Text(text, style: const TextStyle(fontSize: 12.5))),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(Loc.t('Skip', 'رہنے دیں'))),
          FilledButton.icon(
            onPressed: () => Navigator.pop(ctx, true),
            icon: const Icon(Icons.send_rounded, size: 18),
            label: Text(Loc.t('WhatsApp', 'واٹس ایپ')),
          ),
        ],
      ),
    );
    if (send != true || !context.mounted) return;
    await sendOnWhatsApp(context, phone: c?.phone ?? '', text: text);
  } catch (_) {}
}

// ---------------------------------------------------------------------------
// Tab 1: Record
// ---------------------------------------------------------------------------

class _PartyItem {
  final int id;
  final String name, phone;
  final double balance;
  const _PartyItem(this.id, this.name, this.phone, this.balance);
}

class _RecordTab extends StatefulWidget {
  final VoidCallback onChanged;
  const _RecordTab({required this.onChanged});

  @override
  State<_RecordTab> createState() => _RecordTabState();
}

class _RecordTabState extends State<_RecordTab> {
  bool _isCustomer = true; // Received (customer) / Made (supplier)
  String _q = '';
  _Show _show = _Show.due; // pehle sirf jin ka hisaab baqi hai

  // Balance LIVE ledger se (bills + payments), stored field se nahi — sync ke baad stored
  // balance drift kar sakta hai (Phase 6 screens bhi yahi karti hain). Opening/stuck shamil.
  // async* streams sirf EK dafa listen ho sakti hain: toggle par nayi stream banti hai (pehle dobara
  // listen par "Stream has already been listened to" aata tha).
  late Stream<List<_PartyItem>> _items = _liveCustomers();

  Stream<List<_PartyItem>> _liveCustomers() async* {
    await for (final list in CustomerRepository.instance.watchAll()) {
      final live = await PartyRepository.instance.liveCustomerBalances();
      yield [
        for (final c in list)
          _PartyItem(c.id!, c.name, c.phone,
              partyClosing(opening: c.openingBalance, running: live[c.id] ?? 0.0, stuck: c.stuckBalance)),
      ];
    }
  }

  Stream<List<_PartyItem>> _liveSuppliers() async* {
    await for (final list in SupplierRepository.instance.watchAll()) {
      final live = await PartyRepository.instance.liveSupplierBalances();
      yield [
        for (final s in list)
          _PartyItem(s.id!, s.name, s.phone, partyClosing(opening: s.openingBalance, running: live[s.id] ?? 0.0)),
      ];
    }
  }

  @override
  Widget build(BuildContext context) {
    final accent = _isCustomer ? ThemeManager.palette.teal : ThemeManager.palette.orange;
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
        child: Column(children: [
          SizedBox(
            width: double.infinity,
            child: SegmentedButton<bool>(
              showSelectedIcon: false,
              segments: [
                ButtonSegment(value: true, label: Text(Loc.t('Payment Received', 'ادائیگی وصول ہوئی')), icon: const Icon(Icons.south_west, size: 16)),
                ButtonSegment(value: false, label: Text(Loc.t('Payment Made', 'ادائیگی ہوئی')), icon: const Icon(Icons.north_east, size: 16)),
              ],
              selected: {_isCustomer},
              onSelectionChanged: (s) => setState(() {
                _isCustomer = s.first;
                _items = _isCustomer ? _liveCustomers() : _liveSuppliers();
                _q = '';
                _show = _Show.due;
              }),
            ),
          ),
          const SizedBox(height: 4),
          Align(
            alignment: Alignment.centerLeft,
            child: Text(
              _isCustomer ? Loc.t('From a customer', 'کسٹمر سے') : Loc.t('To a supplier', 'سپلائر کو'),
              style: TextStyle(fontSize: 12.5, color: ThemeManager.palette.textMuted),
            ),
          ),
          const SizedBox(height: 8),
          TextField(
            onChanged: (v) => setState(() => _q = v),
            decoration: InputDecoration(
              prefixIcon: const Icon(Icons.search),
              hintText: Loc.t('Search party by name or phone', 'نام یا فون سے تلاش کریں'),
              filled: true,
              fillColor: ThemeManager.palette.fieldFill,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: ThemeManager.palette.border)),
              isDense: true,
            ),
          ),
        ]),
      ),
      Expanded(
        child: StreamBuilder<List<_PartyItem>>(
          // Stream ek hi baar banti hai (customer/supplier badalne par), har build par nahi.
          stream: _items,
          builder: (_, snap) => _list(snap.data ?? const [], accent, loading: !snap.hasData),
        ),
      ),
    ]);
  }

  Widget _list(List<_PartyItem> all, Color accent, {required bool loading}) {
    if (loading) return const Center(child: CircularProgressIndicator());
    final q = _q.trim().toLowerCase();
    final dueList = sortPartiesByDue([for (final p in all) if (p.balance > 0.009) (p, p.balance, p.name)]);
    final advList = sortPartiesByDue([for (final p in all) if (p.balance < -0.009) (p, -p.balance, p.name)]);
    final clearList = sortPartiesByDue([for (final p in all) if (p.balance.abs() <= 0.009) (p, 0.0, p.name)]);
    final dueTotal = dueList.fold<double>(0, (a, p) => a + p.balance);
    // Tarteeb: baqaya (bara pehle) → advance → saaf. Talash poori list mein (filter se bahar wala bhi mil jaye).
    final ordered = q.isNotEmpty
        ? [...dueList, ...advList, ...clearList]
        : switch (_show) {
            _Show.due => dueList,
            _Show.advance => advList,
            _Show.all => [...dueList, ...advList, ...clearList],
          };
    final items = ordered.where((p) => q.isEmpty || '${p.name} ${p.phone}'.toLowerCase().contains(q)).toList();
    final pal = ThemeManager.palette;
    Widget chip(_Show v, String label, Color c) {
      final sel = _show == v && q.isEmpty;
      return Padding(
        padding: const EdgeInsets.only(right: 6),
        child: ChoiceChip(
          label: Text(label, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold, color: sel ? Colors.white : c)),
          selected: sel,
          selectedColor: c,
          showCheckmark: false,
          onSelected: (_) => setState(() => _show = v),
        ),
      );
    }

    final header = Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (dueList.isNotEmpty)
          Text(
            _isCustomer
                ? Loc.t('To collect: ${_rs(dueTotal)} from ${dueList.length}', 'لینا ہے: ${_rs(dueTotal)} — ${dueList.length} سے')
                : Loc.t('To pay: ${_rs(dueTotal)} to ${dueList.length}', 'دینا ہے: ${_rs(dueTotal)} — ${dueList.length} کو'),
            style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold, color: pal.redDark),
          ),
        const SizedBox(height: 4),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(children: [
            chip(_Show.due, '${_isCustomer ? Loc.t('Owe us', 'لینا ہے') : Loc.t('We owe', 'دینا ہے')} (${dueList.length})', pal.redDark),
            if (advList.isNotEmpty) chip(_Show.advance, '${Loc.t('Advance', 'ایڈوانس')} (${advList.length})', pal.teal),
            chip(_Show.all, '${Loc.t('All', 'سب')} (${all.length})', pal.textMuted),
          ]),
        ),
      ]),
    );
    if (items.isEmpty) {
      return Column(children: [
        header,
        Expanded(
          child: Center(
            child: Text(
              all.isEmpty
                  ? (_isCustomer ? Loc.t('No customers yet', 'ابھی کوئی کسٹمر نہیں') : Loc.t('No suppliers yet', 'ابھی کوئی سپلائر نہیں'))
                  : q.isNotEmpty
                      ? Loc.t('No matching party', 'کوئی مماثل پارٹی نہیں')
                      : _show == _Show.due
                          ? (_isCustomer ? Loc.t('Nobody owes you — all clear', 'کسی سے کچھ لینا نہیں — سب صاف') : Loc.t('You owe nobody', 'کسی کو کچھ دینا نہیں'))
                          : Loc.t('Nothing here', 'یہاں کچھ نہیں'),
              style: TextStyle(color: pal.textMuted),
            ),
          ),
        ),
      ]);
    }
    return Column(children: [
      header,
      Expanded(child: _rowsView(items, accent)),
    ]);
  }

  Widget _rowsView(List<_PartyItem> items, Color accent) {
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
      itemCount: items.length,
      separatorBuilder: (_, __) => const SizedBox(height: 8),
      itemBuilder: (_, i) {
        final p = items[i];
        // customer balance > 0 => they owe us; supplier balance > 0 => we owe them.
        final owes = p.balance > 0.009;
        final label = owes
            ? (_isCustomer ? Loc.t('Owes', 'بقایا') : Loc.t('We owe', 'ہم نے دینا')) + ' ${_rs(p.balance)}'
            : p.balance < -0.009
                ? Loc.t('Advance', 'ایڈوانس') + ' ${_rs(-p.balance)}'
                : Loc.t('Settled', 'حساب صاف');
        return InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: () async {
            final ok = await showPaymentDialog(context,
                isCustomer: _isCustomer, partyId: p.id, partyName: p.name, due: p.balance > 0 ? p.balance : 0);
            if (ok) widget.onChanged();
          },
          child: Ink(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: ThemeManager.palette.cardWhite,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: ThemeManager.palette.border),
            ),
            child: Row(children: [
              CircleAvatar(backgroundColor: accent.withValues(alpha: 0.15), child: Icon(_isCustomer ? Icons.person : Icons.local_shipping, color: accent)),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(p.name, style: TextStyle(fontWeight: FontWeight.bold, color: ThemeManager.palette.textDark)),
                  if (p.phone.isNotEmpty) Text(p.phone, style: TextStyle(fontSize: 12.5, color: ThemeManager.palette.textMuted)),
                ]),
              ),
              Text(label,
                  style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold, color: owes ? ThemeManager.palette.redDark : ThemeManager.palette.textMuted)),
            ]),
          ),
        );
      },
    );
  }
}

enum _Show { due, advance, all }

/// Baqaya bara pehle; barabar ho to naam se. [rows]: (item, raqam, naam). PURE.
List<T> sortPartiesByDue<T>(List<(T, double, String)> rows) {
  final r = [...rows]..sort((a, b) {
      final c = b.$2.compareTo(a.$2);
      return c != 0 ? c : a.$3.toLowerCase().compareTo(b.$3.toLowerCase());
    });
  return [for (final x in r) x.$1];
}

// ---------------------------------------------------------------------------
// Tab 2: History / report  (Kotlin PaymentsReportActivity)
// ---------------------------------------------------------------------------

enum _Period { today, week, month, all }

enum _Filter { all, received, made }

class _HistoryTab extends StatefulWidget {
  final ValueNotifier<int> reload;
  const _HistoryTab({required this.reload});

  @override
  State<_HistoryTab> createState() => _HistoryTabState();
}

class _HistoryTabState extends State<_HistoryTab> {
  _Period _period = _Period.month;
  _Filter _filter = _Filter.all;
  String _q = '';
  List<PaymentRow> _rows = const [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    widget.reload.addListener(_load);
    _load();
  }

  @override
  void dispose() {
    widget.reload.removeListener(_load);
    super.dispose();
  }

  int? _from() {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    switch (_period) {
      case _Period.today:
        return today.millisecondsSinceEpoch;
      case _Period.week:
        // Week starts on Monday.
        return today.subtract(Duration(days: today.weekday - 1)).millisecondsSinceEpoch;
      case _Period.month:
        return DateTime(now.year, now.month, 1).millisecondsSinceEpoch;
      case _Period.all:
        return null;
    }
  }

  Future<void> _load() async {
    final rows = await PaymentRepository.instance.report(fromMillis: _from());
    if (!mounted) return;
    setState(() {
      _rows = rows;
      _loading = false;
    });
  }

  Future<void> _rowActions(PaymentRow r) async {
    if (!Session.isAdmin) return; // edit/delete are admin only
    final choice = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
            leading: const Icon(Icons.edit),
            title: Text(Loc.t('Edit', 'ترمیم')),
            onTap: () => Navigator.pop(ctx, 'edit'),
          ),
          ListTile(
            leading: Icon(Icons.delete, color: ThemeManager.palette.red),
            title: Text(Loc.t('Delete', 'حذف کریں'), style: TextStyle(color: ThemeManager.palette.red)),
            onTap: () => Navigator.pop(ctx, 'delete'),
          ),
        ]),
      ),
    );
    if (choice == null || !mounted || r.partyId == null) return;
    if (choice == 'edit') {
      final ok = await showPaymentDialog(context,
          isCustomer: r.isCustomer, partyId: r.partyId!, partyName: r.partyName, existing: r.payment);
      if (ok) widget.reload.value++;
    } else {
      final sure = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(Loc.t('Delete Payment', 'ادائیگی حذف کریں')),
          content: Text(Loc.t(
            'Delete this ${_rs(r.payment.amount)} payment? The party\'s balance will be adjusted back.',
            'کیا یہ ${_rs(r.payment.amount)} کی ادائیگی حذف کی جائے؟ پارٹی کا بیلنس واپس ایڈجسٹ ہو جائے گا۔',
          )),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(Loc.t('Cancel', 'منسوخ کریں'))),
            TextButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: Text(Loc.t('Delete', 'حذف کریں'), style: TextStyle(color: ThemeManager.palette.red))),
          ],
        ),
      );
      if (sure == true) {
        await PaymentRepository.instance.delete(payment: r.payment, isCustomer: r.isCustomer);
        widget.reload.value++;
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(Loc.t('Payment deleted', 'ادائیگی حذف ہو گئی'))));
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());

    final received = _rows.where((r) => r.isCustomer).fold<double>(0, (s, r) => s + r.payment.amount);
    final made = _rows.where((r) => !r.isCustomer).fold<double>(0, (s, r) => s + r.payment.amount);
    final net = received - made;

    final q = _q.trim().toLowerCase();
    final shown = _rows.where((r) {
      final okFilter = switch (_filter) {
        _Filter.all => true,
        _Filter.received => r.isCustomer,
        _Filter.made => !r.isCustomer,
      };
      final text = '${r.partyName} ${r.payment.note} ${r.payment.method} ${r.payment.billReference}'.toLowerCase();
      return okFilter && (q.isEmpty || text.contains(q));
    }).toList();

    final fmt = DateFormat('dd MMM yyyy, hh:mm a');

    return ListView(padding: const EdgeInsets.all(16), children: [
      Row(children: [
        for (final e in {
          _Period.today: Loc.t('Today', 'آج'),
          _Period.week: Loc.t('Week', 'ہفتہ'),
          _Period.month: Loc.t('Month', 'مہینہ'),
          _Period.all: Loc.t('All Time', 'ہمیشہ'),
        }.entries)
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(right: 6),
              child: ChoiceChip(
                label: SizedBox(width: double.infinity, child: Text(e.value, textAlign: TextAlign.center)),
                selected: _period == e.key,
                selectedColor: ThemeManager.palette.teal,
                labelStyle: TextStyle(color: _period == e.key ? Colors.white : ThemeManager.palette.textMuted, fontWeight: FontWeight.bold, fontSize: 12.5),
                showCheckmark: false,
                onSelected: (_) {
                  setState(() => _period = e.key);
                  _load();
                },
              ),
            ),
          ),
      ]),
      const SizedBox(height: 12),
      Row(children: [
        Expanded(child: _summary(Loc.t('Received', 'وصول ہوئی'), received, ThemeManager.palette.teal)),
        const SizedBox(width: 10),
        Expanded(child: _summary(Loc.t('Made', 'ادا ہوئی'), made, ThemeManager.palette.redDark)),
      ]),
      const SizedBox(height: 10),
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
        decoration: BoxDecoration(color: ThemeManager.palette.cardWhite, borderRadius: BorderRadius.circular(16), border: Border.all(color: ThemeManager.palette.border)),
        child: Row(children: [
          Expanded(
              child: Text(Loc.t('Net (Received − Made)', 'خالص (وصول − ادا)'),
                  style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold, color: ThemeManager.palette.textMuted))),
          Text(_rs(net.abs()),
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: net >= 0 ? ThemeManager.palette.teal : ThemeManager.palette.redDark)),
        ]),
      ),
      const SizedBox(height: 14),
      TextField(
        onChanged: (v) => setState(() => _q = v),
        decoration: InputDecoration(
          prefixIcon: const Icon(Icons.search),
          hintText: Loc.t('Search by party, note, or method', 'پارٹی، نوٹ یا ذریعہ سے تلاش کریں'),
          filled: true,
          fillColor: ThemeManager.palette.fieldFill,
          isDense: true,
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: ThemeManager.palette.border)),
        ),
      ),
      const SizedBox(height: 8),
      Wrap(spacing: 8, children: [
        for (final e in {
          _Filter.all: (Loc.t('All', 'سب'), ThemeManager.palette.teal),
          _Filter.received: (Loc.t('Received', 'وصول ہوئی'), ThemeManager.palette.teal),
          _Filter.made: (Loc.t('Made', 'ادا ہوئی'), ThemeManager.palette.redDark),
        }.entries)
          ChoiceChip(
            label: Text(e.value.$1),
            selected: _filter == e.key,
            selectedColor: e.value.$2,
            showCheckmark: false,
            labelStyle: TextStyle(color: _filter == e.key ? Colors.white : ThemeManager.palette.textMuted, fontWeight: FontWeight.bold, fontSize: 12.5),
            onSelected: (_) => setState(() => _filter = e.key),
          ),
      ]),
      const SizedBox(height: 10),
      if (shown.isEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 40),
          child: Center(
            child: Text(
              _rows.isEmpty
                  ? Loc.t('No payments in this period', 'اس مدت میں کوئی ادائیگی نہیں')
                  : Loc.t('No matching payments', 'کوئی مماثل ادائیگی نہیں'),
              style: TextStyle(color: ThemeManager.palette.textMuted),
            ),
          ),
        )
      else
        for (final r in shown)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: InkWell(
              borderRadius: BorderRadius.circular(16),
              onTap: () => _rowActions(r),
              child: Ink(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(color: ThemeManager.palette.cardWhite, borderRadius: BorderRadius.circular(16), border: Border.all(color: ThemeManager.palette.border)),
                child: Row(children: [
                  CircleAvatar(
                    radius: 19,
                    backgroundColor: (r.isCustomer ? ThemeManager.palette.teal : ThemeManager.palette.redDark).withValues(alpha: 0.13),
                    child: Icon(r.isCustomer ? Icons.trending_up : Icons.trending_down, size: 18, color: r.isCustomer ? ThemeManager.palette.teal : ThemeManager.palette.redDark),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(r.partyName, style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: ThemeManager.palette.textDark)),
                      Text(
                        fmt.format(DateTime.fromMillisecondsSinceEpoch(r.payment.createdAt)) +
                            '  \u2022  ${r.payment.method.toUpperCase()}' +
                            (r.payment.billReference.isNotEmpty ? '  \u2022  ${r.payment.billReference}' : '') +
                            (r.payment.note.isNotEmpty ? '  \u2022  ${r.payment.note}' : ''),
                        style: TextStyle(fontSize: 11.5, color: ThemeManager.palette.textMuted),
                      ),
                    ]),
                  ),
                  Text(_rs(r.payment.amount),
                      style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: r.isCustomer ? ThemeManager.palette.teal : ThemeManager.palette.redDark)),
                ]),
              ),
            ),
          ),
    ]);
  }

  Widget _summary(String label, double v, Color color) => Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: ThemeManager.palette.cardWhite, borderRadius: BorderRadius.circular(16), border: Border.all(color: ThemeManager.palette.border)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label, style: TextStyle(fontSize: 11.5, color: ThemeManager.palette.textMuted)),
          const SizedBox(height: 6),
          Text(_rs(v), style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: color)),
        ]),
      );
}
