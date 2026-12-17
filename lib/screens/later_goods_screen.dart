import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../db/later_goods_repository.dart';
import '../theme/theme_manager.dart';
import '../utils/loc.dart';
import '../utils/sale_cart.dart' show formatQty;
import 'pack_check_screen.dart';
import '../widgets/app_ui.dart';

/// "BAQI MAAL — DENA HAI": har customer ka wo maal jo bill par hai lekin abhi diya nahi ("Baad mein dena").
/// Customer-war; har line par "De diya" (poora) ya lamba daba kar kuch hissa. [customerId] => sirf us ka.
class LaterGoodsScreen extends StatefulWidget {
  final int? customerId;
  final String customerName;
  const LaterGoodsScreen({super.key, this.customerId, this.customerName = ''});

  @override
  State<LaterGoodsScreen> createState() => _LaterGoodsScreenState();
}

class _LaterGoodsScreenState extends State<LaterGoodsScreen> {
  List<LaterItem>? _items;
  String? _error;
  final _fmt = DateFormat('dd MMM, hh:mm a');

  AppPalette get _p => ThemeManager.palette;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final items = await LaterGoodsRepository.instance.pending(customerId: widget.customerId);
      if (mounted) setState(() => _items = items);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    }
  }

  void _toast(String m) => AppToast.show(context, m);

  Future<void> _giveAll(LaterItem i) async {
    try {
      await LaterGoodsRepository.instance.give(i.id, i.laterQty);
      _toast(Loc.t('Given: ${i.product}', 'دے دیا: ${i.product}'));
      await _load();
    } catch (e) {
      _toast('$e');
    }
  }

  Future<void> _givePart(LaterItem i) async {
    final ctrl = TextEditingController(text: formatQty(i.laterQty));
    final q = await showDialog<double>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(Loc.t('How much given now?', 'ابھی کتنا دیا؟')),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(
            labelText: '${i.product}  (${Loc.t('left', 'باقی')} ${formatQty(i.laterQty)})',
            suffixText: i.unit,
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(Loc.t('Cancel', 'منسوخ'))),
          FilledButton(
            onPressed: () {
              final v = double.tryParse(ctrl.text.trim());
              if (v == null || v.isNaN || v <= 0) return;
              Navigator.pop(ctx, v);
            },
            child: Text(Loc.t('Given', 'دے دیا')),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (q == null || !mounted) return;
    try {
      await LaterGoodsRepository.instance.give(i.id, q);
      await _load();
    } catch (e) {
      _toast('$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = _p;
    final items = _items;
    final title = widget.customerName.isEmpty
        ? Loc.t('Goods to give', 'باقی مال — دینا ہے')
        : '${Loc.t('Goods to give', 'باقی مال')} · ${widget.customerName}';
    return Scaffold(
      backgroundColor: p.bg,
      appBar: AppBar(title: Text(title)),
      body: _error != null
          ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(_error!)))
          : items == null
              ? const Center(child: CircularProgressIndicator())
              : items.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(28),
                        child: Column(mainAxisSize: MainAxisSize.min, children: [
                          Icon(Icons.inventory_2_outlined, size: 48, color: p.flatTealFg),
                          const SizedBox(height: 12),
                          Text(Loc.t('Nothing left to give ✓', 'کوئی مال باقی نہیں ✓'),
                              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: p.textDark)),
                          const SizedBox(height: 6),
                          Text(
                            Loc.t('In "Check items" after a sale, long-press an item to mark it "give later".',
                                'سیل کے بعد "مال ملاؤ" میں آئٹم کو دیر تک دبائیں — "بعد میں دینا"۔'),
                            textAlign: TextAlign.center,
                            style: TextStyle(fontSize: 12.5, color: p.textMuted),
                          ),
                        ]),
                      ),
                    )
                  : RefreshIndicator(
                      onRefresh: _load,
                      child: ListView(padding: const EdgeInsets.fromLTRB(14, 10, 14, 24), children: [
                        for (final (name, list) in groupLaterByCustomer(items)) ...[
                          if (widget.customerId == null)
                            Padding(
                              padding: const EdgeInsets.fromLTRB(4, 14, 4, 8),
                              child: Text(
                                name.isEmpty ? Loc.t('Walk-in', 'واک ان') : name,
                                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: p.textDark),
                              ),
                            ),
                          for (final i in list) _tile(p, i),
                        ],
                      ]),
                    ),
    );
  }

  Widget _tile(AppPalette p, LaterItem i) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: p.cardWhite,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: p.border),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () async {
          await PackCheckScreen.open(context, i.invoice);
          await _load();
        },
        onLongPress: () => _givePart(i),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(i.product, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: p.textDark)),
                const SizedBox(height: 3),
                Text(
                  '${formatQty(i.laterQty)} ${i.unit}  ·  ${Loc.t('Bill', 'بل')} ${i.invoice}'
                  '${i.createdAt == 0 ? '' : '  ·  ${_fmt.format(DateTime.fromMillisecondsSinceEpoch(i.createdAt))}'}',
                  style: TextStyle(fontSize: 12.5, color: p.textMuted),
                ),
              ]),
            ),
            const SizedBox(width: 8),
            FilledButton(
              style: FilledButton.styleFrom(minimumSize: const Size(64, 44)),
              onPressed: () => _giveAll(i),
              child: Text(Loc.t('Given', 'دے دیا')),
            ),
          ]),
        ),
      ),
    );
  }
}
