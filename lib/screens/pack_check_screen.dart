import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../db/later_goods_repository.dart';
import '../models/pack_check.dart';
import '../models/product.dart';
import '../services/barcode_scan.dart';
import '../theme/theme_manager.dart';
import '../utils/barcode_match.dart';
import '../utils/loc.dart';
import '../utils/sale_cart.dart' show formatQty;

/// "MAAL MILAO": sale ke baad bill ka har item uthate hue tick (ya barcode scan), taake kuch reh na jaye.
/// Upar "9 / 12"; baqi wale upar, ho gaye neeche. Scan: bill mein na ho => laal "Ye item bill mein nahi!",
/// poori qty pehle gin li => "Ziada!". Kisi line par "Baad mein dena" — wo maal customer ke khate par yaad
/// rehta hai (Baqi maal list). Tick is device par yaad rehte hain (screen band ho kar dobara khule to wahi).
class PackCheckScreen extends StatefulWidget {
  final String invoice;
  const PackCheckScreen({super.key, required this.invoice});

  static Future<void> open(BuildContext context, String invoice) => Navigator.of(context)
      .push<void>(MaterialPageRoute(builder: (_) => PackCheckScreen(invoice: invoice)));

  @override
  State<PackCheckScreen> createState() => _PackCheckScreenState();
}

/// Tick yaad rakhna (SharedPreferences): aakhri 30 bills.
class _PackMemory {
  static const _key = 'pack_check_v1';

  static Future<Map<int, double>> load(String invoice) async {
    try {
      final p = await SharedPreferences.getInstance();
      final all = jsonDecode(p.getString(_key) ?? '{}') as Map<String, dynamic>;
      final m = all[invoice];
      if (m is! Map) return {};
      return {for (final e in m.entries) int.parse(e.key as String): (e.value as num).toDouble()};
    } catch (_) {
      return {};
    }
  }

  static Future<void> save(String invoice, Map<int, double> packed) async {
    try {
      final p = await SharedPreferences.getInstance();
      final all = (jsonDecode(p.getString(_key) ?? '{}') as Map<String, dynamic>)..remove(invoice);
      all[invoice] = {for (final e in packed.entries) '${e.key}': e.value};
      while (all.length > 30) {
        all.remove(all.keys.first);
      }
      await p.setString(_key, jsonEncode(all));
    } catch (_) {}
  }
}

class _PackCheckScreenState extends State<PackCheckScreen> {
  PackState? _state;
  List<Product> _products = const [];
  String _customer = '';
  int _createdAt = 0;
  String? _error;
  bool _scanning = false;

