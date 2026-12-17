import 'package:flutter/material.dart';

import '../db/estimate_repository.dart';
import '../services/whatsapp_sender.dart' show loadShopHeader;
import '../theme/theme_manager.dart';
import '../utils/estimate_slip.dart';
import '../utils/loc.dart';
import '../utils/slip_pdf_data.dart' show slipDateTime, slipMoney;
import '../widgets/app_ui.dart';
import '../widgets/slip_share.dart';

/// Save kiye hue estimates (quotation). Har ek: PDF / WhatsApp, "Sale banao" (Sale screen par wahi bill), mitao.
/// [pickForSale] = Sale screen se khula => "Sale banao" estimate wapas lautata hai (screen band).
class EstimatesScreen extends StatefulWidget {
  final bool pickForSale;
  const EstimatesScreen({super.key, this.pickForSale = false});

  @override
  State<EstimatesScreen> createState() => _EstimatesScreenState();
}

class _EstimatesScreenState extends State<EstimatesScreen> {
  List<Estimate>? _items;
  String _query = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final all = await EstimateRepository.instance.all();
    if (mounted) setState(() => _items = all);
  }

  Future<void> _share(BuildContext ctx, Estimate e) async {
    final shop = await loadShopHeader();
    if (!ctx.mounted) return;
    await shareSlip(ctx, estimateSlipData(e, shopName: shop.name, shopPhone: shop.phone),
        fallbackText: estimateText(e, shopName: shop.name));
  }

  Future<void> _delete(Estimate e) async {
    final ok = await AppDialogs.confirm(
      context,
      title: Loc.t('Delete estimate?', 'تخمینہ حذف کریں؟'),
      message: '${e.number}  ·  ${slipMoney(e.totals.total)}',
      okLabel: Loc.t('Delete', 'حذف'),
      danger: true,
    );
    if (!ok) return;
    await EstimateRepository.instance.delete(e.id);
    if (!mounted) return;
    AppToast.success(context, Loc.t('Estimate deleted', 'تخمینہ حذف ہو گیا'));
    _load();
  }

  void _makeSale(Estimate e) {
    if (widget.pickForSale) {
      Navigator.of(context).pop(e);
    } else {
      AppToast.show(context,
          Loc.t('Open Sale > Estimate > Make sale', 'سیل کھولیں > تخمینہ > سیل بنائیں'));
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = ThemeManager.palette;
    final q = _query.trim().toLowerCase();
    final list = (_items ?? const <Estimate>[])
        .where((e) => q.isEmpty || e.customerName.toLowerCase().contains(q) || e.number.toLowerCase().contains(q))
        .toList();
    return Scaffold(
      backgroundColor: p.bg,
      appBar: AppBar(title: Text(Loc.t('Estimates', 'تخمینے'))),
      body: _items == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(padding: const EdgeInsets.fromLTRB(14, 12, 14, 24), children: [
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(color: p.accentSoft, borderRadius: BorderRadius.circular(14)),
                child: Row(children: [
                  Icon(Icons.info_outline, color: p.navyInk),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      Loc.t('An estimate does not change stock, khata or cash. When the customer buys, tap "Make sale".',
                          'تخمینے سے اسٹاک، کھاتہ یا کیش نہیں بدلتا۔ جب گاہک خریدے تو "سیل بنائیں" دبائیں۔'),
                      style: TextStyle(color: p.textDark, fontSize: AppText.small),
                    ),
                  ),
                ]),
              ),
              const SizedBox(height: 12),
              if ((_items ?? const []).length > 4)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: TextField(
                    onChanged: (v) => setState(() => _query = v),
                    decoration: InputDecoration(
                      prefixIcon: const Icon(Icons.search),
                      hintText: Loc.t('Customer or estimate no', 'گاہک یا تخمینہ نمبر'),
                    ),
                  ),
                ),
              if (list.isEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 40),
                  child: Column(children: [
                    Icon(Icons.request_quote_outlined, size: 54, color: p.textMuted),
                    const SizedBox(height: 10),
                    Text(
                      Loc.t('No estimates yet. On the Sale screen add items, then tap "Estimate".',
                          'ابھی کوئی تخمینہ نہیں۔ سیل اسکرین پر آئٹمز ڈال کر "تخمینہ" دبائیں۔'),
                      textAlign: TextAlign.center,
                      style: TextStyle(color: p.textMuted),
                    ),
                  ]),
                ),
              for (final e in list) _card(p, e),
            ]),
    );
  }

  Widget _card(AppPalette p, Estimate e) => Container(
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
              child: Text(
                e.customerName.trim().isEmpty ? Loc.t('Walk-in customer', 'عام گاہک') : e.customerName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: AppText.body, fontWeight: FontWeight.bold, color: p.textDark),
              ),
            ),
            Text(slipMoney(e.totals.total),
                style: TextStyle(fontSize: AppText.title, fontWeight: FontWeight.w800, color: p.navyInk)),
          ]),
          const SizedBox(height: 4),
          Text(
            '${e.number}  ·  ${slipDateTime(DateTime.fromMillisecondsSinceEpoch(e.createdAt))}  ·  '
            '${e.draft.lines.length} ${Loc.t('items', 'آئٹمز')}',
            style: TextStyle(fontSize: AppText.small, color: p.textMuted),
          ),
          const SizedBox(height: 10),
          Row(children: [
            Expanded(
              child: Builder(
                builder: (ctx) => OutlinedButton.icon(
                  onPressed: () => _share(ctx, e),
                  icon: const Icon(Icons.share_outlined, size: 18),
                  label: Text(Loc.t('PDF / WhatsApp', 'پی ڈی ایف / واٹس ایپ')),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: FilledButton.icon(
                onPressed: () => _makeSale(e),
                icon: const Icon(Icons.point_of_sale, size: 18),
                label: Text(Loc.t('Make sale', 'سیل بنائیں')),
              ),
            ),
            IconButton(
              tooltip: Loc.t('Delete', 'حذف'),
              onPressed: () => _delete(e),
              icon: Icon(Icons.delete_outline, color: p.red),
            ),
          ]),
        ]),
      );
}
