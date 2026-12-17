import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../db/expiry_claim_repository.dart';
import '../db/product_repository.dart';
import '../db/supplier_repository.dart';
import '../models/product.dart';
import '../services/barcode_scan.dart';
import '../theme/theme_manager.dart';
import '../utils/barcode_match.dart';
import '../utils/loc.dart';

/// Expiry / Claim wapsi: expire maal supplier ko dena (stock se nikalta hai), katoti %, aur jab supplier
/// maal / paise de to "Settle". Hisaab: lib/db/expiry_claim_repository.dart.
class ExpiryClaimScreen extends StatefulWidget {
  const ExpiryClaimScreen({super.key});

  @override
  State<ExpiryClaimScreen> createState() => _ExpiryClaimScreenState();
}

final NumberFormat _m = NumberFormat('#,##0');
String _rs(double v) => 'Rs ${_m.format(v.round())}';
String _q(double v) => v == v.roundToDouble() ? v.toInt().toString() : v.toStringAsFixed(2);

class _ExpiryClaimScreenState extends State<ExpiryClaimScreen> {
  List<ExpiryClaim> _claims = const [];
  bool _loading = true;
  String? _error;
  bool _showSettled = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final list = await ExpiryClaimRepository.instance.list();
      if (!mounted) return;
      setState(() {
        _claims = list;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = '$e';
        _loading = false;
      });
    }
  }

  void _toast(String s) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(s)));

  Future<void> _newClaim() async {
    final ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (_) => const _NewClaimSheet(),
    );
    if (ok == true) {
      _toast(Loc.t('Claim saved — stock removed', 'کلیم محفوظ — اسٹاک سے نکال دیا'));
      await _load();
    }
  }

  Future<void> _settle(ExpiryClaim c) async {
    final ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _SettleSheet(claim: c),
    );
    if (ok == true) {
      _toast(Loc.t('Claim settled', 'کلیم مکمل'));
      await _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = ThemeManager.palette;
    final pending = _claims.where((c) => !c.settled).toList();
    final settled = _claims.where((c) => c.settled).toList();
    final shown = _showSettled ? settled : pending;
    return Scaffold(
      backgroundColor: p.bg,
      appBar: AppBar(
        backgroundColor: p.navy,
        foregroundColor: Colors.white,
        title: Text(Loc.t('Expiry / Claim', 'ایکسپائری / کلیم')),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _newClaim,
        backgroundColor: p.navy,
        foregroundColor: Colors.white,
        icon: const Icon(Icons.add),
        label: Text(Loc.t('New claim', 'نیا کلیم')),
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 900),
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : _error != null
                  ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(_error!, style: TextStyle(color: p.red))))
                  : RefreshIndicator(
                      onRefresh: _load,
                      child: ListView(padding: const EdgeInsets.fromLTRB(12, 12, 12, 96), children: [
                        Row(children: [
                          Expanded(
                              child: _tile(p, Loc.t('Pending claims', 'باقی کلیم'), '${pending.length}',
                                  sub: _rs(pending.fold(0.0, (a, c) => a + c.expected)), color: p.flatAmberFg)),
                          const SizedBox(width: 10),
                          Expanded(
                              child: _tile(p, Loc.t('Loss (settled)', 'نقصان (مکمل)'),
                                  _rs(settled.fold(0.0, (a, c) => a + c.loss)),
                                  sub: '${settled.length} ${Loc.t('claims', 'کلیم')}', color: p.red)),
                        ]),
                        const SizedBox(height: 10),
                        Text(
                          Loc.t(
                              'Pending amount = what the supplier should return (value − cut). Stock already removed.',
                              'باقی رقم = سپلائر سے جو ملنا ہے (قیمت − کٹوتی)۔ اسٹاک پہلے ہی نکال دیا گیا۔'),
                          style: TextStyle(fontSize: 12.5, color: p.textMuted),
                        ),
                        const SizedBox(height: 8),
                        SegmentedButton<bool>(
                          segments: [
                            ButtonSegment(value: false, label: Text('${Loc.t('Pending', 'باقی')} (${pending.length})')),
                            ButtonSegment(value: true, label: Text('${Loc.t('Settled', 'مکمل')} (${settled.length})')),
                          ],
                          selected: {_showSettled},
                          onSelectionChanged: (s) => setState(() => _showSettled = s.first),
                        ),
                        const SizedBox(height: 8),
                        if (shown.isEmpty)
                          Padding(
                            padding: const EdgeInsets.all(32),
                            child: Text(
                              _showSettled
                                  ? Loc.t('No settled claims yet', 'ابھی کوئی مکمل کلیم نہیں')
                                  : Loc.t('No pending claims. Tap "New claim" when expired goods go back to a supplier.',
                                      'کوئی باقی کلیم نہیں۔ ایکسپائر مال سپلائر کو دیں تو "نیا کلیم" دبائیں۔'),
                              textAlign: TextAlign.center,
                              style: TextStyle(color: p.textMuted),
                            ),
                          ),
                        for (final c in shown) _claimCard(p, c),
                      ]),
                    ),
        ),
      ),
    );
  }

  Widget _tile(AppPalette p, String label, String value, {String? sub, Color? color}) => Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
            color: p.cardWhite, borderRadius: BorderRadius.circular(14), border: Border.all(color: p.border)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label, style: TextStyle(color: p.textMuted, fontSize: 12.5, fontWeight: FontWeight.w600)),
          const SizedBox(height: 4),
          Text(value, style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: color ?? p.textDark)),
          if (sub != null) Text(sub, style: TextStyle(fontSize: 12.5, color: p.textMuted)),
        ]),
      );

  Widget _claimCard(AppPalette p, ExpiryClaim c) {
    final date = DateFormat('dd MMM yyyy').format(DateTime.fromMillisecondsSinceEpoch(c.createdAt));
    final lines = <String>[
      '${_q(c.qty)} ${c.unit}  •  ${Loc.t('value', 'قیمت')} ${_rs(c.value)}',
      '${c.supplier.isEmpty ? Loc.t('No supplier', 'سپلائر نہیں') : c.supplier}  •  ${Loc.t('cut', 'کٹوتی')} ${_q(c.pct)}%  •  $date',
      if (!c.settled) '${Loc.t('To receive', 'ملنا ہے')}: ${_rs(c.expected)}',
      if (c.settled)
        [
          if (c.goodsBackQty > 0) '${Loc.t('Goods back', 'مال واپس')} ${_q(c.goodsBackQty)} ${c.unit}',
          if (c.cashBack > 0) '${Loc.t('Cash', 'پیسے')} ${_rs(c.cashBack)}',
          if (c.writtenOff && c.cashBack <= 0 && c.goodsBackQty <= 0) Loc.t('Nothing received', 'کچھ نہیں ملا'),
          '${Loc.t('Loss', 'نقصان')} ${_rs(c.loss)}',
        ].join('  •  '),
    ];
    return Card(
      elevation: 0,
      color: p.cardWhite,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: p.border)),
      child: ListTile(
        onTap: c.settled ? null : () => _settle(c),
        title: Text(c.productName, style: const TextStyle(fontWeight: FontWeight.w700)),
        subtitle: Text(lines.join('\n'), style: TextStyle(fontSize: 12.5, color: p.textMuted, height: 1.35)),
        trailing: c.settled
            ? Icon(Icons.check_circle, color: p.teal)
            : FilledButton.tonal(onPressed: () => _settle(c), child: Text(Loc.t('Settle', 'مکمل'))),
        isThreeLine: true,
      ),
    );
  }
}

