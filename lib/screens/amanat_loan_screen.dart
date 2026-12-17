import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';

import '../db/due_reminders_repository.dart';
import '../db/party_repository.dart' show SavePartyResult;
import '../models/return_entry.dart';
import '../theme/theme_manager.dart';
import '../utils/loc.dart';
import '../widgets/premium_header.dart';
import '../widgets/role_guard.dart';
import '../widgets/contact_pick_button.dart';
import '../utils/money_format.dart';
import '../widgets/app_ui.dart';
part 'amanat_loan_sheets.dart';

/// Dashboard ki "Amanat / Loan" screen.
///
/// Sab Amanat (customer ne paisa rakhwaya) aur Loan (dukaan ne udhar diya) wali parties ek jagah:
/// balance aur wapsi ki tarikh. Sync sirf dashboard header ke Sync button se.
/// Sab kaam yahin: "Add" (maujooda customer ko Amanat/Loan banao ya nayi party), card par tap = tarikh,
/// card ka menu = Amanat/Loan se hatao ya party delete.
///
/// Role: admin + manager (Due Reminders jaisa).
class AmanatLoanScreen extends StatelessWidget {
  const AmanatLoanScreen({super.key});

  @override
  Widget build(BuildContext context) => const RoleGuard(allowed: {'admin', 'manager'}, child: _Body());
}

class _Body extends StatefulWidget {
  const _Body();

  @override
  State<_Body> createState() => _BodyState();
}

class _BodyState extends State<_Body> with WidgetsBindingObserver {
  final _repo = DueRemindersRepository.instance;
  final _dateFmt = DateFormat('d MMM yyyy');

  bool _loading = true;
  int _filter = 0; // 0 = sab, 1 = Deposit, 2 = Loan
  List<ReturnReminder> _all = const [];

  AppPalette get _p => ThemeManager.palette;

