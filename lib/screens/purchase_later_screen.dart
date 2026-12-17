import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../db/purchase_later_repository.dart';
import '../models/pack_check.dart';
import '../theme/theme_manager.dart';
import '../utils/loc.dart';
import '../utils/sale_cart.dart' show formatQty;
import '../widgets/app_ui.dart';

/// "MAAL AANA BAQI": har supplier ka wo maal jo purchase bill par hai lekin abhi mila nahi ("Baad mein aayega").
/// Supplier-war; har line par "Mil gaya" (poora) ya lamba daba kar kuch hissa. [supplierId] => sirf us ka.
/// Sirf yaad dihani — bill ki raqam, supplier ka balance aur stock nahi badalte.
class PurchaseLaterScreen extends StatefulWidget {
  final int? supplierId;
  final String supplierName;
  const PurchaseLaterScreen({super.key, this.supplierId, this.supplierName = ''});

  @override
  State<PurchaseLaterScreen> createState() => _PurchaseLaterScreenState();
}

class _PurchaseLaterScreenState extends State<PurchaseLaterScreen> {
  List<PurchaseLaterItem>? _items;
  String? _error;
  final _fmt = DateFormat('dd MMM, hh:mm a');

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final items = await PurchaseLaterRepository.instance.pending(supplierId: widget.supplierId);
      if (mounted) setState(() => _items = items);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    }
  }

  Future<void> _receiveAll(PurchaseLaterItem i) async {
    try {
      await PurchaseLaterRepository.instance.receive(i.id, i.laterQty);
      if (mounted) AppToast.success(context, Loc.t('Received: ${i.product}', 'مل گیا: ${i.product}'));
      await _load();
    } catch (e) {
      if (mounted) AppToast.error(context, '$e');
    }
  }

  Future<void> _receivePart(PurchaseLaterItem i) async {
    final q = await askQty(
      context,
      title: Loc.t('How much received now?', 'ابھی کتنا ملا؟'),
      label: '${i.product}  (${Loc.t('left', 'باقی')} ${formatQty(i.laterQty)})',
      unit: i.unit,
      initial: i.laterQty,
      okLabel: Loc.t('Received', 'مل گیا'),
    );
    if (q == null || q <= 0 || !mounted) return;
    try {
      await PurchaseLaterRepository.instance.receive(i.id, q);
      await _load();
    } catch (e) {
      if (mounted) AppToast.error(context, '$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = ThemeManager.palette;
    final items = _items;
    final title = widget.supplierName.isEmpty
        ? Loc.t('Goods to receive', 'مال آنا باقی')
        : '${Loc.t('Goods to receive', 'مال آنا باقی')} · ${widget.supplierName}';
    return Scaffold(
      backgroundColor: p.bg,
      appBar: AppBar(title: Text(title)),
      body: _error != null
          ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(_error!)))
          : items == null
              ? const Center(child: CircularProgressIndicator())
              : items.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(28),
                        child: Column(mainAxisSize: MainAxisSize.min, children: [
                          Icon(Icons.local_shipping_outlined, size: 48, color: AppBrand.ink),
                          const SizedBox(height: 12),
                          Text(Loc.t('Nothing left to receive ✓', 'کوئی مال آنا باقی نہیں ✓'),
                              style: TextStyle(fontSize: AppText.title, fontWeight: FontWeight.w700, color: p.textDark)),
                          const SizedBox(height: 6),
                          Text(
                            Loc.t('Purchase History > open a bill > "Goods coming later" to mark items not received.',
                                'خریداری ہسٹری > بل کھولیں > "مال بعد میں آئے گا" — جو مال نہیں ملا وہ لکھیں۔'),
                            textAlign: TextAlign.center,
                            style: TextStyle(fontSize: AppText.small, color: p.textMuted),
                          ),
                        ]),
                      ),
                    )
                  : RefreshIndicator(
                      onRefresh: _load,
                      child: ListView(padding: const EdgeInsets.fromLTRB(14, 10, 14, 24), children: [
                        for (final (name, list) in groupPurchaseLaterBySupplier(items)) ...[
                          if (widget.supplierId == null)
                            Padding(
                              padding: const EdgeInsets.fromLTRB(4, 14, 4, 8),
                              child: Text(
                                name.isEmpty ? Loc.t('No supplier', 'بغیر سپلائر') : name,
                                style: TextStyle(fontSize: AppText.title, fontWeight: FontWeight.w800, color: p.textDark),
                              ),
                            ),
                          for (final i in list) _tile(p, i),
                        ],
                      ]),
                    ),
    );
  }

  Widget _tile(AppPalette p, PurchaseLaterItem i) {
    final inv = i.supplierInvoiceNo.trim();
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: p.cardWhite,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: p.border),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () async {
          await PurchaseLaterMarkScreen.open(context, i.billNo);
          await _load();
        },
        onLongPress: () => _receivePart(i),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(i.product,
                    style: TextStyle(fontSize: AppText.title, fontWeight: FontWeight.w700, color: p.textDark)),
                const SizedBox(height: 3),
                Text(
                  '${formatQty(i.laterQty)} ${i.unit}  ·  ${Loc.t('Bill', 'بل')} ${i.billNo}'
                  '${inv.isEmpty ? '' : ' ($inv)'}'
                  '${i.createdAt == 0 ? '' : '  ·  ${_fmt.format(DateTime.fromMillisecondsSinceEpoch(i.createdAt))}'}',
                  style: TextStyle(fontSize: AppText.small, color: p.textMuted),
                ),
              ]),
            ),
            const SizedBox(width: 8),
            FilledButton(
              style: FilledButton.styleFrom(minimumSize: const Size(64, 44)),
              onPressed: () => _receiveAll(i),
              child: Text(Loc.t('Received', 'مل گیا')),
            ),
          ]),
        ),
      ),
    );
  }
}

