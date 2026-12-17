import 'package:flutter/material.dart';
import 'package:printing/printing.dart';

import '../db/product_repository.dart';
import '../db/user_repository.dart';
import '../models/product.dart';
import '../services/label_pdf.dart';
import '../theme/theme_manager.dart';
import '../utils/loc.dart';
import '../services/voice_input.dart';

/// Barcode / price sticker print: items chuno, har item ki kitni copies, size (label roll ya A4 sheet), Print.
/// Sticker ka barcode product ka apna ID hai — Sale / Purchase mein camera ya scanner se scan karte hi wahi item.
class LabelPrintScreen extends StatefulWidget {
  const LabelPrintScreen({super.key});

  @override
  State<LabelPrintScreen> createState() => _LabelPrintScreenState();
}

enum _Rate { sale, wholesale, none }

class _LabelPrintScreenState extends State<LabelPrintScreen> {
  List<Product> _all = const [];
  final Map<String, int> _copies = {}; // barcode -> copies (0 / missing = nahi)
  String _query = '';
  final _searchCtrl = TextEditingController(); // mic bola hua naam yahan likhta hai

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }
  LabelSize _size = LabelSize.roll50x25;
  _Rate _rate = _Rate.sale;
  bool _showShop = true;
  String _shop = '';
  bool _loading = true;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final list = await ProductRepository.instance.listAll();
      final shop = await UserRepository.instance.getSetting('shop_name');
      list.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
      if (!mounted) return;
      setState(() {
        _all = list;
        _shop = shop?.trim() ?? '';
        _loading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  double _priceOf(Product p) => switch (_rate) {
        _Rate.sale => p.salePrice,
        _Rate.wholesale => p.wholesalePrice > 0 ? p.wholesalePrice : p.salePrice,
        _Rate.none => 0,
      };

  List<LabelJob> get _jobs => [
        for (final p in _all)
          if ((_copies[p.barcode] ?? 0) > 0) LabelJob(p, _copies[p.barcode]!, _priceOf(p)),
      ];

  void _setCopies(Product p, int n) => setState(() => _copies[p.barcode] = n.clamp(0, 500));

  Future<void> _print() async {
    final jobs = _jobs;
    if (jobs.isEmpty) return;
    setState(() => _busy = true);
    try {
      final bytes = await buildLabelsPdf(jobs, _size, shopName: _showShop ? _shop : '');
      await Printing.layoutPdf(name: 'Hanna Mart stickers', onLayout: (_) async => bytes);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${Loc.t('Could not print', 'پرنٹ نہیں ہو سکا')}: $e')));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = ThemeManager.palette;
    final q = _query.trim();
    final shown = q.isEmpty ? _all : _all.where((x) => x.matchesQuery(q) || x.barcode == q).toList();
    final count = labelCount(_jobs);
    return Scaffold(
      backgroundColor: p.bg,
      appBar: AppBar(
        backgroundColor: p.navy,
        foregroundColor: Colors.white,
        title: Text(Loc.t('Barcode stickers', 'بارکوڈ اسٹیکر')),
        actions: [
          if (_copies.values.any((c) => c > 0))
            TextButton(
              onPressed: () => setState(_copies.clear),
              child: Text(Loc.t('Clear', 'صاف'), style: const TextStyle(color: Colors.white)),
            ),
        ],
      ),
      floatingActionButton: count == 0
          ? null
          : FloatingActionButton.extended(
              onPressed: _busy ? null : _print,
              backgroundColor: p.navy,
              foregroundColor: Colors.white,
              icon: _busy
                  ? const SizedBox(
                      width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                  : const Icon(Icons.print),
              label: Text('${Loc.t('Print', 'پرنٹ')} ($count)'),
            ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 900),
          child: Column(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
              child: Wrap(spacing: 8, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
                for (final s in LabelSize.values)
                  ChoiceChip(
                    label: Text(switch (s) {
                      LabelSize.roll50x25 => Loc.t('Label 50×25 mm', 'لیبل 50×25 ملی میٹر'),
                      LabelSize.roll38x25 => Loc.t('Label 38×25 mm', 'لیبل 38×25 ملی میٹر'),
                      LabelSize.a4Sheet => Loc.t('A4 sheet (24)', 'A4 شیٹ (24)'),
                    }),
                    selected: _size == s,
                    onSelected: (_) => setState(() => _size = s),
                  ),
              ]),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
              child: Wrap(spacing: 8, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
                Text(Loc.t('Rate:', 'ریٹ:'), style: const TextStyle(fontWeight: FontWeight.w700)),
                for (final r in _Rate.values)
                  ChoiceChip(
                    label: Text(switch (r) {
                      _Rate.sale => Loc.t('Sale', 'سیل'),
                      _Rate.wholesale => Loc.t('Wholesale', 'ہول سیل'),
                      _Rate.none => Loc.t('No rate', 'ریٹ نہیں'),
                    }),
                    selected: _rate == r,
                    onSelected: (_) => setState(() => _rate = r),
                  ),
                FilterChip(
                  label: Text(Loc.t('Shop name', 'دکان کا نام')),
                  selected: _showShop,
                  onSelected: (v) => setState(() => _showShop = v),
                ),
              ]),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
              child: TextField(
                controller: _searchCtrl,
                decoration: InputDecoration(
                  hintText: Loc.t('Search item…', 'آئٹم تلاش کریں…'),
                  prefixIcon: const Icon(Icons.search),
                  suffixIcon: VoiceInput.searchMic(context, _searchCtrl, onChanged: (v) => setState(() => _query = v)),
                  isDense: true,
                  filled: true,
                  fillColor: p.fieldFill,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
                ),
                onChanged: (v) => setState(() => _query = v),
              ),
            ),
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : ListView.builder(
                      padding: const EdgeInsets.fromLTRB(8, 4, 8, 90),
                      itemCount: shown.length,
                      itemBuilder: (_, i) {
                        final it = shown[i];
                        final c = _copies[it.barcode] ?? 0;
                        final price = labelPrice(_priceOf(it));
                        return Card(
                          color: c > 0 ? p.flatTealBg : p.cardWhite,
                          elevation: 0,
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12), side: BorderSide(color: p.border)),
                          child: ListTile(
                            dense: true,
                            onTap: () => _setCopies(it, c == 0 ? 1 : c + 1),
                            title: Text(it.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                            subtitle: Text([it.barcode, if (price.isNotEmpty) price].join('  •  '),
                                style: TextStyle(fontSize: 11.5, color: p.textMuted)),
                            trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                              IconButton(
                                visualDensity: VisualDensity.compact,
                                icon: const Icon(Icons.remove_circle_outline),
                                onPressed: c == 0 ? null : () => _setCopies(it, c - 1),
                              ),
                              SizedBox(
                                width: 28,
                                child: Text('$c',
                                    textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w800)),
                              ),
                              IconButton(
                                visualDensity: VisualDensity.compact,
                                icon: const Icon(Icons.add_circle_outline),
                                onPressed: () => _setCopies(it, c + 1),
                              ),
                            ]),
                          ),
                        );
                      },
                    ),
            ),
          ]),
        ),
      ),
    );
  }
}
