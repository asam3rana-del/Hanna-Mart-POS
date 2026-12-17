import 'package:flutter/material.dart';

import '../db/supplier_performance_repository.dart';
import '../theme/theme_manager.dart';
import '../utils/loc.dart';
import '../utils/money_format.dart';

/// Supplier Performance: har supplier ka card — khareed, bills, wapsi %, rate ka rujhan, sasta kitne items par,
/// aakhri khareed, baqi. Arsa: 3 mahine / 6 mahine / 1 saal / sab.
class SupplierPerformanceScreen extends StatefulWidget {
  const SupplierPerformanceScreen({super.key});

  @override
  State<SupplierPerformanceScreen> createState() => _SupplierPerformanceScreenState();
}

class _SupplierPerformanceScreenState extends State<SupplierPerformanceScreen> {
  int _months = 3; // 0 = sab
  List<SupplierPerf>? _rows;
  String? _error;

  AppPalette get _p => ThemeManager.palette;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _rows = null;
      _error = null;
    });
    try {
      final now = DateTime.now();
      final since = _months == 0 ? 0 : DateTime(now.year, now.month - _months, now.day).millisecondsSinceEpoch;
      final rows = await SupplierPerformanceRepository.instance.load(sinceMs: since);
      if (mounted) setState(() => _rows = rows);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    }
  }

  String _ago(int? at) {
    if (at == null) return '—';
    final d = DateTime.now().difference(DateTime.fromMillisecondsSinceEpoch(at)).inDays;
    if (d <= 0) return Loc.t('today', 'آج');
    return Loc.t('$d days ago', '$d دن پہلے');
  }

  @override
  Widget build(BuildContext context) {
    final p = _p;
    final rows = _rows;
    return Scaffold(
      backgroundColor: p.bg,
      appBar: AppBar(title: Text(Loc.t('Supplier Performance', 'سپلائر کارکردگی'))),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
          child: Wrap(spacing: 8, runSpacing: 6, children: [
            for (final (m, en, ur) in const [(3, '3 months', '3 ماہ'), (6, '6 months', '6 ماہ'), (12, '1 year', '1 سال'), (0, 'All', 'سب')])
              ChoiceChip(
                label: Text(Loc.t(en, ur)),
                selected: _months == m,
                onSelected: (_) {
                  if (_months == m) return;
                  _months = m;
                  _load();
                },
              ),
          ]),
        ),
        Expanded(
          child: _error != null
              ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(_error!)))
              : rows == null
                  ? const Center(child: CircularProgressIndicator())
                  : rows.isEmpty
                      ? Center(child: Text(Loc.t('No purchases in this period.', 'اس عرصے میں کوئی خریداری نہیں۔')))
                      : RefreshIndicator(
                          onRefresh: _load,
                          child: ListView.builder(
                            padding: const EdgeInsets.fromLTRB(12, 6, 12, 24),
                            itemCount: rows.length + 1,
                            itemBuilder: (_, i) => i == 0 ? _legend(p) : _card(p, rows[i - 1]),
                          ),
                        ),
        ),
      ]),
    );
  }

  Widget _legend(AppPalette p) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 2, 4, 10),
        child: Text(
          Loc.t('Return % high = poor / wrong goods. Rate ▲ = getting costlier. Cheapest = on items bought from 2+ suppliers.',
              'واپسی % زیادہ = خراب / غلط مال۔ ریٹ ▲ = مہنگا ہو رہا ہے۔ سستا = جو آئٹم 2+ سپلائرز سے لیے۔'),
          style: TextStyle(fontSize: 12.5, color: p.textMuted),
        ),
      );

  Widget _fact(AppPalette p, String label, String value, {Color? color}) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: TextStyle(fontSize: 11.5, color: p.textMuted)),
          const SizedBox(height: 2),
          Text(value, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: color ?? p.textDark)),
        ],
      );

  Widget _card(AppPalette p, SupplierPerf s) {
    final ret = s.returnPct;
    final rate = s.rateChangePct;
    final rateText = rate == null
        ? '—'
        : '${rate >= 0.5 ? '▲' : (rate <= -0.5 ? '▼' : '')} ${rate.abs().toStringAsFixed(1)}%'.trim();
    final rateColor = rate == null || rate.abs() < 0.5 ? p.textDark : (rate > 0 ? p.red : p.flatTealFg);
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: p.cardWhite,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: p.border),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(
            child: Text(s.name, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: p.textDark)),
          ),
          Text(rsText(s.purchased), style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: p.navyInk)),
        ]),
        const SizedBox(height: 2),
        Text(
          '${s.bills} ${Loc.t('bills', 'بل')} · ${Loc.t('avg', 'اوسط')} ${rsText(s.avgBill)} · ${s.items} ${Loc.t('items', 'آئٹم')}'
          ' · ${Loc.t('last', 'آخری')}: ${_ago(s.lastPurchaseAt)}',
          style: TextStyle(fontSize: 12.5, color: p.textMuted),
        ),
        const SizedBox(height: 12),
        Row(children: [
          Expanded(
            child: _fact(p, Loc.t('Returns', 'واپسی'), '${ret.toStringAsFixed(1)}%',
                color: ret >= 5 ? p.red : (ret > 0 ? p.amber : p.flatTealFg)),
          ),
          Expanded(child: _fact(p, Loc.t('Rate trend', 'ریٹ کا رجحان'), rateText, color: rateColor)),
          Expanded(
            child: _fact(
              p,
              Loc.t('Cheapest on', 'سستا'),
              s.compared == 0 ? '—' : '${s.cheapest} / ${s.compared}',
              color: s.compared > 0 && s.cheapest * 2 >= s.compared ? p.flatTealFg : null,
            ),
          ),
          Expanded(
            child: _fact(p, Loc.t('To give', 'دینا ہے'), rsText(s.balance), color: s.balance > 0 ? p.red : null),
          ),
        ]),
      ]),
    );
  }
}
