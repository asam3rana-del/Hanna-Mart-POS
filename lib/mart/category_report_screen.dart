import 'package:flutter/material.dart';

import '../theme/theme_manager.dart';
import '../utils/loc.dart';
import '../utils/money_format.dart';
import 'mart_repository.dart';

/// Category (shoba) war sale aur munafa: aaj / 7 din / mahina / pichla mahina.
class CategoryReportScreen extends StatefulWidget {
  const CategoryReportScreen({super.key});

  @override
  State<CategoryReportScreen> createState() => _CategoryReportScreenState();
}

class _CategoryReportScreenState extends State<CategoryReportScreen> {
  int _range = 1; // 0 aaj, 1 is mahine, 2 pichla mahina, 3 7 din
  CategoryReport? _r;

  @override
  void initState() {
    super.initState();
    _load();
  }

  (int, int) get _window {
    final n = DateTime.now();
    switch (_range) {
      case 0:
        return (DateTime(n.year, n.month, n.day).millisecondsSinceEpoch, n.millisecondsSinceEpoch);
      case 2:
        return (DateTime(n.year, n.month - 1, 1).millisecondsSinceEpoch, DateTime(n.year, n.month, 1).millisecondsSinceEpoch - 1);
      case 3:
        return (DateTime(n.year, n.month, n.day - 6).millisecondsSinceEpoch, n.millisecondsSinceEpoch);
      default:
        return (DateTime(n.year, n.month, 1).millisecondsSinceEpoch, n.millisecondsSinceEpoch);
    }
  }

  Future<void> _load() async {
    setState(() => _r = null);
    final (a, b) = _window;
    final r = await MartRepository.instance.categoryReport(a, b);
    if (mounted) setState(() => _r = r);
  }

  @override
  Widget build(BuildContext context) {
    final p = ThemeManager.palette;
    final r = _r;
    final maxAmt = r == null || r.rows.isEmpty ? 1.0 : r.rows.map((x) => x.amount).reduce((a, b) => a > b ? a : b);
    return Scaffold(
      backgroundColor: p.bg,
      appBar: AppBar(title: Text(Loc.t('Category Sale & Profit', 'کیٹیگری سیل اور منافع'))),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
          child: Wrap(spacing: 8, children: [
            for (final (i, en, ur) in const [(0, 'Today', 'آج'), (3, '7 days', '7 دن'), (1, 'This month', 'یہ مہینہ'), (2, 'Last month', 'پچھلا مہینہ')])
              ChoiceChip(
                label: Text(Loc.t(en, ur)),
                selected: _range == i,
                onSelected: (_) {
                  if (_range == i) return;
                  _range = i;
                  _load();
                },
              ),
          ]),
        ),
        Expanded(
          child: r == null
              ? const Center(child: CircularProgressIndicator())
              : r.rows.isEmpty
                  ? Center(child: Text(Loc.t('No sales in this period.', 'اس عرصے میں کوئی سیل نہیں۔')))
                  : ListView(padding: const EdgeInsets.fromLTRB(12, 6, 12, 24), children: [
                      Container(
                        padding: const EdgeInsets.all(14),
                        margin: const EdgeInsets.only(bottom: 12),
                        decoration: BoxDecoration(
                            color: p.cardWhite, borderRadius: BorderRadius.circular(16), border: Border.all(color: p.border)),
                        child: Row(children: [
                          Expanded(child: _big(p, Loc.t('Sale', 'سیل'), rsText(r.amount), p.navyInk)),
                          Expanded(child: _big(p, Loc.t('Profit (before bill discount)', 'منافع (بل ڈسکاؤنٹ سے پہلے)'), rsText(r.profit), p.flatTealFg)),
                          Expanded(child: _big(p, Loc.t('Bill discounts', 'بل ڈسکاؤنٹ'), rsText(r.billDiscount), p.red)),
                        ]),
                      ),
                      for (final c in r.rows)
                        Container(
                          margin: const EdgeInsets.only(bottom: 8),
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                              color: p.cardWhite, borderRadius: BorderRadius.circular(14), border: Border.all(color: p.border)),
                          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                            Row(children: [
                              Expanded(child: Text(c.category, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15))),
                              Text(rsText(c.amount), style: TextStyle(fontWeight: FontWeight.w800, color: p.navyInk)),
                            ]),
                            const SizedBox(height: 6),
                            ClipRRect(
                              borderRadius: BorderRadius.circular(4),
                              child: LinearProgressIndicator(
                                value: maxAmt <= 0 ? 0 : c.amount / maxAmt,
                                minHeight: 6,
                                backgroundColor: p.border,
                                color: p.amber,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              '${Loc.t('profit', 'منافع')} ${rsText(c.profit)} (${c.marginPct.toStringAsFixed(1)}%) · '
                              '${c.bills} ${Loc.t('bills', 'بل')} · ${(r.amount <= 0 ? 0 : c.amount / r.amount * 100).toStringAsFixed(1)}% ${Loc.t('of sale', 'سیل کا')}',
                              style: TextStyle(color: c.profit < 0 ? p.red : p.textMuted, fontSize: 12.5),
                            ),
                          ]),
                        ),
                    ]),
        ),
      ]),
    );
  }

  Widget _big(AppPalette p, String label, String v, Color c) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(label, style: TextStyle(color: p.textMuted, fontSize: 11.5)),
        const SizedBox(height: 2),
        Text(v, style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15, color: c)),
      ]);
}
