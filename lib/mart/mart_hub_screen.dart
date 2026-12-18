import 'package:flutter/material.dart';

import '../services/session.dart';
import '../theme/theme_manager.dart';
import '../utils/loc.dart';
import '../lan/lan_config.dart';
import '../lan/lan_screen.dart';
import 'category_report_screen.dart';
import 'counter_screen.dart';
import 'loyalty_screen.dart';
import 'mart_config.dart';
import 'mart_repository.dart';
import 'offers_screen.dart';
import 'scale_items_screen.dart';

/// Hanna Mart Tools — ek jagah: Counter / Shift band, Offers, Loyalty, Kanda items, Category report, Settings.
class MartHubScreen extends StatefulWidget {
  const MartHubScreen({super.key});

  @override
  State<MartHubScreen> createState() => _MartHubScreenState();
}

class _MartHubScreenState extends State<MartHubScreen> {
  String _counter = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    await MartRepository.instance.loadConfig();
    final c = await MartRepository.instance.myCounterName();
    if (mounted) setState(() => _counter = c);
  }

  Future<void> _open(Widget w) async {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => w));
    if (mounted) _load();
  }

  Widget _tile(AppPalette p, IconData icon, Color bg, Color fg, String title, String sub, Widget screen) => Card(
        elevation: 0,
        margin: const EdgeInsets.only(bottom: 10),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: p.border)),
        color: p.cardWhite,
        child: ListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          leading: Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(12)),
            child: Icon(icon, color: fg),
          ),
          title: Text(title, style: TextStyle(fontWeight: FontWeight.w800, color: p.textDark)),
          subtitle: Text(sub, style: TextStyle(color: p.textMuted, fontSize: 12.5)),
          trailing: Icon(Icons.chevron_right, color: p.textMuted),
          onTap: () => _open(screen),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final p = ThemeManager.palette;
    final admin = Session.isAdmin;
    final am = Session.isAdminOrManager;
    return Scaffold(
      backgroundColor: p.bg,
      appBar: AppBar(title: Text(Loc.t('Mart Tools', 'مارٹ ٹولز'))),
      body: ListView(padding: const EdgeInsets.all(12), children: [
        _tile(
            p,
            Icons.point_of_sale_rounded,
            p.flatAmberBg,
            p.flatAmberFg,
            Loc.t('Counter & Shift Close', 'کاؤنٹر اور شفٹ بند'),
            _counter.isEmpty
                ? Loc.t('Name this counter, close shift, all counters today', 'کاؤنٹر کا نام، شفٹ بند، آج کے سب کاؤنٹر')
                : Loc.t('This counter: $_counter', 'یہ کاؤنٹر: $_counter'),
            const CounterScreen()),
        if (am)
          _tile(p, Icons.local_offer_rounded, p.flatTealBg, p.flatTealFg, Loc.t('Offers & Schemes', 'آفرز اور اسکیمیں'),
              Loc.t('Buy 2 get 1, % off item / category, bill offer', '2 لو 1 مفت، آئٹم / کیٹیگری پر %، بل آفر'), const OffersScreen()),
        if (am)
          _tile(p, Icons.stars_rounded, p.flatPurpleBg, p.flatPurpleFg, Loc.t('Loyalty Points', 'لائلٹی پوائنٹس'),
              Loc.t('Customer points — earn on every bill, use as discount', 'ہر بل پر پوائنٹس، ڈسکاؤنٹ میں استعمال'),
              const LoyaltyScreen()),
        if (am)
          _tile(p, Icons.scale_rounded, p.flatBlueBg, p.flatBlueFg, Loc.t('Scale Items (kanda)', 'کانٹا آئٹمز'),
              Loc.t('Item numbers (PLU) for weighing-scale barcodes', 'کانٹے کے بارکوڈ کے لیے آئٹم نمبر'), const ScaleItemsScreen()),
        if (am)
          _tile(p, Icons.pie_chart_outline_rounded, p.flatPinkBg, p.flatPinkFg, Loc.t('Category Sale & Profit', 'کیٹیگری سیل اور منافع'),
              Loc.t('Which department sells and earns most', 'کون سا شعبہ زیادہ بیچتا اور کماتا ہے'), const CategoryReportScreen()),
        if (admin)
          _tile(
              p,
              Icons.wifi_tethering,
              p.flatBlueBg,
              p.flatBlueFg,
              Loc.t('WiFi Server (counters)', 'WiFi سرور (کاؤنٹر)'),
              LanConfig.mode == 'server'
                  ? Loc.t('This PC is the main server', 'یہ PC مین سرور ہے')
                  : LanConfig.mode == 'client'
                      ? Loc.t('Counter — synced over WiFi', 'کاؤنٹر — WiFi پر سنک')
                      : Loc.t('Counters sync over shop WiFi, even without internet', 'کاؤنٹر دکان کے WiFi پر سنک، انٹرنیٹ کے بغیر بھی'),
              const LanScreen()),
        if (admin)
          _tile(p, Icons.tune_rounded, p.flatCoralBg, p.flatCoralFg, Loc.t('Mart Settings', 'مارٹ سیٹنگز'),
              Loc.t('Fast scan, scale barcode format', 'تیز اسکین، کانٹے کے بارکوڈ کی ترتیب'), const MartSettingsScreen()),
      ]),
    );
  }
}