  AppPalette get _p => ThemeManager.palette;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final repo = LaterGoodsRepository.instance;
      final lines = await repo.billLines(widget.invoice);
      final info = await repo.billInfo(widget.invoice);
      final packed = await _PackMemory.load(widget.invoice);
      final prods = await repo.productsFor(lines.map((l) => l.barcode));
      if (!mounted) return;
      setState(() {
        _state = PackState(lines, packed);
        _products = [for (final r in prods) Product.fromMap(r)];
        _customer = info?.customer ?? '';
        _createdAt = info?.createdAt ?? 0;
      });
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    }
  }

  void _changed() {
    final s = _state;
    if (s == null) return;
    setState(() {});
    _PackMemory.save(widget.invoice, s.packed);
  }

  void _toast(String m, {Color? bg}) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(m), backgroundColor: bg, duration: const Duration(seconds: 2)));
  }

  Future<void> _scan() async {
    final s = _state;
    if (s == null || _scanning) return;
    _scanning = true;
    try {
      var first = true;
      while (mounted && !s.allDone) {
        if (!first) await Future<void>.delayed(const Duration(milliseconds: 350));
        first = false;
        if (!mounted) break;
        final code = (await BarcodeScan.scan(context))?.trim() ?? '';
        if (code.isEmpty || !mounted) break;
        final barcode = findProductByScan(_products, code)?.barcode ?? code;
        final r = s.scan(barcode);
        _changed();
        if (r.outcome == PackScan.notInBill || r.outcome == PackScan.extra) {
          HapticFeedback.heavyImpact();
          await _warn(
            r.outcome == PackScan.notInBill
                ? Loc.t('This item is NOT on the bill!', 'یہ آئٹم بل میں نہیں ہے!')
                : Loc.t('Extra! "${r.line!.name}" is already complete.', 'زیادہ! "${r.line!.name}" پہلے ہی پورا ہو گیا۔'),
            r.outcome == PackScan.notInBill
                ? Loc.t('Take it out of the bag — or add it to the bill.', 'تھیلے سے نکالیں — یا بل میں ڈالیں۔')
                : Loc.t('Do not give more than the bill.', 'بل سے زیادہ نہ دیں۔'),
          );
          break;
        }
        HapticFeedback.selectionClick();
        final l = r.line!;
        _toast(r.outcome == PackScan.lineDone
            ? '✓ ${l.name}'
            : '${l.name}: ${formatQty(s.packedOf(l))} / ${formatQty(l.toPack)} ${l.unit}');
      }
      if (mounted && s.allDone) _toast(Loc.t('All items matched ✓', 'سارا مال مل گیا ✓'), bg: _p.teal);
    } finally {
      _scanning = false;
    }
  }

  Future<void> _warn(String title, String body) => showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          icon: Icon(Icons.error_outline, color: _p.red, size: 36),
          title: Text(title, textAlign: TextAlign.center),
          content: Text(body, textAlign: TextAlign.center),
          actions: [FilledButton(onPressed: () => Navigator.pop(ctx), child: Text(Loc.t('OK', 'ٹھیک ہے')))],
        ),
      );

  /// "Baad mein dena": kitni qty abhi nahi di (0 = hata do).
  Future<void> _later(PackLine l) async {
    final ctrl = TextEditingController(text: formatQty(l.laterQty > 0 ? l.laterQty : l.qty));
    final v = await showDialog<double>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(Loc.t('Give later', 'بعد میں دینا ہے')),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('${l.name}  ·  ${Loc.t('Bill', 'بل')}: ${formatQty(l.qty)} ${l.unit}'),
          const SizedBox(height: 12),
          TextField(
            controller: ctrl,
            autofocus: true,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
              labelText: Loc.t('Qty not given now', 'ابھی نہیں دی (مقدار)'),
              suffixText: l.unit,
            ),
          ),
          const SizedBox(height: 8),
          Text(Loc.t('It stays on the customer\'s account until given.', 'دینے تک گاہک کے کھاتے پر یاد رہے گا۔'),
              style: TextStyle(fontSize: 12.5, color: _p.textMuted)),
        ]),
        actions: [
          if (l.laterQty > 0)
            TextButton(onPressed: () => Navigator.pop(ctx, 0.0), child: Text(Loc.t('Remove', 'ہٹا دیں'))),
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(Loc.t('Cancel', 'منسوخ'))),
          FilledButton(
            onPressed: () {
              final q = double.tryParse(ctrl.text.trim());
              if (q == null || q.isNaN || q < 0) return;
              Navigator.pop(ctx, q);
            },
            child: Text(Loc.t('Save', 'محفوظ')),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (v == null || !mounted) return;
    try {
      await LaterGoodsRepository.instance.setLater(l.id, v);
      _state?.setLater(l.id, v);
      _changed();
      _toast(v > 0
          ? Loc.t('Saved — give later: ${formatQty(clampLater(v, l.qty))} ${l.unit}',
              'محفوظ — بعد میں دینا: ${formatQty(clampLater(v, l.qty))} ${l.unit}')
          : Loc.t('Removed', 'ہٹا دیا'));
    } catch (e) {
      _toast('$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = _p;
    final s = _state;
    return Scaffold(
      backgroundColor: p.bg,
      appBar: AppBar(
        title: Text(Loc.t('Check items', 'مال ملاؤ')),
        actions: [
          if (s != null && s.packed.isNotEmpty)
            IconButton(
              tooltip: Loc.t('Start again', 'دوبارہ شروع'),
              icon: const Icon(Icons.restart_alt),
              onPressed: () {
                s.packed.clear();
                _changed();
              },
            ),
        ],
      ),
      floatingActionButtonLocation: FloatingActionButtonLocation.centerFloat,
      floatingActionButton: s == null || s.lines.isEmpty || !BarcodeScan.supported
          ? null
          : FloatingActionButton.extended(
              onPressed: _scanning ? null : _scan,
              icon: const Icon(Icons.qr_code_scanner),
              label: Text(Loc.t('Scan to match', 'اسکین کر کے ملاؤ')),
            ),
      body: _error != null
          ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(_error!)))
          : s == null
              ? const Center(child: CircularProgressIndicator())
              : s.lines.isEmpty
                  ? Center(child: Text(Loc.t('No items on this bill.', 'اس بل میں کوئی آئٹم نہیں۔')))
                  : _body(p, s),
    );
  }

  Widget _body(AppPalette p, PackState s) {
    final remaining = s.remaining;
    final done = [for (final l in s.lines) if (s.isDone(l)) l];
    final all = s.allDone;
    final when = _createdAt == 0 ? '' : DateFormat('dd/MM/yyyy  hh:mm a').format(DateTime.fromMillisecondsSinceEpoch(_createdAt));
    return ListView(padding: const EdgeInsets.fromLTRB(14, 12, 14, 110), children: [
      Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: all ? p.flatTealBg : p.cardWhite,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: all ? p.flatTealFg : p.border),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(
            '${Loc.t('Bill', 'بل')} ${widget.invoice}${_customer.isEmpty ? '' : '  ·  $_customer'}',
            style: TextStyle(fontSize: 12.5, color: p.textMuted),
          ),
          if (when.isNotEmpty) Text(when, style: TextStyle(fontSize: 12.5, color: p.textMuted)),
          const SizedBox(height: 10),
          Row(children: [
            Expanded(
              child: Text(
                all
                    ? Loc.t('All items matched ✓', 'سارا مال مل گیا ✓')
                    : Loc.t('${remaining.length} item(s) left', '${remaining.length} آئٹم باقی'),
                style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: all ? p.flatTealFg : p.textDark),
              ),
            ),
            Text('${s.doneCount} / ${s.lines.length}',
                style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: all ? p.flatTealFg : p.textDark)),
          ]),
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: s.lines.isEmpty ? 1 : s.doneCount / s.lines.length,
              minHeight: 7,
              color: all ? p.flatTealFg : p.accent,
              backgroundColor: p.border,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            Loc.t('Tap an item when you put it in the bag. Long-press: give later.',
                'آئٹم تھیلے میں ڈالیں تو ٹیپ کریں۔ دیر تک دبائیں: بعد میں دینا۔'),
            style: TextStyle(fontSize: 12.5, color: p.textMuted),
          ),
        ]),
      ),
      if (remaining.isNotEmpty) ...[
        _label(p, Loc.t('LEFT', 'باقی'), p.red),
        for (final l in remaining) _tile(p, s, l),
      ],
      if (done.isNotEmpty) ...[
        _label(p, Loc.t('DONE', 'ہو گئے'), p.flatTealFg),
        for (final l in done) _tile(p, s, l),
      ],
      if (all)
        Padding(
          padding: const EdgeInsets.only(top: 16),
          child: FilledButton.icon(
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
            onPressed: () => Navigator.of(context).pop(),
            icon: const Icon(Icons.check),
            label: Text(Loc.t('Done', 'مکمل')),
          ),
        ),
    ]);
  }

  Widget _label(AppPalette p, String t, Color c) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 18, 4, 8),
        child: Text(t, style: TextStyle(fontSize: 11.5, letterSpacing: 1.3, fontWeight: FontWeight.w800, color: c)),
      );

  Widget _tile(AppPalette p, PackState s, PackLine l) {
    final done = s.isDone(l);
    final got = s.packedOf(l);
    final partial = !done && got > 0;
    final allLater = l.toPack <= 0;
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: p.cardWhite,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: done ? p.flatTealFg.withValues(alpha: 0.5) : p.border),
      ),
      child: ListTile(
        contentPadding: const EdgeInsets.fromLTRB(8, 4, 4, 4),
        minVerticalPadding: 10,
        onTap: allLater
            ? () => _later(l)
            : () {
                HapticFeedback.selectionClick();
                s.toggle(l.id);
                _changed();
              },
        onLongPress: () => _later(l),
        leading: Icon(
          done ? Icons.check_circle : (partial ? Icons.timelapse : Icons.radio_button_unchecked),
          size: 30,
          color: done ? p.flatTealFg : (partial ? p.amber : p.textMuted),
        ),
        title: Text(
          l.name,
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w700,
            color: p.textDark,
            decoration: done && !allLater ? TextDecoration.lineThrough : null,
            decorationColor: p.textMuted,
          ),
        ),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Wrap(spacing: 8, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
            Text(
              partial
                  ? '${formatQty(got)} / ${formatQty(l.toPack)} ${l.unit}'
                  : '${formatQty(l.toPack)} ${l.unit}',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: p.navyInk),
            ),
            if (l.laterQty > 0)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(color: p.flatAmberBg, borderRadius: BorderRadius.circular(10)),
                child: Text(
                  '${Loc.t('Give later', 'بعد میں')}: ${formatQty(l.laterQty)} ${l.unit}',
                  style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: p.flatAmberFg),
                ),
              ),
          ]),
        ),
        trailing: IconButton(
          tooltip: Loc.t('Give later', 'بعد میں دینا'),
          icon: Icon(Icons.schedule_send_outlined, color: l.laterQty > 0 ? p.flatAmberFg : p.textMuted),
          onPressed: () => _later(l),
        ),
      ),
    );
  }
}
