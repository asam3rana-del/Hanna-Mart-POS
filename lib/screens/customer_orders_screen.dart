import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../db/customer_order_repository.dart';
import '../models/customer_order.dart';
import '../services/session.dart';
import '../services/whatsapp_sender.dart' show loadShopHeader;
import '../theme/theme_manager.dart';
import '../utils/estimate_slip.dart';
import '../utils/loc.dart';
import '../utils/slip_pdf_data.dart' show slipMoney;
import '../widgets/app_ui.dart';
import '../widgets/slip_share.dart';

/// Orders (advance ke saath). Khule / diye gaye / cancel. [pickForSale] = Sale screen se khula => "Saman dein"
/// order wapas lautata hai (Sale screen par bill ban jata hai).
class CustomerOrdersScreen extends StatefulWidget {
  final bool pickForSale;
  const CustomerOrdersScreen({super.key, this.pickForSale = false});

  @override
  State<CustomerOrdersScreen> createState() => _CustomerOrdersScreenState();
}

class _CustomerOrdersScreenState extends State<CustomerOrdersScreen> {
  List<CustomerOrder>? _all;
  String _tab = CustomerOrder.open;
  String _query = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final all = await CustomerOrderRepository.instance.all();
    if (mounted) setState(() => _all = all);
  }

  Future<void> _share(BuildContext ctx, CustomerOrder o) async {
    final shop = await loadShopHeader();
    if (!ctx.mounted) return;
    await shareSlip(ctx, orderSlipData(o, shopName: shop.name, shopPhone: shop.phone),
        fallbackText: orderText(o, shopName: shop.name), whatsappPhone: o.phone.isEmpty ? null : o.phone);
  }

  void _deliver(CustomerOrder o) {
    if (widget.pickForSale) {
      Navigator.of(context).pop(o);
    } else {
      AppToast.show(context, Loc.t('Open Sale > Order icon > Deliver', 'سیل کھولیں > آرڈر آئیکن > سامان دیں'));
    }
  }

  Future<void> _cancel(CustomerOrder o) async {
    var refund = false;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text(Loc.t('Cancel order?', 'آرڈر منسوخ کریں؟')),
          content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${o.number} · ${o.customerName}'),
            if (o.advance > 0.009) ...[
              const SizedBox(height: 12),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: refund,
                onChanged: Session.isAdmin ? (v) => setD(() => refund = v ?? false) : null,
                title: Text(Loc.t('Advance ${slipMoney(o.advance)} returned to customer',
                    'ایڈوانس ${slipMoney(o.advance)} گاہک کو واپس کر دیا')),
                subtitle: Text(refund
                    ? Loc.t('The advance payment will be removed (Recycle Bin).', 'ایڈوانس کی ادائیگی ہٹ جائے گی (ری سائیکل بن)۔')
                    : Loc.t('Advance stays in the customer khata (used on next purchase).',
                        'ایڈوانس گاہک کے کھاتے میں جمع رہے گا (اگلی خریداری میں کٹ جائے گا)۔')),
              ),
              if (!Session.isAdmin)
                Text(Loc.t('Only Admin can return an advance.', 'ایڈوانس صرف ایڈمن واپس کر سکتا ہے۔'),
                    style: TextStyle(color: ThemeManager.palette.textMuted, fontSize: AppText.small)),
            ],
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(Loc.t('Back', 'واپس'))),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: ThemeManager.palette.red, foregroundColor: Colors.white),
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(Loc.t('Cancel order', 'آرڈر منسوخ')),
            ),
          ],
        ),
      ),
    );
    if (ok != true) return;
    try {
      await CustomerOrderRepository.instance.cancel(o.id, refundAdvance: refund);
      if (!mounted) return;
      AppToast.success(context, Loc.t('Order cancelled', 'آرڈر منسوخ ہو گیا'));
    } catch (e) {
      if (!mounted) return;
      AppToast.error(context, '$e');
    }
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final p = ThemeManager.palette;
    final all = _all ?? const <CustomerOrder>[];
    final q = _query.trim().toLowerCase();
    final list = all
        .where((o) => o.status == _tab)
        .where((o) => q.isEmpty || o.customerName.toLowerCase().contains(q) || o.number.toLowerCase().contains(q))
        .toList();
    final openCount = all.where((o) => o.isOpen).length;
    final openAdvance = all.where((o) => o.isOpen).fold(0.0, (s, o) => s + o.advance);
    return Scaffold(
      backgroundColor: p.bg,
      appBar: AppBar(title: Text(Loc.t('Orders', 'آرڈرز'))),
      body: _all == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(padding: const EdgeInsets.fromLTRB(14, 12, 14, 24), children: [
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(color: p.accentSoft, borderRadius: BorderRadius.circular(14)),
                child: Row(children: [
                  Icon(Icons.inventory_2_outlined, color: p.navyInk),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      Loc.t('$openCount orders to deliver · advance held ${slipMoney(openAdvance)}',
                          '$openCount آرڈر دینے باقی · ایڈوانس ${slipMoney(openAdvance)}'),
                      style: TextStyle(color: p.textDark, fontWeight: FontWeight.bold),
                    ),
                  ),
                ]),
              ),
              const SizedBox(height: 12),
              SegmentedButton<String>(
                segments: [
                  ButtonSegment(value: CustomerOrder.open, label: Text(Loc.t('To deliver', 'دینے باقی'))),
                  ButtonSegment(value: CustomerOrder.delivered, label: Text(Loc.t('Delivered', 'دے دیے'))),
                  ButtonSegment(value: CustomerOrder.cancelled, label: Text(Loc.t('Cancelled', 'منسوخ'))),
                ],
                selected: {_tab},
                showSelectedIcon: false,
                onSelectionChanged: (s) => setState(() => _tab = s.first),
              ),
              const SizedBox(height: 12),
              if (all.length > 5)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: TextField(
                    onChanged: (v) => setState(() => _query = v),
                    decoration: InputDecoration(
                      prefixIcon: const Icon(Icons.search),
                      hintText: Loc.t('Customer or order no', 'گاہک یا آرڈر نمبر'),
                    ),
                  ),
                ),
              if (list.isEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 36),
                  child: Column(children: [
                    Icon(Icons.inventory_2_outlined, size: 52, color: p.textMuted),
                    const SizedBox(height: 10),
                    Text(
                      _tab == CustomerOrder.open
                          ? Loc.t('No pending orders. On the Sale screen add items, then tap the order icon.',
                              'کوئی آرڈر باقی نہیں۔ سیل اسکرین پر آئٹمز ڈال کر آرڈر آئیکن دبائیں۔')
                          : Loc.t('Nothing here', 'یہاں کچھ نہیں'),
                      textAlign: TextAlign.center,
                      style: TextStyle(color: p.textMuted),
                    ),
                  ]),
                ),
              for (final o in list) _card(p, o),
            ]),
    );
  }

  Widget _card(AppPalette p, CustomerOrder o) {
    Widget money(String label, double v, {Color? color, bool bold = false}) => Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label, style: TextStyle(fontSize: AppText.caption, color: p.textMuted)),
            Text(slipMoney(v),
                style: TextStyle(
                    fontSize: bold ? AppText.title : AppText.body,
                    fontWeight: bold ? FontWeight.w800 : FontWeight.w600,
                    color: color ?? p.textDark)),
          ]),
        );
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
      decoration: BoxDecoration(
        color: p.cardWhite,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: p.border),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(
            child: Text(o.customerName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: AppText.body, fontWeight: FontWeight.bold, color: p.textDark)),
          ),
          if (o.deliveryDate > 0)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: p.accentSoft,
                borderRadius: BorderRadius.circular(20),
              ),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(Icons.event_outlined, size: 14, color: p.navyInk),
                const SizedBox(width: 4),
                Text(DateFormat('dd MMM').format(DateTime.fromMillisecondsSinceEpoch(o.deliveryDate)),
                    style: TextStyle(
                        fontSize: AppText.small, fontWeight: FontWeight.bold, color: p.navyInk)),
              ]),
            ),
        ]),
        const SizedBox(height: 4),
        Text(
          '${o.number}  ·  ${o.draft.lines.length} ${Loc.t('items', 'آئٹمز')}'
          '${o.saleInvoice.isNotEmpty ? '  ·  ${o.saleInvoice}' : ''}'
          '${o.note.isNotEmpty ? '\n${o.note}' : ''}',
          style: TextStyle(fontSize: AppText.small, color: p.textMuted),
        ),
        const SizedBox(height: 10),
        Row(children: [
          money(Loc.t('Total', 'کل'), o.total),
          money(Loc.t('Advance', 'ایڈوانس'), o.advance, color: p.teal),
          money(Loc.t('Remaining', 'باقی'), o.remaining, color: o.remaining > 0.009 ? p.red : p.teal, bold: true),
        ]),
        const SizedBox(height: 10),
        Row(children: [
          Expanded(
            child: Builder(
              builder: (ctx) => OutlinedButton.icon(
                onPressed: () => _share(ctx, o),
                icon: const Icon(Icons.share_outlined, size: 18),
                label: Text(Loc.t('Receipt', 'رسید')),
              ),
            ),
          ),
          if (o.isOpen) ...[
            const SizedBox(width: 8),
            Expanded(
              child: FilledButton.icon(
                onPressed: () => _deliver(o),
                icon: const Icon(Icons.local_shipping_outlined, size: 18),
                label: Text(Loc.t('Deliver', 'سامان دیں')),
              ),
            ),
            IconButton(
              tooltip: Loc.t('Cancel order', 'آرڈر منسوخ'),
              onPressed: () => _cancel(o),
              icon: Icon(Icons.cancel_outlined, color: p.red),
            ),
          ],
        ]),
      ]),
    );
  }
}