/// Ek purchase bill ki lines: jis line ka maal poora nahi mila us par "Baad mein aayega" (kitna). 0 = sab mil gaya.
class PurchaseLaterMarkScreen extends StatefulWidget {
  final String billNo;
  const PurchaseLaterMarkScreen({super.key, required this.billNo});

  static Future<void> open(BuildContext context, String billNo) => Navigator.of(context)
      .push<void>(MaterialPageRoute(builder: (_) => PurchaseLaterMarkScreen(billNo: billNo)));

  @override
  State<PurchaseLaterMarkScreen> createState() => _PurchaseLaterMarkScreenState();
}

class _PurchaseLaterMarkScreenState extends State<PurchaseLaterMarkScreen> {
  List<PackLine>? _lines;
  ({String supplier, int createdAt, String invoiceNo})? _info;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final repo = PurchaseLaterRepository.instance;
      final lines = await repo.billLines(widget.billNo);
      final info = await repo.billInfo(widget.billNo);
      if (mounted) {
        setState(() {
          _lines = lines;
          _info = info;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    }
  }

  Future<void> _mark(PackLine l) async {
    final v = await askQty(
      context,
      title: Loc.t('Coming later', 'بعد میں آئے گا'),
      subtitle: '${l.name}  ·  ${Loc.t('Bill', 'بل')}: ${formatQty(l.qty)} ${l.unit}',
      label: Loc.t('Qty not received now', 'ابھی نہیں ملی (مقدار)'),
      note: Loc.t("It stays on the supplier's list until received. Bill amount and stock do not change.",
          'ملنے تک سپلائر کی فہرست میں یاد رہے گا۔ بل کی رقم اور اسٹاک نہیں بدلتے۔'),
      unit: l.unit,
      initial: l.laterQty > 0 ? l.laterQty : l.qty,
      okLabel: Loc.t('Save', 'محفوظ'),
      allowRemove: l.laterQty > 0,
    );
    if (v == null || !mounted) return;
    try {
      await PurchaseLaterRepository.instance.setLater(l.id, v);
      await _load();
    } catch (e) {
      if (mounted) AppToast.error(context, '$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = ThemeManager.palette;
    final lines = _lines;
    final info = _info;
    final pendingCount = lines?.where((l) => l.laterQty > 0).length ?? 0;
    return Scaffold(
      backgroundColor: p.bg,
      appBar: AppBar(title: Text(Loc.t('Goods coming later', 'مال بعد میں آئے گا'))),
      body: _error != null
          ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(_error!)))
          : lines == null
              ? const Center(child: CircularProgressIndicator())
              : ListView(padding: const EdgeInsets.fromLTRB(14, 12, 14, 24), children: [
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: AppBrand.header(radius: BorderRadius.circular(18)),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(
                        (info?.supplier ?? '').isEmpty ? Loc.t('Purchase bill', 'خریداری بل') : info!.supplier,
                        style: const TextStyle(color: Colors.white, fontSize: AppText.title, fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${Loc.t('Bill', 'بل')} ${widget.billNo}'
                        '${(info?.invoiceNo ?? '').trim().isEmpty ? '' : '  ·  ${Loc.t('Inv', 'انوائس')} ${info!.invoiceNo}'}',
                        style: TextStyle(color: AppBrand.headerSub, fontSize: AppText.small),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        pendingCount == 0
                            ? Loc.t('All goods received ✓', 'سارا مال مل گیا ✓')
                            : Loc.t('$pendingCount item(s) coming later', '$pendingCount آئٹم بعد میں آئیں گے'),
                        style: TextStyle(
                            color: AppBrand.champagne, fontSize: AppText.body, fontWeight: FontWeight.bold),
                      ),
                    ]),
                  ),
                  const SizedBox(height: 10),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(4, 4, 4, 10),
                    child: Text(
                      Loc.t('Tap an item that did not come (fully) with the bill.',
                          'جو مال بل کے ساتھ (پورا) نہیں آیا، اس پر دبائیں۔'),
                      style: TextStyle(fontSize: AppText.small, color: p.textMuted),
                    ),
                  ),
                  for (final l in lines) _tile(p, l),
                ]),
    );
  }

  Widget _tile(AppPalette p, PackLine l) {
    final later = l.laterQty > 0;
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: later ? AppBrand.primary.withValues(alpha: 0.08) : p.cardWhite,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: later ? AppBrand.primary : p.border),
      ),
      child: ListTile(
        onTap: () => _mark(l),
        title: Text(l.name, style: TextStyle(fontWeight: FontWeight.w700, color: p.textDark)),
        subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('${Loc.t('Bill', 'بل')}: ${formatQty(l.qty)} ${l.unit}',
              style: TextStyle(fontSize: AppText.small, color: p.textMuted)),
          if (later)
            Text(
              '${Loc.t('Coming later', 'بعد میں آئے گا')}: ${formatQty(l.laterQty)} ${l.unit}',
              style: TextStyle(fontSize: AppText.small, fontWeight: FontWeight.bold, color: AppBrand.ink),
            ),
        ]),
        trailing: Icon(Icons.schedule_outlined, color: later ? AppBrand.ink : p.textMuted),
      ),
    );
  }
}

