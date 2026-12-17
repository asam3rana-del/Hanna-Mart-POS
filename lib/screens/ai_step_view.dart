import 'package:flutter/material.dart';

import '../models/product.dart';
import '../services/ai_memory.dart';
import '../services/voice_input.dart';
import '../theme/theme_manager.dart';
import '../utils/command_parse.dart';
import '../utils/loc.dart';
import '../utils/money_format.dart';
import '../utils/rate_mode.dart';
import '../utils/sale_cart.dart' show defaultUnitFor, formatQty, formatAmount;
import '../utils/voice_parse.dart' show mostlyUrduNames;
import '../widgets/app_ui.dart';
import 'sale_screen.dart';

/// HANNA AI — QADAM BA QADAM (Dec 16): ek lamba jumla nahi. 1) customer bolein => qareeb ke naam, tap.
/// 2) ek ek item bolein => 3 milte julte, tap (pakka ho to khud judta hai). 3) Sale mein kholein.
/// Har qadam par sirf ek list (customers YA items) se milan — mic ki galti ek tap se theek.
/// Jo tap kiya woh AiMemory mein yaad: agli dafa wahi galat suna lafz seedha sahi naam.
class AiStepView extends StatefulWidget {
  final List<Product> products;
  final List<String> customers;
  final Map<String, String> customerRateType; // naam (lowercase) => rateType
  final VoidCallback onReload;
  const AiStepView(
      {super.key, required this.products, required this.customers, required this.customerRateType, required this.onReload});

  @override
  State<AiStepView> createState() => _AiStepViewState();
}

class _AiStepViewState extends State<AiStepView> {
  final _ctrl = TextEditingController();

  /// null = abhi chuna nahi; '' = walk-in.
  String? _party;
  RateMode _mode = RateMode.retail;
  String _heard = ''; // aakhri suna hua (party / item)
  List<String> _partyChoices = const [];
  ItemGuess? _guess;
  final _lines = <CmdItem>[];
  String? _note;

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  // ------------------------------------------------------------------ input

  Future<void> _mic() async {
    final heard = await VoiceInput.listen(context,
        urdu: mostlyUrduNames(_party == null ? widget.customers : widget.products.map((p) => p.name)));
    if (heard.isNotEmpty) await _input(heard);
  }

  Future<void> _input(List<String> heard) async {
    final said = heard.where((h) => h.trim().isNotEmpty).toList();
    if (said.isEmpty) return;
    _ctrl.clear();
    final learned = await AiMemory.load();
    if (!mounted) return;
    if (_party == null) {
      final spoken = spokenPartyText(said.first);
      final choices = rankPartyNames(said, widget.customers, learned: learned);
      setState(() {
        _heard = spoken;
        _partyChoices = choices;
        _note = choices.isEmpty
            ? Loc.t('No customer like "$spoken" — tap Walk-in or use it as a new name.',
                '"$spoken" جیسا کوئی کسٹمر نہیں — واک اِن دبائیں یا نیا نام رکھیں۔')
            : null;
      });
      // Seekha hua naam => seedha chun lo.
      final taught = learned['p:${learnKey(spoken)}'];
      if (taught != null && choices.isNotEmpty && choices.first == taught) _pickParty(taught, learn: false);
      return;
    }
    final g = guessItemText(said, widget.products, learned: learned);
    if (g == null || g.ranked.isEmpty) {
      setState(() {
        _guess = null;
        _note = Loc.t('No item like "${g?.query ?? said.first}" — say it again or type.',
            '"${g?.query ?? said.first}" جیسا آئٹم نہیں ملا — دوبارہ بولیں یا لکھیں۔');
      });
      return;
    }
    setState(() {
      _note = null;
      _guess = g;
    });
    // Pakka (seekha hua / bilkul saaf) => khud jod do; warna dukandar tap kare.
    if (g.confident) _addItem(g.ranked.first.$1, learn: false);
  }

