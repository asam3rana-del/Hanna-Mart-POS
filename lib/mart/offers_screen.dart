import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../db/product_repository.dart';
import '../models/product.dart';
import '../theme/theme_manager.dart';
import '../utils/loc.dart';
import 'mart_repository.dart';
import 'offers.dart';

/// Offers / schemes ki list: chalu / band, edit, delete. Sale screen par khud lagte hain (sirf retail bill).
class OffersScreen extends StatefulWidget {
  const OffersScreen({super.key});

  @override
  State<OffersScreen> createState() => _OffersScreenState();
}

class _OffersScreenState extends State<OffersScreen> {
  List<MartOffer>? _list;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final l = await MartRepository.instance.offers();
    if (mounted) setState(() => _list = l);
  }

  Future<void> _edit([MartOffer? o]) async {
    final saved = await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => OfferEditScreen(offer: o)));
    if (saved == true) _load();
  }

  Future<void> _delete(MartOffer o) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(Loc.t('Delete offer?', 'آفر ختم کریں؟')),
        content: Text(o.name.isEmpty ? o.describe() : o.name),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(Loc.t('Cancel', 'منسوخ'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(Loc.t('Delete', 'ختم'))),
        ],
      ),
    );
    if (ok != true) return;
    await MartRepository.instance.deleteOffer(o);
    _load();
  }

  String _dates(MartOffer o) {
    final f = DateFormat('d MMM');
    if (o.from <= 0 && o.to <= 0) return Loc.t('No end date', 'کوئی آخری تاریخ نہیں');
    final a = o.from > 0 ? f.format(DateTime.fromMillisecondsSinceEpoch(o.from)) : '…';
    final b = o.to > 0 ? f.format(DateTime.fromMillisecondsSinceEpoch(o.to)) : '…';
    return '$a – $b';
  }

  @override
  Widget build(BuildContext context) {
    final p = ThemeManager.palette;
    final list = _list;
    final now = DateTime.now().millisecondsSinceEpoch;
    return Scaffold(
      backgroundColor: p.bg,
      appBar: AppBar(title: Text(Loc.t('Offers & Schemes', 'آفرز اور اسکیمیں'))),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _edit(),
        icon: const Icon(Icons.add),
        label: Text(Loc.t('New offer', 'نئی آفر')),
      ),
      body: list == null
          ? const Center(child: CircularProgressIndicator())
          : list.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(
                      Loc.t('No offers yet. Tap "New offer" — e.g. Buy 2 get 1 free, 10% off on Soap, Rs 100 off on Rs 3000 bill.',
                          'ابھی کوئی آفر نہیں۔ "نئی آفر" دبائیں — مثلاً 2 لو 1 مفت، صابن پر 10%، 3000 کے بل پر 100 کم۔'),
                      textAlign: TextAlign.center,
                    ),
                  ),
                )
              : ListView(padding: const EdgeInsets.fromLTRB(12, 10, 12, 90), children: [
                  Text(
                    Loc.t('Offers apply by themselves on retail bills (not wholesale / edit). They sync to all counters.',
                        'آفرز ریٹیل بل پر خود لگتی ہیں (ہول سیل / ایڈٹ پر نہیں)۔ سب کاؤنٹرز پر سنک۔'),
                    style: TextStyle(color: p.textMuted, fontSize: 12.5),
                  ),
                  const SizedBox(height: 10),
                  for (final o in list)
                    Card(
                      elevation: 0,
                      color: p.cardWhite,
                      margin: const EdgeInsets.only(bottom: 10),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: p.border)),
                      child: ListTile(
                        onTap: () => _edit(o),
                        leading: Icon(
                          o.kind == 'bxgy' ? Icons.redeem : (o.kind == 'billoff' ? Icons.receipt_long : Icons.percent),
                          color: o.liveAt(now) ? p.flatTealFg : p.textMuted,
                        ),
                        title: Text(o.name.isEmpty ? o.describe() : o.name, style: const TextStyle(fontWeight: FontWeight.w700)),
                        subtitle: Text('${o.describe()}\n${_dates(o)}${o.liveAt(now) ? '' : (o.active ? Loc.t(' · not running now', ' · ابھی نہیں چل رہی') : Loc.t(' · off', ' · بند'))}'),
                        isThreeLine: true,
                        trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                          Switch(
                            value: o.active,
                            onChanged: (v) async {
                              await MartRepository.instance.saveOffer(o.copyWith(active: v));
                              _load();
                            },
                          ),
                          IconButton(icon: Icon(Icons.delete_outline, color: p.red), onPressed: () => _delete(o)),
                        ]),
                      ),
                    ),
                ]),
    );
  }
}

class OfferEditScreen extends StatefulWidget {
  final MartOffer? offer;
  const OfferEditScreen({super.key, this.offer});

  @override
  State<OfferEditScreen> createState() => _OfferEditScreenState();
}