/// Miqdar poochho (0 se upar). [allowRemove] => "Hata dein" button 0 lautata hai. Cancel => null.
Future<double?> askQty(
  BuildContext context, {
  required String title,
  required String label,
  required String unit,
  required double initial,
  required String okLabel,
  String? subtitle,
  String? note,
  bool allowRemove = false,
}) async {
  final ctrl = TextEditingController(text: formatQty(initial));
  final v = await showDialog<double>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (subtitle != null) ...[Text(subtitle), const SizedBox(height: 10)],
        TextField(
          controller: ctrl,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(labelText: label, suffixText: unit),
        ),
        if (note != null) ...[
          const SizedBox(height: 10),
          Text(note, style: TextStyle(fontSize: AppText.small, color: ThemeManager.palette.textMuted)),
        ],
      ]),
      actions: [
        if (allowRemove) TextButton(onPressed: () => Navigator.pop(ctx, 0.0), child: Text(Loc.t('Remove', 'ہٹا دیں'))),
        TextButton(onPressed: () => Navigator.pop(ctx), child: Text(Loc.t('Cancel', 'منسوخ'))),
        FilledButton(
          onPressed: () {
            final x = double.tryParse(ctrl.text.trim());
            if (x == null || x.isNaN || x <= 0) return;
            Navigator.pop(ctx, x);
          },
          child: Text(okLabel),
        ),
      ],
    ),
  );
  ctrl.dispose();
  return v;
}
