import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../db/for_whom_repository.dart';
import '../services/whatsapp_sender.dart';
import '../theme/theme_manager.dart';
import '../utils/loc.dart';
import 'payments_screen.dart' show showPaymentDialog;
import '../utils/money_format.dart';
import '../widgets/app_ui.dart';

/// Customer (cook / caterer / thekedar) ka naam-war hisaab: kis party ke liye kitna maal gaya, kitna mila, kitna
/// baqi. Har naam par "Wasooli" (usi naam ke bills par lagti hai) aur poora hisaab WhatsApp par.
class ForWhomScreen extends StatefulWidget {
  final int customerId;
  final String customerName;
  final String phone;
  const ForWhomScreen({super.key, required this.customerId, required this.customerName, this.phone = ''});

  @override
  State<ForWhomScreen> createState() => _ForWhomScreenState();
}

class _ForWhomScreenState extends State<ForWhomScreen> {
  List<ForWhomRow>? _rows;
  String? _error;
  bool _showClear = false;
  final _open = <String>{};
  final _fmt = DateFormat('dd MMM yy');

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final r = await ForWhomRepository.instance.forCustomer(widget.customerId);
      if (mounted) setState(() => _rows = r);
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  String _rs(double v) => rsText(v);

  Future<void> _receive(ForWhomRow r) async {
    final ok = await showPaymentDialog(context,
        isCustomer: true,
        partyId: widget.customerId,
        partyName: widget.customerName,
        due: r.due,
        initialForWhom: r.name);
    if (ok) await _load();
  }

  Future<void> _share() async {
    final rows = _rows;
    if (rows == null || rows.isEmpty) return;
    final shop = await loadShopHeader();
    if (!mounted) return;
    await sendOnWhatsApp(context,
        phone: widget.phone, text: forWhomStatementText(widget.customerName, rows, shop: shop.name));
  }