// ------------------------------------------------------------------ naya claim

class _NewClaimSheet extends StatefulWidget {
  const _NewClaimSheet();

  @override
  State<_NewClaimSheet> createState() => _NewClaimSheetState();
}

class _NewClaimSheetState extends State<_NewClaimSheet> {
  List<Product> _products = const [];
  List<String> _suppliers = const [];
  Product? _product;
  final _qty = TextEditingController();
  final _supplier = TextEditingController();
  final _pct = TextEditingController(text: '10');
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    ProductRepository.instance.listAll().then((v) {
      if (mounted) setState(() => _products = v);
    });
    SupplierRepository.instance.listAll().then((v) {
      if (mounted) setState(() => _suppliers = v.map((s) => s.name).where((n) => n.trim().isNotEmpty).toList());
    });
  }

  @override
  void dispose() {
    _qty.dispose();
    _supplier.dispose();
    _pct.dispose();
    super.dispose();
  }

  void _pick(Product p) => setState(() => _product = p);

  double get _qtyVal => double.tryParse(_qty.text.trim()) ?? 0;
  double get _pctVal => (double.tryParse(_pct.text.trim()) ?? 0).clamp(0, 100).toDouble();

  Future<void> _save() async {
    final p = _product;
    if (p == null || _qtyVal <= 0) return;
    setState(() => _busy = true);
    try {
      await ExpiryClaimRepository.instance.create(p, _qtyVal, supplier: _supplier.text, pct: _pctVal);
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        setState(() => _busy = false);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final pal = ThemeManager.palette;
    final p = _product;
    final value = p == null ? 0.0 : movementValue(_qtyVal, p.cost, p.smallestUnitFactor());
    final cut = value * _pctVal / 100;
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 16, 16, MediaQuery.of(context).viewInsets.bottom + 16),
      child: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(Loc.t('New expiry claim', 'نیا ایکسپائری کلیم'),
              style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800)),
          const SizedBox(height: 12),
          Autocomplete<Product>(
            displayStringForOption: (x) => x.name,
            optionsBuilder: (t) => t.text.trim().isEmpty
                ? const Iterable<Product>.empty()
                : _products.where((x) => x.matchesQuery(t.text) || x.barcode == t.text.trim()).take(30),
            onSelected: _pick,
            fieldViewBuilder: (context, ctrl, focus, onSubmit) {
              return TextField(
                controller: ctrl,
                focusNode: focus,
                onChanged: (_) {
                  if (_product != null) setState(() => _product = null);
                },
                decoration: InputDecoration(
                  labelText: Loc.t('Item', 'آئٹم'),
                  border: const OutlineInputBorder(),
                  suffixIcon: BarcodeScan.button(context, (code) {
                    final f = findProductByScan(_products, code);
                    if (f != null) {
                      ctrl.text = f.name;
                      _pick(f);
                    }
                  }),
                ),
              );
            },
          ),
          if (p != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text('${Loc.t('In stock', 'اسٹاک')}: ${p.formatStockBreakdown()}',
                  style: TextStyle(fontSize: 12.5, color: pal.textMuted)),
            ),
          const SizedBox(height: 12),
          TextField(
            controller: _qty,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              labelText: '${Loc.t('Expired quantity', 'ایکسپائر مقدار')}${p == null ? '' : ' (${p.smallestUnitName()})'}',
              border: const OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          Autocomplete<String>(
            optionsBuilder: (t) {
              final q = t.text.trim().toLowerCase();
              if (q.isEmpty) return _suppliers.take(20);
              return _suppliers.where((s) => s.toLowerCase().contains(q)).take(20);
            },
            onSelected: (s) => _supplier.text = s,
            fieldViewBuilder: (context, ctrl, focus, onSubmit) => TextField(
              controller: ctrl,
              focusNode: focus,
              onChanged: (v) => _supplier.text = v,
              decoration: InputDecoration(
                labelText: Loc.t('Supplier / company (optional)', 'سپلائر / کمپنی (اختیاری)'),
                border: const OutlineInputBorder(),
              ),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _pct,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              labelText: Loc.t('Supplier cut %', 'سپلائر کی کٹوتی %'),
              helperText: Loc.t('0 = full value back', '0 = پوری قیمت واپس'),
              border: const OutlineInputBorder(),
            ),
          ),
          if (p != null && _qtyVal > 0) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: pal.flatAmberBg, borderRadius: BorderRadius.circular(12)),
              child: Text(
                '${Loc.t('Value (cost)', 'قیمت (لاگت)')}: ${_rs(value)}\n'
                '${Loc.t('Cut', 'کٹوتی')}: ${_rs(cut)}\n'
                '${Loc.t('To receive', 'ملنا ہے')}: ${_rs(value - cut)}',
                style: const TextStyle(fontWeight: FontWeight.w600, height: 1.4),
              ),
            ),
          ],
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: _busy || p == null || _qtyVal <= 0 ? null : _save,
            icon: const Icon(Icons.save),
            label: Text(Loc.t('Save claim (remove from stock)', 'کلیم محفوظ کریں (اسٹاک سے نکالیں)')),
          ),
        ]),
      ),
    );
  }
}