  void _pickParty(String name, {bool learn = true}) {
    if (learn && _heard.isNotEmpty && name.isNotEmpty) AiMemory.rememberParty(_heard, name);
    final t = widget.customerRateType[name.trim().toLowerCase()] ?? '';
    setState(() {
      _party = name;
      _mode = t.isEmpty ? RateMode.retail : rateModeFromString(t);
      _partyChoices = const [];
      _note = null;
      _heard = '';
    });
  }

  void _addItem(Product p, {bool learn = true}) {
    final g = _guess;
    if (g == null) return;
    if (learn) AiMemory.rememberItem(g.query, p.barcode);
    setState(() {
      _lines.add(g.pick(p));
      _guess = null;
    });
  }

  void _changeQty(int i, int dir) {
    final it = _lines[i];
    final step = it.qty >= 1 ? 1.0 : 0.25;
    final q = it.qty + dir * step;
    setState(() {
      if (q <= 0.0001) {
        _lines.removeAt(i);
      } else {
        _lines[i] = CmdItem(it.product, q, it.unit, it.rate, it.heard, spokenUnit: it.spokenUnit);
      }
    });
  }

  Future<void> _open() async {
    final party = _party ?? '';
    await Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => SaleScreen(initialCustomer: party, aiItems: List.of(_lines), aiRateMode: _mode)));
    if (!mounted) return;
    setState(() {
      _party = null;
      _lines.clear();
      _guess = null;
      _note = null;
    });
    widget.onReload();
  }

  // ------------------------------------------------------------------ helpers

  String _unitOf(CmdItem it) => it.unit ?? defaultUnitFor(it.product);
  double _rateOf(CmdItem it) =>
      (it.rate ?? 0) > 0 ? it.rate! : it.product.fromPrimaryUnitRate(basePriceFor(it.product, _mode), _unitOf(it));

  // ------------------------------------------------------------------ UI

  @override
  Widget build(BuildContext context) {
    final p = ThemeManager.palette;
    final total = _lines.fold<double>(0, (s, it) => s + _rateOf(it) * it.qty);
    return Column(children: [
      Expanded(
        child: ListView(padding: const EdgeInsets.fromLTRB(12, 10, 12, 12), children: [
          _stepLabel('1', Loc.t('Customer', 'کسٹمر')),
          _partyBox(p),
          if (_party != null) ...[
            const SizedBox(height: 14),
            _stepLabel('2', Loc.t('Say one item — tap the right one', 'ایک آئٹم بولیں — صحیح والا دبائیں')),
            _guessBox(p),
          ],
          if (_note != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(_note!, style: TextStyle(color: p.orange, fontSize: AppText.small)),
            ),
          if (_lines.isNotEmpty) ...[
            const SizedBox(height: 14),
            _stepLabel('3', Loc.t('Bill', 'بل')),
            _billBox(p, total),
          ],
        ]),
      ),
      _inputBar(p),
    ]);
  }

  Widget _stepLabel(String n, String text) {
    final p = ThemeManager.palette;
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Text('$n · $text', style: TextStyle(color: p.textMuted, fontSize: AppText.small, fontWeight: FontWeight.w600)),
    );
  }

  BoxDecoration _box(AppPalette p, {bool gold = false}) => BoxDecoration(
        color: p.cardWhite,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: gold ? AppBrand.champagne : p.border, width: gold ? 1.5 : 1),
      );

  Widget _partyBox(AppPalette p) {
    if (_party != null) {
      final modeLabel = switch (_mode) {
        RateMode.shopkeeper => Loc.t('Shopkeeper', 'دکاندار'),
        RateMode.wholesale => Loc.t('Wholesale', 'تھوک'),
        RateMode.retail => Loc.t('Retail', 'پرچون'),
      };
      return Container(
        padding: const EdgeInsets.fromLTRB(12, 4, 4, 4),
        decoration: _box(p, gold: true),
        child: Row(children: [
          Icon(Icons.person_rounded, color: AppBrand.primary, size: 20),
          const SizedBox(width: 8),
          Expanded(
            child: Text(_party!.isEmpty ? Loc.t('Walk-in', 'واک اِن') : _party!,
                style: TextStyle(fontWeight: FontWeight.w700, fontSize: AppText.body, color: p.textDark)),
          ),
          PopupMenuButton<RateMode>(
            tooltip: Loc.t('Rate', 'ریٹ'),
            initialValue: _mode,
            onSelected: (m) => setState(() => _mode = m),
            itemBuilder: (_) => [
              PopupMenuItem(value: RateMode.retail, child: Text(Loc.t('Retail', 'پرچون'))),
              PopupMenuItem(value: RateMode.wholesale, child: Text(Loc.t('Wholesale', 'تھوک'))),
              PopupMenuItem(value: RateMode.shopkeeper, child: Text(Loc.t('Shopkeeper', 'دکاندار'))),
            ],
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
              child: Text('$modeLabel ▾', style: TextStyle(color: p.textMuted, fontSize: AppText.small)),
            ),
          ),
          IconButton(
            tooltip: Loc.t('Change customer', 'کسٹمر بدلیں'),
            icon: Icon(Icons.close_rounded, color: p.textMuted),
            onPressed: () => setState(() => _party = null),
          ),
        ]),
      );
    }
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: _box(p),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(
            _heard.isEmpty
                ? Loc.t('Say the customer\'s name (or tap Walk-in)', 'کسٹمر کا نام بولیں (یا واک اِن دبائیں)')
                : Loc.t('Heard "$_heard" — tap the right one', '"$_heard" سنا — صحیح نام دبائیں'),
            style: TextStyle(color: p.textMuted, fontSize: AppText.small)),
        const SizedBox(height: 8),
        for (final n in _partyChoices)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: _choiceTile(p, n, '', () => _pickParty(n), first: n == _partyChoices.first),
          ),
        Wrap(spacing: 8, runSpacing: 6, children: [
          ActionChip(
            avatar: const Icon(Icons.directions_walk_rounded, size: 18),
            label: Text(Loc.t('Walk-in', 'واک اِن')),
            onPressed: () => _pickParty('', learn: false),
          ),
          if (_heard.isNotEmpty)
            ActionChip(
              avatar: const Icon(Icons.person_add_alt_rounded, size: 18),
              label: Text(Loc.t('New: $_heard', 'نیا: $_heard')),
              onPressed: () => _pickParty(_heard, learn: false),
            ),
        ]),
      ]),
    );
  }

  Widget _choiceTile(AppPalette p, String title, String trailing, VoidCallback onTap, {bool first = false}) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: first ? AppBrand.champagne : p.border, width: first ? 1.5 : 1),
          ),
          child: Row(children: [
            Expanded(
                child: Text(title,
                    style: TextStyle(fontSize: AppText.body, fontWeight: FontWeight.w600, color: p.textDark))),
            if (trailing.isNotEmpty) Text(trailing, style: TextStyle(color: p.textMuted, fontSize: AppText.small)),
          ]),
        ),
      ),
    );
  }

  Widget _guessBox(AppPalette p) {
    final g = _guess;
    if (g == null) {
      return Container(
        padding: const EdgeInsets.all(12),
        decoration: _box(p),
        child: Text(
            Loc.t('Press the mic and say e.g. "supari aadha kilo" or "2 kilo cheeni"',
                'مائیک دبا کر بولیں، مثلاً "سپاری آدھا کلو" یا "2 کلو چینی"'),
            style: TextStyle(color: p.textMuted, fontSize: AppText.small)),
      );
    }
    final picks = g.ranked.take(3).toList();
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: _box(p),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(Loc.t('Heard "${g.query}"', '"${g.query}" سنا'), style: TextStyle(color: p.textMuted, fontSize: AppText.small)),
        const SizedBox(height: 8),
        for (var i = 0; i < picks.length; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: () {
              final it = g.pick(picks[i].$1);
              final rate = _rateOf(it);
              return _choiceTile(
                  p,
                  picks[i].$1.name,
                  '${formatQty(it.qty)} ${_unitOf(it)}${rate > 0 ? ' · ${rsText(rate * it.qty)}' : ''}',
                  () => _addItem(picks[i].$1),
                  first: i == 0);
            }(),
          ),
      ]),
    );
  }

  Widget _billBox(AppPalette p, double total) {
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: _box(p),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Container(height: 3, color: AppBrand.champagne),
        for (var i = 0; i < _lines.length; i++)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 6, 4, 6),
            child: Row(children: [
              Expanded(
                  child: Text(_lines[i].product.name,
                      style: TextStyle(fontWeight: FontWeight.w600, color: p.textDark, fontSize: AppText.body))),
              IconButton(
                  visualDensity: VisualDensity.compact,
                  onPressed: () => _changeQty(i, -1),
                  icon: const Icon(Icons.remove_circle_outline_rounded)),
              Text('${formatQty(_lines[i].qty)} ${_unitOf(_lines[i])}',
                  style: TextStyle(fontWeight: FontWeight.w600, color: p.navyInk)),
              IconButton(
                  visualDensity: VisualDensity.compact,
                  onPressed: () => _changeQty(i, 1),
                  icon: const Icon(Icons.add_circle_outline_rounded)),
              SizedBox(
                width: 70,
                child: Text(formatAmount(_rateOf(_lines[i]) * _lines[i].qty),
                    textAlign: TextAlign.right, style: TextStyle(color: p.textDark)),
              ),
              IconButton(
                  visualDensity: VisualDensity.compact,
                  tooltip: Loc.t('Remove', 'ہٹائیں'),
                  onPressed: () => setState(() => _lines.removeAt(i)),
                  icon: Icon(Icons.delete_outline_rounded, color: p.red)),
            ]),
          ),
        Divider(height: 1, color: p.border),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
          child: Row(children: [
            Expanded(child: Text(Loc.t('Total (approx.)', 'کل (اندازاً)'), style: TextStyle(fontWeight: FontWeight.w700, color: p.textDark))),
            Text(rsText(total), style: TextStyle(fontWeight: FontWeight.w800, fontSize: AppText.title, color: AppBrand.primary)),
          ]),
        ),
      ]),
    );
  }

  Widget _inputBar(AppPalette p) {
    return SafeArea(
      top: false,
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
        decoration: BoxDecoration(color: p.cardWhite, border: Border(top: BorderSide(color: p.border))),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Row(children: [
            Expanded(
              child: TextField(
                controller: _ctrl,
                textInputAction: TextInputAction.send,
                onSubmitted: (v) => _input([v]),
                decoration: InputDecoration(
                  hintText: _party == null
                      ? Loc.t('Customer name…', 'کسٹمر کا نام…')
                      : Loc.t('Item, e.g. 2 kilo cheeni…', 'آئٹم، مثلاً 2 کلو چینی…'),
                  isDense: true,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(24)),
                ),
              ),
            ),
            IconButton(
              tooltip: Loc.t('Send', 'بھیجیں'),
              onPressed: () => _input([_ctrl.text]),
              icon: Icon(Icons.send_rounded, color: p.navyInk),
            ),
            if (VoiceInput.supported)
              FilledButton(
                onPressed: _mic,
                style: FilledButton.styleFrom(
                  shape: const CircleBorder(),
                  padding: const EdgeInsets.all(12),
                  backgroundColor: AppBrand.champagne,
                  foregroundColor: AppBrand.onFill(AppBrand.champagne),
                ),
                child: const Icon(Icons.mic_rounded),
              ),
          ]),
          if (_lines.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8, right: 4),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: _open,
                  style: FilledButton.styleFrom(backgroundColor: p.navy, foregroundColor: Colors.white),
                  icon: const Icon(Icons.point_of_sale_rounded),
                  label: Text(Loc.t('Open in Sale (${_lines.length})', 'سیل میں کھولیں (${_lines.length})')),
                ),
              ),
            ),
        ]),
      ),
    );
  }
}
