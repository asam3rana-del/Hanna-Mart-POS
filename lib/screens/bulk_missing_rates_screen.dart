import 'package:flutter/material.dart';

import '../db/items_repository.dart' show filterProducts;
import '../db/product_repository.dart';
import '../models/product.dart';
import '../utils/input_validation.dart';
import '../utils/loc.dart';
import '../widgets/rate_margin_dialog.dart';
import '../theme/theme_manager.dart';
import '../widgets/app_ui.dart';
import '../services/voice_input.dart';

/// Mirrors BulkMissingRatesActivity.kt — un products ki queue jin ka Retail ya
/// Wholesale rate abhi 0 hai. Ek waqt mein ek: dono field pehle se bhari (jo set hai),
/// jo kam hai woh bhar kar Save & Next. Har rate ke oopar unit chips: us unit mein rate
/// likhein, save par PRIMARY unit mein convert (toPrimaryUnitRate) hota hai.
/// Kotlin ki tarah dono fields save hoti hain (set wali mein typo bhi theek ho sakta hai).
/// "All products" par toggle karein to sab products (search ke saath) mein se kisi ka bhi Retail/Wholesale/
/// Shopkeeper rate set kar sakte hain. Rate cost se kam ho to save se pehle "Save anyway?" poochta hai.
class BulkMissingRatesScreen extends StatefulWidget {
  const BulkMissingRatesScreen({super.key});

  @override
  State<BulkMissingRatesScreen> createState() => _BulkMissingRatesScreenState();
}