class _OfferEditScreenState extends State<OfferEditScreen> {
  final _name = TextEditingController();
  final _pct = TextEditingController();
  final _buy = TextEditingController(text: '2');
  final _free = TextEditingController(text: '1');
  final _min = TextEditingController();
  final _off = TextEditingController();
  String _kind = 'percent';
  String _scope = 'item';
  Product? _item;
  String _category = '';
  DateTime? _from;
  DateTime? _to;
  List<Product> _products = const [];
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    final o = widget.offer;
    if (o != null) {
      _name.text = o.name;
      _kind = o.kind;
      _scope = o.scope;
      _pct.text = o.percent > 0 ? _n(o.percent) : '';
      _buy.text = o.buyQty > 0 ? '${o.buyQty}' : '2';
      _free.text = o.freeQty > 0 ? '${o.freeQty}' : '1';
      _min.text = o.minBill > 0 ? _n(o.minBill) : '';
      _off.text = o.amountOff > 0 ? _n(o.amountOff) : '';
      if (o.scope == 'category') _category = o.target;
      _from = o.from > 0 ? DateTime.fromMillisecondsSinceEpoch(o.from) : null;
      _to = o.to > 0 ? DateTime.fromMillisecondsSinceEpoch(o.to) : null;
    }
    ProductRepository.instance.listAll().then((ps) {
      if (!mounted) return;
      setState(() {
        _products = ps;
        if (o != null && o.scope != 'category' && o.target.isNotEmpty) {
          for (final x in ps) {
            if (x.barcode == o.target) _item = x;
          }
        }
      });
    });
  }

  static String _n(double v) => v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toString();

  @override
  void dispose() {
    for (final c in [_name, _pct, _buy, _free, _min, _off]) {
      c.dispose();
    }
    super.dispose();
  }

  List<String> get _categories {
    final s = <String>{for (final p in _products) if (p.category.trim().isNotEmpty) p.category.trim()};
    return s.toList()..sort();
  }

  void _toast(String m) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  Future<void> _save() async {
    final scope = _kind == 'bxgy' ? 'item' : (_kind == 'billoff' ? 'all' : _scope);
    final target = scope == 'item' ? (_item?.barcode ?? '') : (scope == 'category' ? _category : '');
    final o = MartOffer(
      id: widget.offer?.id ?? MartRepository.newId(),
      name: _name.text.trim(),
      kind: _kind,
      scope: scope,
      target: target,
      targetLabel: scope == 'item' ? (_item?.name ?? '') : target,
      percent: double.tryParse(_pct.text.trim()) ?? 0,
      buyQty: int.tryParse(_buy.text.trim()) ?? 0,
      freeQty: int.tryParse(_free.text.trim()) ?? 0,
      minBill: double.tryParse(_min.text.trim()) ?? 0,
      amountOff: double.tryParse(_off.text.trim()) ?? 0,
      from: _from == null ? 0 : DateTime(_from!.year, _from!.month, _from!.day).millisecondsSinceEpoch,
      to: _to == null ? 0 : DateTime(_to!.year, _to!.month, _to!.day, 23, 59, 59).millisecondsSinceEpoch,
      active: widget.offer?.active ?? true,
    );
    if (!o.isValid) {
      _toast(Loc.t('Fill the offer fully (item / %, quantities, amount)', 'آفر پوری بھریں (آئٹم / %، مقدار، رقم)'));
      return;
    }
    if (o.from > 0 && o.to > 0 && o.to < o.from) {
      _toast(Loc.t('End date is before start date', 'آخری تاریخ شروع سے پہلے ہے'));
      return;
    }
    setState(() => _busy = true);
    try {
      await MartRepository.instance.saveOffer(o);
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      _toast('$e');
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _pickDate(bool from) async {
    final now = DateTime.now();
    final d = await showDatePicker(
      context: context,
      initialDate: (from ? _from : _to) ?? now,
      firstDate: DateTime(now.year - 1),
      lastDate: DateTime(now.year + 3),
    );
    if (d != null) setState(() => from ? _from = d : _to = d);
  }

  Widget _num(TextEditingController c, String label) => TextField(
        controller: c,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: InputDecoration(labelText: label, border: const OutlineInputBorder()),
      );

  Widget _itemPicker() => Autocomplete<Product>(
        initialValue: TextEditingValue(text: _item?.name ?? ''),
        displayStringForOption: (p) => p.name,
        optionsBuilder: (v) {
          final q = v.text.trim().toLowerCase();
          if (q.isEmpty) return const Iterable<Product>.empty();
          return _products
              .where((p) => p.name.toLowerCase().contains(q) || p.searchTag.toLowerCase().contains(q))
              .take(30);
        },
        onSelected: (p) => setState(() => _item = p),
        fieldViewBuilder: (ctx, ctrl, focus, onSubmit) => TextField(
          controller: ctrl,
          focusNode: focus,
          decoration: InputDecoration(
            labelText: Loc.t('Item', 'آئٹم'),
            border: const OutlineInputBorder(),
            suffixIcon: _item == null ? null : const Icon(Icons.check_circle, color: Colors.green),
          ),
          onChanged: (t) {
            if (_item != null && t != _item!.name) setState(() => _item = null);
          },
        ),
      );

  @override
  Widget build(BuildContext context) {
    final p = ThemeManager.palette;
    final f = DateFormat('d MMM yyyy');
    return Scaffold(
      backgroundColor: p.bg,
      appBar: AppBar(title: Text(widget.offer == null ? Loc.t('New offer', 'نئی آفر') : Loc.t('Edit offer', 'آفر ایڈٹ'))),
      body: ListView(padding: const EdgeInsets.all(14), children: [
        TextField(
          controller: _name,
          decoration: InputDecoration(
              labelText: Loc.t('Offer name (shown on bill screen)', 'آفر کا نام'), hintText: Loc.t('e.g. Eid Sale', 'مثلاً عید سیل'),
              border: const OutlineInputBorder()),
        ),
        const SizedBox(height: 14),
        SegmentedButton<String>(
          segments: [
            ButtonSegment(value: 'percent', label: Text(Loc.t('% off', '% کم'))),
            ButtonSegment(value: 'bxgy', label: Text(Loc.t('Buy X get Y', 'X لو Y مفت'))),
            ButtonSegment(value: 'billoff', label: Text(Loc.t('Bill offer', 'بل آفر'))),
          ],
          selected: {_kind},
          onSelectionChanged: (s) => setState(() => _kind = s.first),
        ),
        const SizedBox(height: 14),
        if (_kind == 'percent') ...[
          SegmentedButton<String>(
            segments: [
              ButtonSegment(value: 'item', label: Text(Loc.t('Item', 'آئٹم'))),
              ButtonSegment(value: 'category', label: Text(Loc.t('Category', 'کیٹیگری'))),
              ButtonSegment(value: 'all', label: Text(Loc.t('All items', 'سب آئٹمز'))),
            ],
            selected: {_scope},
            onSelectionChanged: (s) => setState(() => _scope = s.first),
          ),
          const SizedBox(height: 12),
          if (_scope == 'item') _itemPicker(),
          if (_scope == 'category')
            DropdownButtonFormField<String>(
              initialValue: _categories.contains(_category) ? _category : null,
              items: [for (final c in _categories) DropdownMenuItem(value: c, child: Text(c))],
              onChanged: (v) => setState(() => _category = v ?? ''),
              decoration: InputDecoration(labelText: Loc.t('Category', 'کیٹیگری'), border: const OutlineInputBorder()),
            ),
          const SizedBox(height: 12),
          _num(_pct, Loc.t('Discount %', 'ڈسکاؤنٹ %')),
        ],
        if (_kind == 'bxgy') ...[
          _itemPicker(),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(child: _num(_buy, Loc.t('Buy qty', 'خریدیں'))),
            const SizedBox(width: 10),
            Expanded(child: _num(_free, Loc.t('Free qty', 'مفت'))),
          ]),
          const SizedBox(height: 6),
          Text(Loc.t('Counted in the unit sold (same unit lines add up). Free goods are cut from the bill as discount.',
              'جس یونٹ میں بکے اسی میں گنتی۔ مفت مال بل میں ڈسکاؤنٹ بن کر کٹتا ہے۔'),
              style: TextStyle(color: p.textMuted, fontSize: 12.5)),
        ],
        if (_kind == 'billoff') ...[
          _num(_min, Loc.t('Bill of at least (Rs)', 'کم از کم بل (روپے)')),
          const SizedBox(height: 12),
          _num(_off, Loc.t('Discount (Rs)', 'ڈسکاؤنٹ (روپے)')),
        ],
        const SizedBox(height: 18),
        Row(children: [
          Expanded(
            child: OutlinedButton.icon(
              onPressed: () => _pickDate(true),
              icon: const Icon(Icons.event),
              label: Text(_from == null ? Loc.t('From: today', 'سے: آج') : '${Loc.t('From', 'سے')} ${f.format(_from!)}'),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: OutlinedButton.icon(
              onPressed: () => _pickDate(false),
              icon: const Icon(Icons.event_available),
              label: Text(_to == null ? Loc.t('To: no end', 'تک: کوئی حد نہیں') : '${Loc.t('To', 'تک')} ${f.format(_to!)}'),
            ),
          ),
        ]),
        if (_from != null || _to != null)
          TextButton(onPressed: () => setState(() => _from = _to = null), child: Text(Loc.t('Clear dates', 'تاریخیں ہٹائیں'))),
        const SizedBox(height: 20),
        FilledButton.icon(
          onPressed: _busy ? null : _save,
          icon: const Icon(Icons.save_outlined),
          label: Text(Loc.t('Save offer', 'آفر محفوظ کریں')),
        ),
      ]),
    );
  }
}
