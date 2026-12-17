import 'package:flutter/material.dart';

import '../db/purchase_history_repository.dart' show ReturnableLine, ReturnUnit, parseReturnRequest;
import '../theme/theme_manager.dart';
import '../utils/loc.dart';

/// Partial-return dialog: har line par "Return qty (khali = skip)". Validation `parseReturnRequest` se
/// (purchase return jaisi). Pop karta hai `Map<lineId, qty>` (qty hamesha LINE ki unit mein) ya null (cancel).
/// Line ki ek se zyada units hon (ctn / Bottle) to har line par unit chunne ka option: maal bari unit mein gaya,
/// chhoti mein wapas — dialog khud line ki unit mein badal deta hai (12 Bottle => 1 ctn).
/// [qtyLabel] = "Purchased" / "Sold" jaisa lafz (English), [qtyLabelUr] = urdu.
class ReturnQtyDialog extends StatefulWidget {
  final List<ReturnableLine> lines;
  final AppPalette palette;
  final String description;
  final String descriptionUr;
  final String qtyLabel;
  final String qtyLabelUr;

  const ReturnQtyDialog({
    super.key,
    required this.lines,
    required this.palette,
    required this.description,
    required this.descriptionUr,
    required this.qtyLabel,
    required this.qtyLabelUr,
  });

  @override
  State<ReturnQtyDialog> createState() => _ReturnQtyDialogState();
}

class _ReturnQtyDialogState extends State<ReturnQtyDialog> {
  late final Map<int, TextEditingController> _ctrls = {for (final l in widget.lines) l.itemId: TextEditingController()};

  /// itemId => chuni hui unit ka index (`l.units` mein); shuru mein line ki apni unit.
  late final Map<int, int> _unitIdx = {for (final l in widget.lines) l.itemId: _lineUnitIndex(l)};
  String? _error;

  static int _lineUnitIndex(ReturnableLine l) {
    final key = l.unit.trim().toLowerCase();
    final i = l.units.indexWhere((u) => u.name.trim().toLowerCase() == key);
    return i < 0 ? 0 : i;
  }

  /// "(= 12 Bottle)" — line bari unit mein ho to chhoti unit mein kitna.
  String _smallHint(ReturnableLine l) {
    if (l.units.length < 2) return '';
    final small = l.units.first;
    if (small.name.trim().toLowerCase() == l.unit.trim().toLowerCase() || small.smallest <= 0) return '';
    final v = (l.qty * small.lineSmallest) / small.smallest;
    return '  (= ${_qty(double.parse(v.toStringAsFixed(3)))} ${small.name})';
  }

  ReturnUnit? _chosen(ReturnableLine l) => l.units.length < 2 ? null : l.units[_unitIdx[l.itemId] ?? 0];

  @override
  void dispose() {
    for (final c in _ctrls.values) {
      c.dispose();
    }
    super.dispose();
  }

  String _qty(double v) => v == v.truncateToDouble() ? v.toInt().toString() : v.toString();

  void _fillAll() {
    setState(() {
      _error = null;
      for (final l in widget.lines) {
        _unitIdx[l.itemId] = _lineUnitIndex(l);
        _ctrls[l.itemId]!.text = _qty(l.qty);
      }
    });
  }

  void _submit() {
    // Chuni hui unit => line ki unit (validation aur wapsi dono line ki unit mein).
    final inputs = <int, String>{};
    for (final l in widget.lines) {
      final text = _ctrls[l.itemId]!.text.trim();
      final u = _chosen(l);
      final v = double.tryParse(text);
      inputs[l.itemId] = (u == null || v == null || text.isEmpty) ? text : u.toLineQty(v).toString();
    }
    final req = parseReturnRequest(widget.lines, inputs);
    if (req.error != null) {
      setState(() => _error = req.error);
      return;
    }
    Navigator.pop(context, req.quantities);
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    return AlertDialog(
      title: Text(Loc.t('Return items', 'آئٹمز واپس کریں')),
      content: SizedBox(
        width: double.maxFinite,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(Loc.t(widget.description, widget.descriptionUr), style: TextStyle(fontSize: 12.5, color: p.textMuted)),
          const SizedBox(height: 8),
          Flexible(
            child: ListView(shrinkWrap: true, children: [
              for (final l in widget.lines)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(l.name, style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: p.textDark)),
                    Text(
                        Loc.t('${widget.qtyLabel}: ${_qty(l.qty)} ${l.unit}${_smallHint(l)}',
                            '${widget.qtyLabelUr}: ${_qty(l.qty)} ${l.unit}${_smallHint(l)}'),
                        style: TextStyle(fontSize: 12.5, color: p.textMuted)),
                    const SizedBox(height: 6),
                    Row(children: [
                      Expanded(
                        child: TextField(
                          controller: _ctrls[l.itemId],
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          decoration: InputDecoration(
                            isDense: true,
                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                            hintText: Loc.t('Return qty (leave blank to skip)', 'واپسی مقدار (چھوڑنے کے لیے خالی رکھیں)'),
                          ),
                        ),
                      ),
                      if (l.units.length > 1) ...[
                        const SizedBox(width: 8),
                        DropdownButton<int>(
                          value: _unitIdx[l.itemId] ?? 0,
                          underline: const SizedBox.shrink(),
                          items: [
                            for (var i = 0; i < l.units.length; i++)
                              DropdownMenuItem(value: i, child: Text(l.units[i].name)),
                          ],
                          onChanged: (v) => setState(() {
                            _error = null;
                            _unitIdx[l.itemId] = v ?? 0;
                          }),
                        ),
                      ],
                    ]),
                  ]),
                ),
            ]),
          ),
          if (_error != null)
            Padding(padding: const EdgeInsets.only(top: 6), child: Text(_error!, style: TextStyle(color: p.red, fontSize: 12.5))),
        ]),
      ),
      actions: [
        TextButton(onPressed: _fillAll, child: Text(Loc.t('Fill all', 'سب بھریں'))),
        TextButton(onPressed: () => Navigator.pop(context), child: Text(Loc.t('Cancel', 'منسوخ کریں'))),
        FilledButton(onPressed: _submit, child: Text(Loc.t('Return', 'واپسی'))),
      ],
    );
  }
}