class _BulkMissingRatesScreenState extends State<BulkMissingRatesScreen> {
  final _retail = TextEditingController();
  final _wholesale = TextEditingController();
  final _shopkeeper = TextEditingController();
  final _searchCtrl = TextEditingController();
  List<Product> _source = []; // DB se load (missing-only ya sab)
  List<Product> _queue = []; // _source (all mode mein search se filtered)
  bool _showAll = false;
  String _query = '';
  int _total = 0;
  bool _loading = true;
  bool _saving = false;
  String _retailUnit = '';
  String _wholesaleUnit = '';
  String _shopkeeperUnit = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _retail.dispose();
    _wholesale.dispose();
    _shopkeeper.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final list = _showAll
          ? await ProductRepository.instance.listAll()
          : await ProductRepository.instance.withMissingRates();
      if (!mounted) return;
      _source = list;
      _applyFilter();
      setState(() => _loading = false);
    } catch (e) {
      if (!mounted) return;
      setState(() => _loading = false);
      _toast(Loc.t('Could not load products: $e', 'پروڈکٹس لوڈ نہیں ہو سکیں: $e'));
    }
  }

  /// All mode mein search lagao (naam/tag/barcode); missing mode mein poori queue.
  void _applyFilter() {
    final list = _showAll ? filterProducts(_source, _query) : _source;
    setState(() {
      _queue = list;
      _total = list.length;
    });
    _fillCurrent();
  }

  void _setMode(bool all) {
    if (all == _showAll) return;
    setState(() {
      _showAll = all;
      _loading = true;
      _query = '';
      _searchCtrl.clear();
    });
    _load();
  }

  void _skip() {
    if (_queue.isEmpty) return;
    setState(() => _queue = _queue.sublist(1));
    _fillCurrent();
  }

  void _toast(String m) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));
  }

  static String trimNum(double v) => v == 0.0 ? '' : (v == v.truncateToDouble() ? v.toInt().toString() : v.toString());

  static String formatConvertedRate(double v) {
    if (v <= 0.0) return '';
    final rounded = (v * 100).round() / 100.0;
    return rounded == rounded.truncateToDouble() ? rounded.toInt().toString() : rounded.toStringAsFixed(2);
  }

  static List<String> unitOptionsFor(Product p) {
    final opts = <String>[p.unit];
    if (p.secondaryUnit.trim().isNotEmpty) opts.add(p.secondaryUnit);
    if (p.tertiaryUnit.trim().isNotEmpty) opts.add(p.tertiaryUnit);
    final seen = <String>{};
    return opts.where(seen.add).toList(); // distinct
  }

  /// Rates hamesha primary unit par store hote hain, is liye har product primary chip se shuru.
  void _fillCurrent() {
    if (_queue.isEmpty) return;
    final p = _queue.first;
    setState(() {
      _retailUnit = p.unit;
      _wholesaleUnit = p.unit;
      _shopkeeperUnit = p.unit;
      _retail.text = trimNum(p.salePrice);
      _wholesale.text = trimNum(p.wholesalePrice);
      _shopkeeper.text = trimNum(p.shopkeeperPrice);
    });
  }

  void _switchUnit(Product p, TextEditingController c, String from, String to, void Function(String) set) {
    if (from == to) return;
    final typed = double.tryParse(c.text.trim()) ?? 0.0;
    if (typed > 0) {
      final primary = p.toPrimaryUnitRate(typed, from);
      c.text = formatConvertedRate(p.fromPrimaryUnitRate(primary, to));
      c.selection = TextSelection(baseOffset: 0, extentOffset: c.text.length);
    }
    setState(() => set(to));
  }

  /// Purchase bills par likhe rate/cost se wo products bharo jin ka product-level rate 0 hai.
  Future<void> _fillFromPurchases() async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      final plan = await ProductRepository.instance.planFillFromPurchases();
      if (!mounted) return;
      if (plan.isEmpty) {
        _toast(Loc.t('No purchase bill has rates for these products', 'ان پروڈکٹس کے لیے کسی خریداری بل پر ریٹ درج نہیں'));
        return;
      }
      final sample = plan.take(8).map((f) {
        final parts = <String>[
          if (f.cost != null) '${Loc.t('cost', 'لاگت')} ${formatConvertedRate(f.cost!)}',
          if (f.salePrice != null) '${Loc.t('retail', 'خوردہ')} ${formatConvertedRate(f.salePrice!)}',
          if (f.wholesalePrice != null) '${Loc.t('wholesale', 'ہول سیل')} ${formatConvertedRate(f.wholesalePrice!)}',
        ];
        return '• ${f.product.name}: ${parts.join(', ')}';
      }).join('\n');
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(Loc.t('Fill from purchases?', 'خریداری سے بھریں؟')),
          content: SingleChildScrollView(
            child: Text(Loc.t(
                '${plan.length} products ka 0 rate/cost sab se nayi purchase bill se bhara jayega (jo pehle se set hai wo nahi badlega):\n\n$sample${plan.length > 8 ? '\n…' : ''}',
                '${plan.length} پروڈکٹس کا 0 ریٹ/لاگت سب سے نئی خریداری بل سے بھری جائے گی (جو پہلے سے سیٹ ہے وہ نہیں بدلے گا):\n\n$sample${plan.length > 8 ? '\n…' : ''}')),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(Loc.t('Cancel', 'منسوخ کریں'))),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(Loc.t('Fill', 'بھریں'))),
          ],
        ),
      );
      if (ok != true) return;
      final n = await ProductRepository.instance.applyFillFromPurchases(plan);
      await _load();
      if (!mounted) return;
      _toast(Loc.t('Done: $n products updated', 'مکمل: $n پروڈکٹس اپڈیٹ ہوئیں'));
    } catch (e) {
      if (mounted) _toast(Loc.t('Could not fill: $e', 'بھرا نہیں جا سکا: $e'));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _saveAndNext() async {
    if (_queue.isEmpty || _saving) return;
    final current = _queue.first;
    final r = parseMoneyOrWarn(context, _retail.text, 'Retail Price', 'خوردہ قیمت');
    if (r == null) return;
    final w = parseMoneyOrWarn(context, _wholesale.text, 'Wholesale Price', 'ہول سیل قیمت');
    if (w == null) return;
    final sk = parseMoneyOrWarn(context, _shopkeeper.text, 'Shopkeeper Price', 'دکاندار قیمت');
    if (sk == null) return;
    final retail = r > 0 ? current.toPrimaryUnitRate(r, _retailUnit) : 0.0;
    final wholesale = w > 0 ? current.toPrimaryUnitRate(w, _wholesaleUnit) : 0.0;
    // Shopkeeper rate optional hai: khali/0 = set nahi => bill par wholesale rate lagta hai.
    final shopkeeper = sk > 0 ? current.toPrimaryUnitRate(sk, _shopkeeperUnit) : 0.0;
    if (!await confirmBelowCost(context, product: current, retail: retail, wholesale: wholesale, shopkeeper: shopkeeper)) return;
    if (!mounted) return;
    setState(() => _saving = true);
    try {
      await ProductRepository.instance
          .setRates(current.barcode, salePrice: retail, wholesalePrice: wholesale, shopkeeperPrice: shopkeeper);
      if (!mounted) return;
      // Search badalne par ye product purani value se na aaye: _source mein bhi update.
      final updated = current.copyWith(salePrice: retail, wholesalePrice: wholesale, shopkeeperPrice: shopkeeper);
      _source = [for (final x in _source) x.barcode == current.barcode ? updated : x];
      setState(() => _queue = _queue.sublist(1));
      _fillCurrent();
    } catch (e) {
      _toast(Loc.t('Could not save: $e', 'محفوظ نہیں ہو سکا: $e'));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _unitChips(Product p, TextEditingController c, String selected, void Function(String) set) {
    final opts = unitOptionsFor(p);
    if (opts.length < 2) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 6, bottom: 8),
      child: Wrap(spacing: 8, runSpacing: 8, children: [
        for (final u in opts)
          InkWell(
            borderRadius: BorderRadius.circular(30),
            onTap: () => _switchUnit(p, c, selected, u, set),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 10),
              decoration: BoxDecoration(
                color: u == selected ? ThemeManager.palette.teal : ThemeManager.palette.cardWhite,
                borderRadius: BorderRadius.circular(30),
                border: Border.all(color: ThemeManager.palette.teal),
              ),
              child: Text(u, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold, color: u == selected ? Colors.white : ThemeManager.palette.teal)),
            ),
          ),
      ]),
    );
  }

  Widget _rateField(String label, bool missing, Product p, TextEditingController c, String unit, void Function(String) set,
          {String? hint}) =>
      Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Text(label, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold, color: ThemeManager.palette.textMuted))),
          if (missing)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              decoration: BoxDecoration(color: ThemeManager.palette.amber, borderRadius: BorderRadius.circular(8)),
              child: Text(Loc.t('MISSING', 'غائب'), style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.bold, color: Colors.white)),
            ),
        ]),
        if (hint != null)
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Text(hint, style: TextStyle(fontSize: 10.5, color: ThemeManager.palette.textMuted)),
          ),
        _unitChips(p, c, unit, set),
        Container(
          margin: const EdgeInsets.only(top: 2),
          padding: const EdgeInsets.symmetric(horizontal: 16),
          decoration: BoxDecoration(
            color: ThemeManager.palette.fieldFill,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: ThemeManager.palette.border),
          ),
          child: TextField(
            controller: c,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            onTap: () => c.selection = TextSelection(baseOffset: 0, extentOffset: c.text.length),
            style: TextStyle(fontSize: 16, color: ThemeManager.palette.textDark),
            decoration: const InputDecoration(border: InputBorder.none, hintText: '0.00'),
          ),
        ),
      ]);

  Widget _costPanel(Product p) {
    Widget row(String l, String v, {bool bold = false}) => Row(children: [
          Expanded(child: Text(l, style: TextStyle(fontSize: 12.5, color: ThemeManager.palette.textMuted))),
          Text(v, style: TextStyle(fontSize: 12.5, fontWeight: bold ? FontWeight.bold : FontWeight.normal, color: ThemeManager.palette.textDark)),
        ]);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: ThemeManager.palette.fieldFill,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: ThemeManager.palette.border),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        row(Loc.t('Purchase Rate (Cost)', 'خریداری ریٹ (لاگت)'), 'Rs ${p.cost.toStringAsFixed(2)} / ${p.unit}', bold: true),
        const SizedBox(height: 6),
        row(Loc.t('Primary Unit', 'بنیادی یونٹ'), p.unit),
        if (p.secondaryUnit.trim().isNotEmpty) ...[
          const SizedBox(height: 4),
          row(Loc.t('Secondary Unit', 'ثانوی یونٹ'),
              p.secondaryUnit + (p.secondaryUnitQty > 0 ? ' (1 ${p.unit} = ${trimNum(p.secondaryUnitQty)} ${p.secondaryUnit})' : '')),
        ],
        if (p.tertiaryUnit.trim().isNotEmpty) ...[
          const SizedBox(height: 4),
          row(Loc.t('Tertiary Unit', 'تیسرا یونٹ'),
              p.tertiaryUnit + (p.tertiaryUnitQty > 0 ? ' (1 ${p.secondaryUnit.trim().isNotEmpty ? p.secondaryUnit : p.unit} = ${trimNum(p.tertiaryUnitQty)} ${p.tertiaryUnit})' : '')),
        ],
        Padding(
          padding: const EdgeInsets.only(top: 10),
          child: Text(
            unitOptionsFor(p).length > 1
                ? Loc.t('Tap a unit chip above Retail/Wholesale/Shopkeeper to enter that rate in whichever unit is easiest — it converts automatically.',
                    'خوردہ/ہول سیل/دکاندار کے اوپر یونٹ چپ دبائیں اور جس یونٹ میں آسان ہو ریٹ لکھیں — خود بخود تبدیل ہو جاتا ہے۔')
                : Loc.t('Enter Retail/Wholesale/Shopkeeper below per ${p.unit} (the primary unit).',
                    'خوردہ/ہول سیل/دکاندار نیچے فی ${p.unit} (بنیادی یونٹ) لکھیں۔'),
            style: TextStyle(fontSize: 11.5, color: ThemeManager.palette.textMuted),
          ),
        ),
      ]),
    );
  }

  Widget _header() => Container(
        margin: const EdgeInsets.only(bottom: 20),
        padding: const EdgeInsets.fromLTRB(8, 18, 22, 20),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(22),
          gradient: LinearGradient(colors: [ThemeManager.palette.navy, ThemeManager.palette.navyLight]),
        ),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          IconButton(icon: const Icon(Icons.arrow_back, color: Colors.white), onPressed: () => Navigator.of(context).maybePop()),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(Loc.t('Missing Rates', 'غائب ریٹ'),
                    style: const TextStyle(color: Colors.white, fontSize: 19, fontWeight: FontWeight.bold)),
              ),
              const SizedBox(height: 6),
              Text(
                Loc.t("Only products missing a Retail or Wholesale rate show up here. Fill in what's missing and tap Save & Next — one product at a time, no spreadsheet needed.",
                    'یہاں صرف وہ پروڈکٹس آتی ہیں جن کا خوردہ یا ہول سیل ریٹ نہیں۔ جو کم ہو بھریں اور Save & Next دبائیں — ایک وقت میں ایک پروڈکٹ۔'),
                style: TextStyle(color: ThemeManager.palette.headerSubtitleColor, fontSize: 12.5),
              ),
            ]),
          ),
        ]),
      );

  Widget _card(Product p) {
    final done = _total - _queue.length;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Padding(
        padding: const EdgeInsets.only(left: 4, bottom: 10),
        child: Text('${done + 1} ${Loc.t('of', 'از')} $_total', style: TextStyle(fontSize: 12.5, color: ThemeManager.palette.textMuted)),
      ),
      Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          color: ThemeManager.palette.cardWhite,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: ThemeManager.palette.border),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(p.name, style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: ThemeManager.palette.textDark)),
          Padding(
            padding: const EdgeInsets.only(top: 3),
            child: Text(p.category.isEmpty ? 'General' : p.category, style: TextStyle(fontSize: 12.5, color: ThemeManager.palette.textMuted)),
          ),
          const SizedBox(height: 12),
          _costPanel(p),
          const SizedBox(height: 16),
          _rateField(Loc.t('RETAIL RATE (SALE PRICE)', 'خوردہ ریٹ (سیل پرائس)'), p.salePrice <= 0, p, _retail, _retailUnit,
              (u) => _retailUnit = u),
          const SizedBox(height: 16),
          _rateField(Loc.t('WHOLESALE RATE', 'ہول سیل ریٹ'), p.wholesalePrice <= 0, p, _wholesale, _wholesaleUnit,
              (u) => _wholesaleUnit = u),
          const SizedBox(height: 16),
          _rateField(Loc.t('SHOPKEEPER RATE (OPTIONAL)', 'دکاندار ریٹ (اختیاری)'), false, p, _shopkeeper, _shopkeeperUnit,
              (u) => _shopkeeperUnit = u,
              hint: Loc.t('Lowest-margin rate. Leave empty = Wholesale rate is used.',
                  'سب سے کم مارجن ریٹ۔ خالی چھوڑیں = ہول سیل ریٹ لگے گا۔')),
          const SizedBox(height: 18),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: AppBrand.primary,
                padding: const EdgeInsets.symmetric(vertical: 20),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              ),
              onPressed: _saving ? null : _saveAndNext,
              icon: const Icon(Icons.save, size: 18),
              label: Text(Loc.t('SAVE & NEXT', 'محفوظ کریں اور اگلا'), style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
            ),
          ),
          if (_showAll)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: SizedBox(
                width: double.infinity,
                child: TextButton(
                  onPressed: _saving ? null : _skip,
                  child: Text(Loc.t('SKIP (no change)', 'چھوڑیں (بغیر تبدیلی)')),
                ),
              ),
            ),
        ]),
      ),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: ThemeManager.palette.bg,
      body: SafeArea(
        child: ListView(padding: const EdgeInsets.all(14), children: [
          _header(),
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Wrap(spacing: 8, children: [
              ChoiceChip(
                  label: Text(Loc.t('Missing only', 'صرف غائب')),
                  selected: !_showAll,
                  onSelected: (_) => _setMode(false)),
              ChoiceChip(
                  label: Text(Loc.t('All products', 'تمام پروڈکٹس')),
                  selected: _showAll,
                  onSelected: (_) => _setMode(true)),
            ]),
          ),
          if (_showAll)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: TextField(
                controller: _searchCtrl,
                onChanged: (v) {
                  _query = v;
                  _applyFilter();
                },
                decoration: InputDecoration(
                  hintText: Loc.t('Search product…', 'پروڈکٹ تلاش کریں…'),
                  prefixIcon: const Icon(Icons.search),
                  suffixIcon: VoiceInput.searchMic(context, _searchCtrl, onChanged: (v) {
                    _query = v;
                    _applyFilter();
                  }),
                  filled: true,
                  fillColor: ThemeManager.palette.fieldFill,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                ),
              ),
            ),
          if (!_loading && !_showAll)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: OutlinedButton.icon(
                onPressed: _saving ? null : _fillFromPurchases,
                icon: const Icon(Icons.auto_fix_high, size: 18),
                label: Text(Loc.t('Fill from purchase bills', 'خریداری بلز سے بھریں')),
              ),
            ),
          if (_loading)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 40),
              child: Center(child: Text(Loc.t('Loading…', 'لوڈ ہو رہا ہے…'), style: TextStyle(color: ThemeManager.palette.textMuted))),
            )
          else if (_queue.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 60),
              child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                Text(
                    _showAll
                        ? Loc.t('No more products', 'مزید پروڈکٹس نہیں')
                        : Loc.t('Every product has both rates set', 'ہر پروڈکٹ کے دونوں ریٹ سیٹ ہیں'),
                    style: TextStyle(fontSize: 14, color: ThemeManager.palette.textMuted)),
                const SizedBox(width: 6),
                Icon(Icons.check, size: 16, color: ThemeManager.palette.teal),
              ]),
            )
          else
            _card(_queue.first),
        ]),
      ),
    );
  }
}
