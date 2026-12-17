import 'package:flutter/material.dart';

import '../services/session.dart';
import '../theme/theme_manager.dart';
import '../utils/loc.dart';
import '../utils/money_format.dart';
import 'loyalty.dart';
import 'mart_config.dart';
import 'mart_repository.dart';

/// Loyalty: settings (admin) + har gahak ke points.
class LoyaltyScreen extends StatefulWidget {
  const LoyaltyScreen({super.key});

  @override
  State<LoyaltyScreen> createState() => _LoyaltyScreenState();
}

class _LoyaltyScreenState extends State<LoyaltyScreen> {
  MartConfig _c = MartRepository.config.value;
  final _rs = TextEditingController();
  final _val = TextEditingController();
  final _min = TextEditingController();
  final _search = TextEditingController();
  List<(int, String, String, LoyaltyBalance)>? _board;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    for (final c in [_rs, _val, _min, _search]) {
      c.dispose();
    }
    super.dispose();
  }

  static String _n(double v) => v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toString();

  Future<void> _load() async {
    final c = await MartRepository.instance.loadConfig();
    if (!mounted) return;
    setState(() {
      _c = c;
      _rs.text = _n(c.loyaltyRsPerPoint);
      _val.text = _n(c.loyaltyPointValue);
      _min.text = '${c.loyaltyMinRedeem}';
      _board = null;
    });
    if (!c.loyaltyOn) return;
    final b = await MartRepository.instance.loyaltyBoard(c);
    if (mounted) setState(() => _board = b);
  }

  void _toast(String m) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  Future<void> _save() async {
    final rs = double.tryParse(_rs.text.trim()) ?? 0;
    final val = double.tryParse(_val.text.trim()) ?? 0;
    final min = int.tryParse(_min.text.trim()) ?? 0;
    if (rs <= 0 || val <= 0) {
      _toast(Loc.t('Rs per point and point value must be more than 0', 'روپے فی پوائنٹ اور پوائنٹ کی قیمت 0 سے زیادہ'));
      return;
    }
    setState(() => _busy = true);
    try {
      await MartRepository.instance
          .saveConfig(_c.copyWith(loyaltyRsPerPoint: rs, loyaltyPointValue: val, loyaltyMinRedeem: min < 0 ? 0 : min));
      _toast(Loc.t('Saved — all counters get it on sync', 'محفوظ — سنک پر سب کاؤنٹرز پر'));
      await _load();
    } catch (e) {
      _toast('$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _num(TextEditingController c, String label, {bool enabled = true}) => Expanded(
        child: TextField(
          controller: c,
          enabled: enabled,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(labelText: label, border: const OutlineInputBorder(), isDense: true),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final p = ThemeManager.palette;
    final admin = Session.isAdmin;
    final q = _search.text.trim().toLowerCase();
    final board = (_board ?? const <(int, String, String, LoyaltyBalance)>[])
        .where((r) => q.isEmpty || r.$2.toLowerCase().contains(q) || r.$3.contains(q))
        .toList();
    final pct = _c.loyaltyRsPerPoint <= 0 ? 0 : _c.loyaltyPointValue / _c.loyaltyRsPerPoint * 100;
    return Scaffold(
      backgroundColor: p.bg,
      appBar: AppBar(title: Text(Loc.t('Loyalty Points', 'لائلٹی پوائنٹس'))),
      body: ListView(padding: const EdgeInsets.all(14), children: [
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          value: _c.loyaltyOn,
          onChanged: !admin
              ? null
              : (v) async {
                  setState(() => _busy = true);
                  try {
                    await MartRepository.instance.saveConfig(_c.copyWith(loyaltyOn: v));
                    await _load();
                  } finally {
                    if (mounted) setState(() => _busy = false);
                  }
                },
          title: Text(Loc.t('Loyalty points ON', 'لائلٹی پوائنٹس آن'), style: const TextStyle(fontWeight: FontWeight.w800)),
          subtitle: Text(Loc.t('Named customers earn points on every bill; on the Sale screen tap "Use" to take them off the bill.',
              'نام والے گاہک ہر بل پر پوائنٹس کماتے ہیں؛ سیل اسکرین پر "استعمال" دبا کر بل سے کم کریں۔')),
        ),
        const SizedBox(height: 8),
        Row(children: [
          _num(_rs, Loc.t('Rs per 1 point', 'روپے = 1 پوائنٹ'), enabled: admin),
          const SizedBox(width: 8),
          _num(_val, Loc.t('1 point = Rs', '1 پوائنٹ = روپے'), enabled: admin),
          const SizedBox(width: 8),
          _num(_min, Loc.t('Min points to use', 'کم از کم پوائنٹس'), enabled: admin),
        ]),
        const SizedBox(height: 6),
        Text(
          Loc.t('= ${pct.toStringAsFixed(pct < 1 ? 2 : 1)}% back to the customer. Points are worked out from bills (edit / return fixes them by itself).',
              '= گاہک کو ${pct.toStringAsFixed(pct < 1 ? 2 : 1)}% واپس۔ پوائنٹس بلوں سے بنتے ہیں (ایڈٹ / واپسی پر خود ٹھیک)۔'),
          style: TextStyle(color: p.textMuted, fontSize: 12.5),
        ),
        if (admin) ...[
          const SizedBox(height: 10),
          Align(
            alignment: Alignment.centerRight,
            child: FilledButton.icon(
                onPressed: _busy ? null : _save, icon: const Icon(Icons.save_outlined), label: Text(Loc.t('Save', 'محفوظ'))),
          ),
        ],
        const Divider(height: 30),
        if (!_c.loyaltyOn)
          Text(Loc.t('Turn loyalty ON to see customer points.', 'گاہکوں کے پوائنٹس دیکھنے کے لیے آن کریں۔'),
              style: TextStyle(color: p.textMuted))
        else ...[
          TextField(
            controller: _search,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
                prefixIcon: const Icon(Icons.search), hintText: Loc.t('Search customer', 'گاہک تلاش کریں'), border: const OutlineInputBorder(), isDense: true),
          ),
          const SizedBox(height: 10),
          if (_board == null)
            const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator()))
          else if (board.isEmpty)
            Padding(
                padding: const EdgeInsets.all(16),
                child: Text(Loc.t('No points yet.', 'ابھی کوئی پوائنٹس نہیں۔'), style: TextStyle(color: p.textMuted)))
          else
            for (final r in board)
              Card(
                elevation: 0,
                color: p.cardWhite,
                margin: const EdgeInsets.only(bottom: 8),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: BorderSide(color: p.border)),
                child: ListTile(
                  leading: Icon(Icons.stars_rounded, color: p.amber),
                  title: Text(r.$2, style: const TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: Text(
                      '${r.$3.isEmpty ? '' : '${r.$3} · '}${Loc.t('bought', 'خریداری')} ${rsText(r.$4.spent)} · ${Loc.t('earned', 'کمائے')} ${r.$4.earned} · ${Loc.t('used', 'استعمال')} ${r.$4.used}'),
                  trailing: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
                    Text('${r.$4.balance}', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: p.navyInk)),
                    Text(rsText(redeemValue(r.$4.balance, _c)), style: TextStyle(fontSize: 11.5, color: p.textMuted)),
                  ]),
                ),
              ),
        ],
      ]),
    );
  }
}