/// Tez scan + kanda barcode ki ترتیب (admin). Loyalty ki settings Loyalty screen mein.
class MartSettingsScreen extends StatefulWidget {
  const MartSettingsScreen({super.key});

  @override
  State<MartSettingsScreen> createState() => _MartSettingsScreenState();
}

class _MartSettingsScreenState extends State<MartSettingsScreen> {
  MartConfig _c = MartRepository.config.value;
  final _prefix = TextEditingController();
  final _plu = TextEditingController();
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    MartRepository.instance.loadConfig().then((c) {
      if (!mounted) return;
      setState(() {
        _c = c;
        _prefix.text = c.scalePrefixes;
        _plu.text = '${c.scalePluDigits}';
      });
    });
  }

  @override
  void dispose() {
    _prefix.dispose();
    _plu.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final plu = int.tryParse(_plu.text.trim()) ?? 5;
    final next = _c.copyWith(scalePrefixes: _prefix.text.trim(), scalePluDigits: plu.clamp(1, 7));
    final bad = next.prefixes.any((x) => 12 - x.length - next.scalePluDigits < 3);
    if (bad) {
      _toast(Loc.t('Prefix + item digits too long (value needs 3+ digits)', 'پری فکس + آئٹم ہندسے بہت لمبے'));
      return;
    }
    setState(() => _busy = true);
    try {
      await MartRepository.instance.saveConfig(next);
      if (!mounted) return;
      _toast(Loc.t('Saved — all counters get it on sync', 'محفوظ — سنک پر سب کاؤنٹرز پر'));
      Navigator.pop(context);
    } catch (e) {
      _toast('$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _toast(String m) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  @override
  Widget build(BuildContext context) {
    final p = ThemeManager.palette;
    final valueDigits = 12 - (_c.prefixes.isEmpty ? 2 : _c.prefixes.first.length) - (int.tryParse(_plu.text) ?? 5);
    return Scaffold(
      backgroundColor: p.bg,
      appBar: AppBar(title: Text(Loc.t('Mart Settings', 'مارٹ سیٹنگز'))),
      body: ListView(padding: const EdgeInsets.all(14), children: [
        SwitchListTile(
          value: _c.quickScanAdd,
          onChanged: (v) => setState(() => _c = _c.copyWith(quickScanAdd: v)),
          title: Text(Loc.t('Fast scan', 'تیز اسکین'), style: const TextStyle(fontWeight: FontWeight.w700)),
          subtitle: Text(Loc.t('Each barcode scan adds 1 straight to the bill (same item again = qty +1). Off = stops at Qty.',
              'ہر اسکین پر آئٹم 1 سیدھا بل میں (دوبارہ = +1)۔ بند = مقدار پر رکے۔')),
        ),
        const Divider(height: 28),
        Text(Loc.t('Weighing scale (kanda) barcode', 'کانٹے کا بارکوڈ'),
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: p.textDark)),
        const SizedBox(height: 6),
        Text(
          Loc.t('The scale prints a 13-digit label: prefix + item no. + weight/price + check digit. '
              'Set the same format here as in the scale. Empty prefix = off.',
              'کانٹا 13 ہندسوں کا لیبل چھاپتا ہے: پری فکس + آئٹم نمبر + وزن/قیمت + چیک۔ وہی ترتیب یہاں لکھیں۔ خالی = بند۔'),
          style: TextStyle(color: p.textMuted, fontSize: 12.5),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _prefix,
          keyboardType: TextInputType.number,
          decoration: InputDecoration(
              labelText: Loc.t('Prefix (e.g. 21, or 21,22)', 'پری فکس (مثلاً 21)'), border: const OutlineInputBorder()),
          onChanged: (_) => setState(() => _c = _c.copyWith(scalePrefixes: _prefix.text)),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _plu,
          keyboardType: TextInputType.number,
          decoration: InputDecoration(labelText: Loc.t('Item number digits (PLU)', 'آئٹم نمبر کے ہندسے'), border: const OutlineInputBorder()),
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 10),
        SegmentedButton<bool>(
          segments: [
            ButtonSegment(value: true, label: Text(Loc.t('Weight (grams)', 'وزن (گرام)'))),
            ButtonSegment(value: false, label: Text(Loc.t('Price (Rs)', 'قیمت (روپے)'))),
          ],
          selected: {_c.scaleIsWeight},
          onSelectionChanged: (s) => setState(() => _c = _c.copyWith(scaleIsWeight: s.first)),
        ),
        const SizedBox(height: 10),
        Text(
          Loc.t('Value digits: ${valueDigits < 0 ? 0 : valueDigits}. Example: 21 00012 01250 x = item 12, '
              '${_c.scaleIsWeight ? '1.250 kg' : 'Rs 1250'}.',
              'قیمت کے ہندسے: ${valueDigits < 0 ? 0 : valueDigits}۔ مثال: 21 00012 01250 x = آئٹم 12، '
              '${_c.scaleIsWeight ? '1.250 کلو' : 'Rs 1250'}۔'),
          style: TextStyle(color: p.textMuted, fontSize: 12.5),
        ),
        const SizedBox(height: 24),
        FilledButton.icon(
          onPressed: _busy ? null : _save,
          icon: const Icon(Icons.save_outlined),
          label: Text(Loc.t('Save', 'محفوظ کریں')),
        ),
      ]),
    );
  }
}