  String _rs(double v) => rsText(v);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _load(showSpinner: false);
  }

  Future<void> _load({bool showSpinner = true}) async {
    if (showSpinner) setState(() => _loading = true);
    try {
      final list = await _repo.returnReminders();
      if (!mounted) return;
      setState(() {
        _all = list;
      });
    } catch (_) {
      if (mounted) _toast(Loc.t('Could not load the list', 'فہرست لوڈ نہیں ہو سکی'));
    } finally {
      // Ghalti par bhi spinner na atke (pehle list khali dikhti, spinner chalta rehta).
      if (mounted && _loading) setState(() => _loading = false);
    }
  }

  void _toast(String msg) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _pickReturnDate(ReturnReminder r) async {
    final initial = r.returnDate > 0 ? DateTime.fromMillisecondsSinceEpoch(r.returnDate) : DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (picked == null || !mounted) return;
    final ok = await _repo.setReturnDate(
      partyId: r.partyId,
      returnDateMillis: DateTime(picked.year, picked.month, picked.day).millisecondsSinceEpoch,
    );
    if (!mounted) return;
    if (!ok) _toast(Loc.t('This party no longer exists', 'یہ پارٹی اب موجود نہیں'));
    await _load(showSpinner: false);
  }

  Future<void> _whatsApp(ReturnReminder r) async {
    try {
      final ok = await launchUrl(returnWhatsAppUri(r), mode: LaunchMode.externalApplication);
      if (!ok) throw Exception('launch failed');
    } catch (_) {
      if (mounted) _toast('WhatsApp nahi khul saka. Installed hai?');
    }
  }

  Future<void> _call(ReturnReminder r) async {
    try {
      final ok = await launchUrl(Uri(scheme: 'tel', path: r.partyPhone.trim()));
      if (!ok) throw Exception('launch failed');
    } catch (_) {
      if (mounted) _toast(Loc.t('Could not open the dialer', 'ڈائلر نہیں کھل سکا'));
    }
  }

  Future<void> _add() async {
    final res = await _showSheet<_AddResult>(context, (_) => _AddSheet(repo: _repo));
    if (res == null || !mounted) return;
    if (res.existingId != null) {
      if (res.amount > 0) {
        final out = await _repo.addReturnEntry(
          partyId: res.existingId!,
          kind: res.kind,
          amount: res.amount,
          dateMillis: res.date,
          returnDateMillis: res.returnDate,
          note: res.note,
        );
        if (mounted) _toastForResult(out);
      } else {
        final ok = await _repo.tagParty(partyId: res.existingId!, kind: res.kind, returnDateMillis: res.returnDate);
        if (!ok && mounted) _toast(Loc.t('This party no longer exists', 'یہ پارٹی اب موجود نہیں'));
      }
    } else {
      final r = await _repo.addNewReturnParty(
        name: res.name,
        phone: res.phone,
        kind: res.kind,
        returnDateMillis: res.returnDate,
        amount: res.amount,
        dateMillis: res.date,
        note: res.note,
      );
      if (r == SavePartyResult.nameRequired && mounted) _toast(Loc.t('Name is required', 'نام ضروری ہے'));
    }
    if (mounted) await _load(showSpinner: false);
  }

  void _toastForResult(ReturnEntryResult out) {
    switch (out) {
      case ReturnEntryResult.ok:
        break;
      case ReturnEntryResult.notFound:
        _toast(Loc.t('This party no longer exists', 'یہ پارٹی اب موجود نہیں'));
      case ReturnEntryResult.kindMismatch:
        _toast(Loc.t('This party is already the other type (Deposit/Loan). Remove it from Deposit / Loan first.',
            'یہ پارٹی پہلے سے دوسری قسم (امانت/قرض) کی ہے۔ پہلے اسے امانت / قرض سے ہٹائیں۔'));
      case ReturnEntryResult.invalidAmount:
        _toast(Loc.t('Enter a valid amount', 'درست رقم لکھیں'));
      case ReturnEntryResult.nothingToSettle:
        _toast(Loc.t('No pending entry left to settle', 'واپس / وصول کرنے کے لیے کوئی انٹری باقی نہیں'));
    }
  }

  /// Is party ko ek aur loan / amanat dena (ya customer ne ek aur amanat rakhwayi).
  Future<void> _addAnother(ReturnReminder r) async {
    final res = await _showSheet<_AddResult>(context, (_) => _AddSheet(repo: _repo, party: r));
    if (res == null || !mounted) return;
    final out = await _repo.addReturnEntry(
      partyId: r.partyId,
      kind: r.kind,
      amount: res.amount,
      dateMillis: res.date,
      returnDateMillis: res.returnDate,
      note: res.note,
    );
    if (mounted) _toastForResult(out);
    if (mounted) await _load(showSpinner: false);
  }

  /// Amanat wapas karo / Loan wasool karo: raqam + Cash/Bank chun kar. Balance aur cash register dono update.
  Future<void> _settle(ReturnReminder r) async {
    final total = returnEntriesTotal(r.entries);
    if (total <= 0) {
      _toast(Loc.t('No pending entry left to settle', 'واپس / وصول کرنے کے لیے کوئی انٹری باقی نہیں'));
      return;
    }
    final ctrl = TextEditingController(text: total == total.roundToDouble() ? total.toStringAsFixed(0) : total.toStringAsFixed(2));
    var method = 'cash';
    String? err;
    final res = await showDialog<({double amount, String method})>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          title: Text(r.isAmanat
              ? Loc.t('Return Deposit', 'امانت واپس کریں')
              : Loc.t('Collect Loan', 'قرض وصول کریں')),
          content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${r.partyName} — ${Loc.t('pending', 'باقی')}: ${_rs(total)}'),
            const SizedBox(height: 10),
            TextField(
              controller: ctrl,
              autofocus: true,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(labelText: Loc.t('Amount', 'رقم'), errorText: err),
            ),
            const SizedBox(height: 10),
            SegmentedButton<String>(
              segments: [
                ButtonSegment(value: 'cash', label: Text(Loc.t('Cash', 'کیش'))),
                ButtonSegment(value: 'bank', label: Text(Loc.t('Bank', 'بینک'))),
              ],
              selected: {method},
              onSelectionChanged: (v) => setS(() => method = v.first),
            ),
            const SizedBox(height: 8),
            Text(
              r.isAmanat
                  ? Loc.t('Cash OUT will be recorded.', 'کیش آؤٹ درج ہوگا۔')
                  : Loc.t('Cash IN will be recorded.', 'کیش اِن درج ہوگا۔'),
              style: TextStyle(fontSize: 12.5, color: _p.textMuted),
            ),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: Text(Loc.t('Cancel', 'منسوخ'))),
            TextButton(
              onPressed: () {
                final v = double.tryParse(ctrl.text.trim().replaceAll(',', ''));
                if (v == null || !v.isFinite || v <= 0) {
                  setS(() => err = Loc.t('Enter a valid amount', 'درست رقم لکھیں'));
                  return;
                }
                if (v > total + 0.009) {
                  setS(() => err = Loc.t('More than pending (${_rs(total)})', 'باقی رقم (${_rs(total)}) سے زیادہ ہے'));
                  return;
                }
                Navigator.pop(ctx, (amount: v, method: method));
              },
              child: Text(r.isAmanat ? Loc.t('Return', 'واپس') : Loc.t('Collect', 'وصول')),
            ),
          ],
        ),
      ),
    );
    ctrl.dispose();
    if (res == null || !mounted) return;
    final out = await _repo.settleReturn(partyId: r.partyId, amount: res.amount, method: res.method);
    if (!mounted) return;
    _toastForResult(out);
    if (out == ReturnEntryResult.ok) {
      _toast(r.isAmanat
          ? Loc.t('Deposit returned — Cash OUT recorded', 'امانت واپس — کیش آؤٹ درج ہو گیا')
          : Loc.t('Loan collected — Cash IN recorded', 'قرض وصول — کیش اِن درج ہو گیا'));
    }
    await _load(showSpinner: false);
  }

  Future<void> _openEntries(ReturnReminder r) async {
    await _showSheet<void>(context, (_) => _EntriesSheet(repo: _repo, partyId: r.partyId));
    if (mounted) await _load(showSpinner: false);
  }

  Future<void> _edit(ReturnReminder r) async {
    final res = await _showSheet<_AddResult>(context, (_) => _AddSheet(repo: _repo, initial: r));
    if (res == null || !mounted) return;
    final out = await _repo.editReturnParty(
      partyId: r.partyId,
      name: res.name,
      phone: res.phone,
      kind: res.kind,
      returnDateMillis: res.returnDate,
      baseAmount: res.baseAmount,
    );
    if (out == SavePartyResult.nameRequired && mounted) _toast(Loc.t('Name is required', 'نام ضروری ہے'));
    if (mounted) await _load(showSpinner: false);
  }

  Future<bool> _confirm(String title, String body, String yes) async {
    final r = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(Loc.t('Cancel', 'منسوخ'))),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: Text(yes)),
        ],
      ),
    );
    return r == true;
  }

  Future<void> _remove(ReturnReminder r) async {
    final yes = await _confirm(
      Loc.t('Remove from Deposit / Loan?', 'امانت / قرض سے ہٹائیں؟'),
      Loc.t('${r.partyName} will become a normal customer. Ledger and bills stay as they are.',
          '${r.partyName} عام کسٹمر بن جائے گا۔ کھاتہ اور بل جیسے ہیں ویسے رہیں گے۔'),
      Loc.t('Remove', 'ہٹائیں'),
    );
    if (!yes) return;
    await _repo.clearReturnTag(r.partyId);
    if (mounted) await _load(showSpinner: false);
  }

  Future<void> _delete(ReturnReminder r) async {
    final yes = await _confirm(
      Loc.t('Delete this party?', 'یہ پارٹی ڈیلیٹ کریں؟'),
      Loc.t('${r.partyName} will be deleted from this device and from synced devices. Old bills stay in history by name.',
          '${r.partyName} اس ڈیوائس اور سنک شدہ ڈیوائسز سے ڈیلیٹ ہو جائے گا۔ پرانے بل نام کے ساتھ ہسٹری میں رہیں گے۔'),
      Loc.t('Delete', 'ڈیلیٹ'),
    );
    if (!yes) return;
    await _repo.deleteReturnParty(r.partyId);
    if (mounted) await _load(showSpinner: false);
  }

  List<ReturnReminder> get _shown => switch (_filter) {
        1 => _all.where((r) => r.isAmanat).toList(),
        2 => _all.where((r) => !r.isAmanat).toList(),
        _ => _all,
      };

  @override
  Widget build(BuildContext context) {
    final amanat = _all.where((r) => r.isAmanat).toList();
    final loans = _all.where((r) => !r.isAmanat).toList();
    final amanatTotal = amanat.fold<double>(0, (a, r) => a + r.closing);
    final loanTotal = loans.fold<double>(0, (a, r) => a + r.closing);
    final list = _shown;

    return Scaffold(
      backgroundColor: _p.bg,
      appBar: AppBar(backgroundColor: _p.navy, foregroundColor: Colors.white, elevation: 0),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _add,
        backgroundColor: _p.flatPurpleFg,
        foregroundColor: Colors.white,
        icon: const Icon(Icons.add),
        label: Text(Loc.t('Add', 'شامل کریں')),
      ),
      body: SafeArea(
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : RefreshIndicator(
                onRefresh: () => _load(showSpinner: false),
                child: ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(12, 10, 12, 100),
                  children: [
                    PremiumHeader(
                      title: Loc.t('Deposit / Loan', 'امانت / قرض'),
                      subtitle: Loc.t('All Deposit & Loan parties', 'تمام امانت اور قرض پارٹیاں'),
                    ),
                    const SizedBox(height: 10),
                    Row(children: [
                      Expanded(child: _totalCard(Loc.t('Deposit', 'امانت'), '${amanat.length}', _rs(amanatTotal), _p.flatTealFg)),
                      const SizedBox(width: 10),
                      Expanded(child: _totalCard(Loc.t('Loan', 'قرض'), '${loans.length}', _rs(loanTotal), _p.flatAmberFg)),
                    ]),
                    const SizedBox(height: 14),
                    _filterTabs(),
                    if (list.isEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 40, horizontal: 16),
                        child: Text(
                          Loc.t(
                              'No Deposit or Loan parties yet.\nTap "Add" to create one.',
                              'ابھی کوئی امانت یا قرض پارٹی نہیں۔\n"شامل کریں" دبائیں۔'),
                          textAlign: TextAlign.center,
                          style: TextStyle(fontSize: 12.5, color: _p.textMuted),
                        ),
                      )
                    else
                      for (final r in list) _card(r),
                  ],
                ),
              ),
      ),
    );
  }

  BoxDecoration _cardDeco() => BoxDecoration(
        color: _p.cardWhite,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: _p.border),
      );

  Widget _totalCard(String label, String count, String total, Color accent) => Container(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        decoration: _cardDeco(),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('$label ($count)', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold, color: _p.textMuted)),
          const SizedBox(height: 3),
          Text(total, style: TextStyle(fontSize: 19, fontWeight: FontWeight.bold, color: accent)),
        ]),
      );

  Widget _filterTabs() {
    Widget pill(String label, int v) {
      final sel = _filter == v;
      return Expanded(
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: () => setState(() => _filter = v),
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 12),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: sel ? _p.flatPurpleFg : _p.cardWhite,
              borderRadius: BorderRadius.circular(14),
              border: sel ? null : Border.all(color: _p.border),
            ),
            child: Text(label,
                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold, color: sel ? Colors.white : _p.textMuted)),
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(children: [
        pill(Loc.t('All', 'سب'), 0),
        const SizedBox(width: 8),
        pill(Loc.t('Deposit', 'امانت'), 1),
        const SizedBox(width: 8),
        pill(Loc.t('Loan', 'قرض'), 2),
      ]),
    );
  }

  Widget _circleButton(IconData icon, Color bg, Color fg, VoidCallback onTap) => Material(
        color: bg,
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: SizedBox(width: 38, height: 38, child: Icon(icon, size: 18, color: fg)),
        ),
      );

  Widget _card(ReturnReminder r) {
    final hasPhone = r.partyPhone.trim().isNotEmpty;
    final overdue = r.returnDate > 0 && r.returnDate < DateTime.now().millisecondsSinceEpoch - 86400000;
    final kindLabel = r.isAmanat
        ? Loc.t('Deposit — return to customer', 'امانت — کسٹمر کو واپس کرنی ہے')
        : Loc.t('Loan — collect from customer', 'قرض — کسٹمر سے وصول کرنا ہے');
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: _cardDeco(),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: () => _openEntries(r),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(r.partyName, style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: _p.textDark)),
                  const SizedBox(height: 2),
                  Text(kindLabel, style: TextStyle(fontSize: 11.5, color: _p.textMuted)),
                ]),
              ),
              PopupMenuButton<String>(
                padding: EdgeInsets.zero,
                icon: Icon(Icons.more_vert, size: 20, color: _p.textMuted),
                onSelected: (v) {
                  switch (v) {
                    case 'entries':
                      _openEntries(r);
                    case 'settle':
                      _settle(r);
                    case 'add':
                      _addAnother(r);
                    case 'date':
                      _pickReturnDate(r);
                    case 'edit':
                      _edit(r);
                    case 'remove':
                      _remove(r);
                    default:
                      _delete(r);
                  }
                },
                itemBuilder: (_) => [
                  if (r.entries.isNotEmpty)
                    PopupMenuItem(
                        value: 'settle',
                        child: Text(r.isAmanat
                            ? Loc.t('Return Deposit (pay back)', 'امانت واپس کریں')
                            : Loc.t('Collect Loan (receive)', 'قرض وصول کریں'))),
                  PopupMenuItem(value: 'entries', child: Text(Loc.t('Entries / edit amount', 'انٹریاں / رقم ایڈٹ'))),
                  PopupMenuItem(
                      value: 'add',
                      child: Text(r.isAmanat
                          ? Loc.t('Add another Deposit', 'ایک اور امانت شامل کریں')
                          : Loc.t('Add another Loan', 'ایک اور قرض شامل کریں'))),
                  if (r.entries.isEmpty)
                    PopupMenuItem(value: 'date', child: Text(Loc.t('Set return date', 'واپسی کی تاریخ'))),
                  PopupMenuItem(value: 'edit', child: Text(Loc.t('Edit party', 'پارٹی ایڈٹ'))),
                  PopupMenuItem(value: 'remove', child: Text(Loc.t('Remove from Deposit / Loan', 'امانت / قرض سے ہٹائیں'))),
                  PopupMenuItem(value: 'delete', child: Text(Loc.t('Delete party', 'پارٹی ڈیلیٹ کریں'), style: TextStyle(color: _p.red))),
                ],
              ),
            ]),
            const SizedBox(height: 8),
            Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('${Loc.t('Balance', 'بیلنس')}: ${_rs(r.closing)}',
                      style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: _p.flatPurpleFg)),
                  if (r.entries.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      '${r.entries.length} ${Loc.t(r.entries.length == 1 ? 'entry' : 'entries', 'انٹری')} • '
                      '${Loc.t('Total', 'کل')}: ${_money(r.entriesTotal)}',
                      style: TextStyle(fontSize: 11.5, color: _p.textMuted),
                    ),
                  ],
                  const SizedBox(height: 2),
                  Text(
                    r.returnDate > 0
                        ? '${Loc.t('Return: ', 'واپسی: ')}${_dateFmt.format(DateTime.fromMillisecondsSinceEpoch(r.returnDate))}'
                        : Loc.t('Tap to see entries', 'انٹریاں دیکھنے کے لیے دبائیں'),
                    style: TextStyle(fontSize: 11.5, color: overdue ? _p.red : _p.textMuted, fontWeight: overdue ? FontWeight.bold : null),
                  ),
                ]),
              ),
              if (hasPhone) ...[
                _circleButton(Icons.send, AppTone.whatsApp, AppTone.whatsAppSoft, () => _whatsApp(r)),
                const SizedBox(width: 10),
                _circleButton(Icons.phone, _p.flatPurpleFg, _p.flatPurpleBg, () => _call(r)),
              ],
            ]),
          ]),
        ),
      ),
    );
  }
}

String _money(double v) => 'Rs ${v == v.truncateToDouble() ? v.toInt().toString() : v.toStringAsFixed(2)}';

int _dayMillis(DateTime? d) => d == null ? 0 : DateTime(d.year, d.month, d.day).millisecondsSinceEpoch;

Future<T?> _showSheet<T>(BuildContext context, WidgetBuilder builder) => showModalBottomSheet<T>(
      context: context,
      isScrollControlled: true,
      backgroundColor: ThemeManager.palette.cardWhite,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
      builder: builder,
    );