// ------------------------------------------------------------------ settle

enum _How { goods, cash, nothing }

class _SettleSheet extends StatefulWidget {
  const _SettleSheet({required this.claim});
  final ExpiryClaim claim;

  @override
  State<_SettleSheet> createState() => _SettleSheetState();
}

class _SettleSheetState extends State<_SettleSheet> {
  _How _how = _How.goods;
  late final _qty = TextEditingController(text: _q(widget.claim.qty));
  late final _cash = TextEditingController(text: widget.claim.expected.round().toString());
  bool _toCash = true;
  bool _busy = false;

  @override
  void dispose() {
    _qty.dispose();
    _cash.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final c = widget.claim;
    setState(() => _busy = true);
    try {
      switch (_how) {
        case _How.goods:
          final q = double.tryParse(_qty.text.trim()) ?? 0;
          if (q <= 0) throw StateError(Loc.t('Enter quantity', 'مقدار لکھیں'));
          await ExpiryClaimRepository.instance.settleGoods(c, q);
        case _How.cash:
          final a = double.tryParse(_cash.text.trim()) ?? 0;
          if (a <= 0) throw StateError(Loc.t('Enter amount', 'رقم لکھیں'));
          await ExpiryClaimRepository.instance.settleMoney(c, a, addToCash: _toCash);
        case _How.nothing:
          await ExpiryClaimRepository.instance.settleMoney(c, 0);
      }
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        setState(() => _busy = false);
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('$e'.replaceFirst('Bad state: ', ''))));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.claim;
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 16, 16, MediaQuery.of(context).viewInsets.bottom + 16),
      child: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('${Loc.t('Settle', 'مکمل کریں')}: ${c.productName}',
              style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800)),
          const SizedBox(height: 4),
          Text('${Loc.t('To receive', 'ملنا ہے')}: ${_rs(c.expected)}  (${_q(c.qty)} ${c.unit})'),
          const SizedBox(height: 12),
          SegmentedButton<_How>(
            segments: [
              ButtonSegment(value: _How.goods, label: Text(Loc.t('Goods', 'مال'))),
              ButtonSegment(value: _How.cash, label: Text(Loc.t('Cash', 'پیسے'))),
              ButtonSegment(value: _How.nothing, label: Text(Loc.t('Nothing', 'کچھ نہیں'))),
            ],
            selected: {_how},
            onSelectionChanged: (s) => setState(() => _how = s.first),
          ),
          const SizedBox(height: 12),
          if (_how == _How.goods)
            TextField(
              controller: _qty,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(
                labelText: '${Loc.t('Fresh goods received', 'نیا مال ملا')} (${c.unit})',
                helperText: Loc.t('Added back to stock', 'اسٹاک میں واپس جمع'),
                border: const OutlineInputBorder(),
              ),
            ),
          if (_how == _How.cash) ...[
            TextField(
              controller: _cash,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(labelText: Loc.t('Cash received (Rs)', 'ملے پیسے (روپے)'), border: const OutlineInputBorder()),
            ),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              value: _toCash,
              onChanged: (v) => setState(() => _toCash = v ?? true),
              title: Text(Loc.t('Add to Cash & Bank (cash in)', 'کیش اور بینک میں جمع کریں (کیش آیا)')),
            ),
            Text(
              Loc.t('Supplier cut it from his bill instead of paying cash? Untick this, then in the supplier\'s account use "Adjust balance (no cash)".',
                  'سپلائر نے کیش نہیں دیا بلکہ اپنے بل میں کاٹا؟ یہ ٹک ہٹائیں، پھر سپلائر کے کھاتے میں "بقایا ایڈجسٹ کریں (بغیر کیش)"۔'),
              style: const TextStyle(fontSize: 12.5),
            ),
          ],
          if (_how == _How.nothing)
            Text(Loc.t('Supplier gave nothing — the full value is counted as loss.',
                'سپلائر نے کچھ نہیں دیا — پوری قیمت نقصان میں۔')),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: _busy ? null : _save,
            child: Text(Loc.t('Mark settled', 'مکمل کریں')),
          ),
        ]),
      ),
    );
  }
}