  @override
  Widget build(BuildContext context) {
    final p = ThemeManager.palette;
    final rows = _rows;
    final open = rows?.where((r) => !r.clear).toList() ?? const <ForWhomRow>[];
    final clear = rows?.where((r) => r.clear).toList() ?? const <ForWhomRow>[];
    final totalDue = open.fold<double>(0, (a, r) => a + r.due);
    return Scaffold(
      backgroundColor: p.bg,
      appBar: AppBar(
        backgroundColor: p.navy,
        foregroundColor: Colors.white,
        title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(widget.customerName, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
          Text(Loc.t('Account by name', 'نام وار حساب'), style: const TextStyle(fontSize: 12.5, color: Colors.white70)),
        ]),
        actions: [
          IconButton(
            tooltip: Loc.t('Send on WhatsApp', 'واٹس ایپ پر بھیجیں'),
            icon: const Icon(Icons.send_rounded),
            onPressed: rows == null || rows.isEmpty ? null : _share,
          ),
        ],
      ),
      body: rows == null
          ? Center(child: _error == null ? const CircularProgressIndicator() : Text(_error!))
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(14, 14, 14, 24),
                children: [
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(color: p.cardWhite, borderRadius: BorderRadius.circular(18), border: Border.all(color: p.border)),
                    child: Row(children: [
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(Loc.t('Due (by name)', 'باقی (نام وار)'), style: TextStyle(fontSize: 12.5, color: p.textMuted, fontWeight: FontWeight.bold)),
                          Text(_rs(totalDue),
                              style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800, color: totalDue > 0.009 ? p.red : p.flatTealFg)),
                        ]),
                      ),
                      Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                        Text(Loc.t('${open.length} pending', '${open.length} باقی'), style: TextStyle(color: p.red, fontWeight: FontWeight.bold)),
                        Text(Loc.t('${clear.length} clear', '${clear.length} صاف'), style: TextStyle(color: p.flatTealFg, fontWeight: FontWeight.bold)),
                      ]),
                    ]),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(4, 8, 4, 4),
                    child: Text(
                      Loc.t('Only bills marked "for whom". Payments without a name are not counted here.',
                          'صرف وہ بل جن پر "کس کے لیے" لکھا ہو۔ بغیر نام کی وصولی یہاں شامل نہیں۔'),
                      style: TextStyle(fontSize: 11.5, color: p.textMuted),
                    ),
                  ),
                  if (rows.isEmpty)
                    Padding(
                      padding: const EdgeInsets.all(32),
                      child: Text(Loc.t('No bills with a name yet', 'ابھی کوئی نام والا بل نہیں'),
                          textAlign: TextAlign.center, style: TextStyle(color: p.textMuted)),
                    ),
                  for (final r in open) _card(p, r),
                  if (clear.isNotEmpty)
                    TextButton.icon(
                      onPressed: () => setState(() => _showClear = !_showClear),
                      icon: Icon(_showClear ? Icons.expand_less : Icons.expand_more),
                      label: Text(Loc.t('Cleared (${clear.length})', 'صاف ہو چکے (${clear.length})')),
                    ),
                  if (_showClear) for (final r in clear) _card(p, r),
                ],
              ),
            ),
    );
  }

  Widget _card(AppPalette p, ForWhomRow r) {
    final expanded = _open.contains(r.name);
    return Container(
      margin: const EdgeInsets.only(top: 10),
      decoration: BoxDecoration(color: p.cardWhite, borderRadius: BorderRadius.circular(16), border: Border.all(color: p.border)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () => setState(() {
            if (expanded) {
              _open.remove(r.name);
            } else {
              _open.add(r.name);
            }
          }),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
            child: Row(children: [
              Icon(r.clear ? Icons.check_circle : Icons.person_pin_outlined, color: r.clear ? p.flatTealFg : p.navyInk),
              const SizedBox(width: 10),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(r.name, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: p.textDark)),
                  Text(
                    Loc.t('${r.bills.length} bill(s) · ${_rs(r.billed)} · got ${_rs(r.paid)}',
                        '${r.bills.length} بل · ${_rs(r.billed)} · ملا ${_rs(r.paid)}'),
                    style: TextStyle(fontSize: 12.5, color: p.textMuted),
                  ),
                ]),
              ),
              Text(r.clear ? Loc.t('Clear', 'صاف') : _rs(r.due),
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: r.clear ? p.flatTealFg : p.red)),
              Icon(expanded ? Icons.expand_less : Icons.expand_more, color: p.textMuted),
            ]),
          ),
        ),
        if (expanded) ...[
          const Divider(height: 1),
          for (final b in r.bills)
            Padding(
              padding: const EdgeInsets.fromLTRB(46, 8, 14, 0),
              child: Row(children: [
                Expanded(
                  child: Text('${_fmt.format(DateTime.fromMillisecondsSinceEpoch(b.createdAt))} · ${b.invoice}',
                      maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: p.textMuted)),
                ),
                Text(_rs(b.total), style: TextStyle(fontSize: 12.5, color: p.textDark, fontWeight: FontWeight.w600)),
                const SizedBox(width: 8),
                SizedBox(
                  width: 78,
                  child: Text(b.due > 0.009 ? '${Loc.t('due', 'باقی')} ${_rs(b.due)}' : Loc.t('paid', 'ادا'),
                      textAlign: TextAlign.end,
                      style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold, color: b.due > 0.009 ? p.red : p.flatTealFg)),
                ),
              ]),
            ),
          const SizedBox(height: 8),
        ],
        if (!r.clear)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
            child: SizedBox(
              height: 42,
              child: FilledButton.icon(
                style: FilledButton.styleFrom(backgroundColor: AppTone.good.fg, foregroundColor: ThemeManager.palette.cardWhite),
                onPressed: () => _receive(r),
                icon: const Icon(Icons.payments_outlined, size: 18),
                label: Text(Loc.t('Received for ${r.name}', '${r.name} کی وصولی')),
              ),
            ),
          ),
      ]),
    );
  }
}
