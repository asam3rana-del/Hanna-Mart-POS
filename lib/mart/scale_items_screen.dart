import 'package:flutter/material.dart';

import '../db/product_repository.dart';
import '../models/product.dart';
import '../theme/theme_manager.dart';
import '../utils/loc.dart';
import 'scale_barcode.dart';

/// Kanda (weighing scale) wale items ko number (PLU) dena — wahi number kanda mein bhi daalein.
/// Number item ki Search Tag mein `plu12` ki shakal mein jata hai (sync ke saath).
class ScaleItemsScreen extends StatefulWidget {
  const ScaleItemsScreen({super.key});

  @override
  State<ScaleItemsScreen> createState() => _ScaleItemsScreenState();
}

class _ScaleItemsScreenState extends State<ScaleItemsScreen> {
  List<Product>? _all;
  final _q = TextEditingController();
  bool _onlySet = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final ps = await ProductRepository.instance.listAll();
    if (mounted) setState(() => _all = ps);
  }

  void _toast(String m) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  Future<void> _edit(Product p) async {
    final cur = productPlu(p);
    final c = TextEditingController(text: cur?.toString() ?? '');
    final v = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(p.name),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(
            controller: c,
            autofocus: true,
            keyboardType: TextInputType.number,
            decoration: InputDecoration(labelText: Loc.t('Scale item number (PLU)', 'کانٹے کا آئٹم نمبر'), border: const OutlineInputBorder()),
            onSubmitted: (t) => Navigator.pop(ctx, t),
          ),
          const SizedBox(height: 8),
          Text(
            Loc.t('Rate is per ${p.unit}. Weight from the scale is in ${p.unit} (kg).',
                'ریٹ فی ${p.unit} ہے۔ کانٹے کا وزن ${p.unit} (کلو) میں۔'),
            style: TextStyle(color: ThemeManager.palette.textMuted, fontSize: 12.5),
          ),
        ]),
        actions: [
          if (cur != null) TextButton(onPressed: () => Navigator.pop(ctx, ''), child: Text(Loc.t('Remove', 'ہٹائیں'))),
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(Loc.t('Cancel', 'منسوخ'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, c.text), child: Text(Loc.t('Save', 'محفوظ'))),
        ],
      ),
    );
    c.dispose();
    if (v == null) return;
    final n = v.trim().isEmpty ? null : int.tryParse(v.trim());
    if (v.trim().isNotEmpty && (n == null || n <= 0)) {
      _toast(Loc.t('Number only (1, 2, 3 ...)', 'صرف نمبر (1، 2، 3 ...)'));
      return;
    }
    if (n != null) {
      for (final o in _all ?? const <Product>[]) {
        if (o.barcode != p.barcode && productPlu(o) == n) {
          _toast(Loc.t('No. $n is already on "${o.name}"', 'نمبر $n پہلے سے "${o.name}" پر ہے'));
          return;
        }
      }
    }
    try {
      await ProductRepository.instance.setSearchTag(p.barcode, setPluInTag(p.searchTag, n));
      await _load();
    } catch (e) {
      _toast('$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final pal = ThemeManager.palette;
    final q = _q.text.trim().toLowerCase();
    final list = (_all ?? const <Product>[])
        .where((p) => (!_onlySet || productPlu(p) != null) && (q.isEmpty || p.name.toLowerCase().contains(q)))
        .toList()
      ..sort((a, b) {
        final pa = productPlu(a), pb = productPlu(b);
        if (pa != null && pb != null) return pa.compareTo(pb);
        if (pa != null) return -1;
        if (pb != null) return 1;
        return a.name.toLowerCase().compareTo(b.name.toLowerCase());
      });
    return Scaffold(
      backgroundColor: pal.bg,
      appBar: AppBar(title: Text(Loc.t('Scale Items (kanda)', 'کانٹا آئٹمز'))),
      body: _all == null
          ? const Center(child: CircularProgressIndicator())
          : Column(children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
                child: Text(
                  Loc.t('Give each loose item (aloo, daal, chawal ...) a number and enter the SAME number + rate in the scale. '
                      'Scanning the scale label adds the item with its weight.',
                      'ہر کھلے آئٹم (آلو، دال، چاول ...) کو نمبر دیں اور وہی نمبر + ریٹ کانٹے میں ڈالیں۔ کانٹے کا لیبل اسکین ہو تو آئٹم وزن کے ساتھ بل میں۔'),
                  style: TextStyle(color: pal.textMuted, fontSize: 12.5),
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(12),
                child: Row(children: [
                  Expanded(
                    child: TextField(
                      controller: _q,
                      onChanged: (_) => setState(() {}),
                      decoration: InputDecoration(
                          prefixIcon: const Icon(Icons.search), hintText: Loc.t('Search item', 'آئٹم تلاش'), border: const OutlineInputBorder(), isDense: true),
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilterChip(
                    label: Text(Loc.t('Numbered', 'نمبر والے')),
                    selected: _onlySet,
                    onSelected: (v) => setState(() => _onlySet = v),
                  ),
                ]),
              ),
              Expanded(
                child: ListView.builder(
                  itemCount: list.length,
                  itemBuilder: (_, i) {
                    final p = list[i];
                    final plu = productPlu(p);
                    return ListTile(
                      onTap: () => _edit(p),
                      leading: CircleAvatar(
                        backgroundColor: plu == null ? pal.border : pal.flatBlueBg,
                        child: Text(plu?.toString() ?? '—',
                            style: TextStyle(fontWeight: FontWeight.w800, color: plu == null ? pal.textMuted : pal.flatBlueFg)),
                      ),
                      title: Text(p.name),
                      subtitle: Text('Rs ${p.salePrice.toStringAsFixed(0)} / ${p.unit}${p.category.isEmpty ? '' : ' · ${p.category}'}'),
                      trailing: const Icon(Icons.edit_outlined),
                    );
                  },
                ),
              ),
            ]),
    );
  }
}
