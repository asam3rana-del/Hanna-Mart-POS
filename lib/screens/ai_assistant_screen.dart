import 'package:flutter/material.dart';

import '../db/customer_repository.dart';
import '../db/dashboard_repository.dart';
import '../db/party_dashboard_repository.dart';
import '../db/product_repository.dart';
import '../db/reports_repository.dart' show ReportPeriod, reportRangeFor;
import '../db/supplier_repository.dart';
import '../models/product.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../services/ai_memory.dart';
import '../services/error_log.dart';
import '../services/permissions.dart';
import '../services/session.dart';
import '../services/voice_input.dart';
import '../theme/theme_manager.dart';
import '../utils/command_parse.dart';
import '../utils/loc.dart';
import '../utils/money_format.dart';
import '../utils/rate_mode.dart';
import '../utils/sale_cart.dart' show defaultUnitFor, formatQty, formatAmount;
import '../utils/voice_parse.dart' show mostlyUrduNames;
import '../widgets/app_ui.dart';
import 'ai_step_view.dart';
import 'purchase_screen.dart';
import 'sale_screen.dart';

/// HANNA AI (offline) — bol kar / likh kar: sale bill, purchase, sale ka hisaab, udhaar, stock, rate.
/// Kuch bhi khud save nahi hota: bill tayyar ho kar Sale / Purchase screen mein khulta hai, wahan dukandar
/// dekh kar save karta hai. Samajhne wala hissa: utils/command_parse.dart (internet / API nahi).
class AiAssistantScreen extends StatefulWidget {
  const AiAssistantScreen({super.key});

  @override
  State<AiAssistantScreen> createState() => _AiAssistantScreenState();
}

class _Msg {
  final bool mine;
  final String text;
  final Command? bill;
  final List<(String, String)> rows;
  final bool warn;
  const _Msg(this.text, {this.mine = false, this.bill, this.rows = const [], this.warn = false});
}

class _AiAssistantScreenState extends State<AiAssistantScreen> {
  final _ctrl = TextEditingController();
  final _scroll = ScrollController();
  final _msgs = <_Msg>[];
  List<Product> _products = const [];
  List<String> _customers = const [];
  List<String> _suppliers = const [];
  final _customerRateType = <String, String>{};
  bool _busy = false;

  /// true = qadam ba qadam (customer => item => item), false = ek jumla / sawal (chat).
  bool _stepMode = true;
  static const _modeKey = 'ai_step_mode';

  bool get _admin => Session.isAdmin;
  bool get _seesCost => Session.isAdminOrManager;

  @override
  void initState() {
    super.initState();
    _msgs.add(_Msg(_helpText()));
    _load();
    SharedPreferences.getInstance().then((prefs) {
      final v = prefs.getBool(_modeKey);
      if (v != null && mounted) setState(() => _stepMode = v);
    });
  }

  void _setMode(bool step) {
    setState(() => _stepMode = step);
    SharedPreferences.getInstance().then((prefs) => prefs.setBool(_modeKey, step));
  }

  @override
  void dispose() {
    _ctrl.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final products = await ProductRepository.instance.listAll();
      final customers = await CustomerRepository.instance.listAll();
      final suppliers = _admin ? await SupplierRepository.instance.listAll() : const [];
      if (!mounted) return;
      setState(() {
        _products = products;
        _customers = [for (final c in customers) c.name];
        _suppliers = [for (final s in suppliers) s.name];
        for (final c in customers) {
          _customerRateType[c.name.trim().toLowerCase()] = c.rateType;
        }
      });
    } catch (e) {
      ErrorLog.note('ai load', e);
    }
  }

  String _helpText() => Loc.t(
      'Speak or type, for example:\n'
          '• Qasir ko 2 kilo pan pattay aur 1 kilo cheeni shopkeeper rate\n'
          '${_admin ? '• Haji Adnan se 8 kilo pan pattay 3535\n' : ''}'
          '• aaj ki sale / kal ki sale / is mahine ki sale\n'
          '• udhaar / Qasir ka udhaar\n'
          '• kam stock / cheeni ka stock / cheeni ka rate\n'
          'Nothing is saved until you check and save it.',
      'بول کر یا لکھ کر، مثلاً:\n'
          '• قاصر کو 2 کلو پان پتے اور 1 کلو چینی دکاندار ریٹ\n'
          '${_admin ? '• حاجی عدنان سے 8 کلو پان پتے 3535\n' : ''}'
          '• آج کی سیل / کل کی سیل / اس مہینے کی سیل\n'
          '• ادھار / قاصر کا ادھار\n'
          '• کم سٹاک / چینی کا سٹاک / چینی کا ریٹ\n'
          'جب تک آپ دیکھ کر سیو نہ کریں، کچھ سیو نہیں ہوتا۔');

  // ------------------------------------------------------------------ input

  Future<void> _send(List<String> heard) async {
    final said = heard.where((h) => h.trim().isNotEmpty).toList();
    if (said.isEmpty || _busy) return;
    setState(() {
      _busy = true;
      _msgs.add(_Msg(said.first.trim(), mine: true));
      _ctrl.clear();
    });
    _toBottom();
    _Msg reply;
    try {
      final learned = await AiMemory.load();
      final cmd = bestCommand(said, _products, customers: _customers, suppliers: _suppliers, learned: learned);
      reply = await _answer(cmd);
    } catch (e) {
      ErrorLog.note('ai answer', e);
      reply = _Msg(Loc.t('Something went wrong — try again.', 'کچھ گڑبڑ ہو گئی — دوبارہ کوشش کریں۔'), warn: true);
    }
    if (!mounted) return;
    setState(() {
      _msgs.add(reply);
      _busy = false;
    });
    _toBottom();
  }

  Future<void> _mic() async {
    final heard = await VoiceInput.listen(context, urdu: mostlyUrduNames(_products.map((p) => p.name)));
    if (heard.isNotEmpty) await _send(heard);
  }

  void _toBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.animateTo(_scroll.position.maxScrollExtent,
            duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
      }
    });
  }

  // ------------------------------------------------------------------ answers

  Future<_Msg> _answer(Command c) async {
    switch (c.kind) {
      case CmdKind.help:
        return _Msg(_helpText());
      case CmdKind.unknown:
        return _Msg(
            Loc.t('Didn\'t understand. ', 'سمجھ نہیں آیا۔ ') + Loc.t('Type "help" for examples.', 'مثالوں کے لیے "مدد" لکھیں۔'),
            warn: true);
      case CmdKind.sale:
      case CmdKind.purchase:
        return _billAnswer(c);
      case CmdKind.todaySale:
      case CmdKind.yesterdaySale:
      case CmdKind.monthSale:
        return _saleAnswer(c.kind);
      case CmdKind.dues:
      case CmdKind.partyDue:
        return _duesAnswer(c);
      case CmdKind.lowStock:
        return _lowStockAnswer();
      case CmdKind.stock:
        final sp = c.product;
        if (sp == null) return _notFound(c.missing);
        return _Msg(sp.name, rows: [
          (Loc.t('Stock', 'سٹاک'), sp.formatStockBreakdown()),
          if (sp.reorderLevel > 0) (Loc.t('Reorder at', 'دوبارہ منگوانے کی حد'), formatQty(sp.reorderLevel)),
        ], warn: sp.stock <= 0);
      case CmdKind.rate:
        final rp = c.product;
        if (rp == null) return _notFound(c.missing);
        return _rateAnswer(rp);
    }
  }

  _Msg _notFound(List<String> missing) => _Msg(
      Loc.t('No item like "${missing.join(', ')}" found.', '"${missing.join('، ')}" جیسا آئٹم نہیں ملا۔'),
      warn: true);

  _Msg _billAnswer(Command c) {
    if (c.kind == CmdKind.purchase && !_admin) {
      return _Msg(Loc.t('Only the admin can make a purchase.', 'خریداری صرف ایڈمن کر سکتا ہے۔'), warn: true);
    }
    if (c.items.isEmpty) return _notFound(c.missing);
    return _Msg('', bill: c);
  }

  Future<_Msg> _saleAnswer(CmdKind k) async {
    final now = DateTime.now();
    final s = await DashboardRepository.instance.todaySummary(now: now);
    if (k == CmdKind.todaySale) {
      return _Msg(Loc.t('Today\'s sale', 'آج کی سیل'), rows: [
        (Loc.t('Sale', 'سیل'), rsText(s.sale)),
        (Loc.t('Bills', 'بلز'), '${s.bills}'),
        if (s.profit != null) (Loc.t('Profit', 'منافع'), rsText(s.profit!)),
        (Loc.t('Yesterday', 'کل'), rsText(s.yesterdaySale)),
      ]);
    }
    if (k == CmdKind.yesterdaySale) {
      return _Msg(Loc.t('Yesterday\'s sale', 'کل کی سیل'), rows: [(Loc.t('Sale', 'سیل'), rsText(s.yesterdaySale))]);
    }
    final r = reportRangeFor(ReportPeriod.month, now);
    final m = await DashboardRepository.instance.saleBetween(r.start, r.end);
    return _Msg(Loc.t('This month\'s sale', 'اس مہینے کی سیل'), rows: [
      (Loc.t('Sale', 'سیل'), rsText(m.sale)),
      (Loc.t('Bills', 'بلز'), '${m.bills}'),
    ]);
  }

  Future<_Msg> _duesAnswer(Command c) async {
    if (!(Session.isAdminOrManager || Permissions.can('due_reminders'))) {
      return _Msg(Loc.t('You don\'t have access to dues.', 'آپ کو بقایا دیکھنے کی اجازت نہیں۔'), warn: true);
    }
    final rows = await PartyDashboardRepository.instance.loadParties();
    if (c.kind == CmdKind.partyDue && !c.partyKnown) {
      return _Msg(Loc.t('Which one? ', 'کون سا؟ ') + c.partyAlternatives.join(' / '), warn: true);
    }
    if (c.kind == CmdKind.partyDue) {
      final r = rows.where((x) => x.name.trim().toLowerCase() == c.party.trim().toLowerCase()).firstOrNull;
      if (r == null) return _notFound([c.party]);
      // Customer: + = wo dega. Supplier: + = hum denge (partyTotals jaisa).
      final get = r.isCustomer ? r.closing : -r.closing;
      final text = get > 0.005
          ? Loc.t('To get', 'لینے ہیں')
          : (get < -0.005 ? Loc.t('To give', 'دینے ہیں') : Loc.t('Settled', 'حساب برابر'));
      return _Msg(r.name, rows: [(text, rsText(get.abs()))]);
    }
    final totals = partyTotals(rows);
    final top = rows.where((r) => r.isCustomer && r.closing > 0.5).toList()
      ..sort((a, b) => b.closing.compareTo(a.closing));
    return _Msg(Loc.t('Dues', 'بقایا'), rows: [
      (Loc.t('Total to get', 'کل لینے ہیں'), rsText(totals.toGet)),
      if (_seesCost) (Loc.t('Total to give', 'کل دینے ہیں'), rsText(totals.toGive)),
      for (final r in top.take(10)) (r.name, rsText(r.closing)),
    ]);
  }

  _Msg _lowStockAnswer() {
    final low = _products.where((p) => p.stock <= p.reorderLevel).toList()
      ..sort((a, b) => a.stock.compareTo(b.stock));
    if (low.isEmpty) return _Msg(Loc.t('No item is low on stock.', 'کوئی آئٹم کم سٹاک پر نہیں۔'));
    return _Msg(Loc.t('Low stock (${low.length})', 'کم سٹاک (${low.length})'),
        rows: [for (final p in low.take(15)) (p.name, p.formatStockBreakdown())], warn: true);
  }

  _Msg _rateAnswer(Product p) {
    final rows = <(String, String)>[];
    final ladder = p.unitLadder().reversed.toList();
    void add(String label, double main) {
      if (main <= 0) return;
      rows.add((label, ladder.map((t) => '${t.unit} ${formatAmount(p.fromPrimaryUnitRate(main, t.unit))}').join(' • ')));
    }

    add(Loc.t('Retail', 'پرچون'), p.salePrice);
    add(Loc.t('Wholesale', 'تھوک'), p.wholesalePrice);
    add(Loc.t('Shopkeeper', 'دکاندار'), p.shopkeeperPrice);
    if (_seesCost) add(Loc.t('Cost (avg)', 'لاگت (اوسط)'), p.cost);
    if (rows.isEmpty) rows.add((Loc.t('Rate', 'ریٹ'), Loc.t('not set', 'نہیں لکھا')));
    return _Msg(p.name, rows: rows);
  }

  // ------------------------------------------------------------------ open

  RateMode _modeFor(Command c) {
    if (c.rateMode != null) return c.rateMode!;
    final t = _customerRateType[c.party.trim().toLowerCase()] ?? '';
    return t.isEmpty ? RateMode.retail : rateModeFromString(t);
  }

  Future<void> _open(Command c) async {
    final route = c.kind == CmdKind.sale
        ? MaterialPageRoute(
            builder: (_) => SaleScreen(initialCustomer: c.party, aiItems: c.items, aiRateMode: c.rateMode))
        : MaterialPageRoute(builder: (_) => PurchaseScreen(initialSupplier: c.party, aiItems: c.items));
    await Navigator.of(context).push(route);
    _load(); // stock / naam badle hon
  }

  // ------------------------------------------------------------------ UI

  @override
  Widget build(BuildContext context) {
    final p = ThemeManager.palette;
    return Scaffold(
      backgroundColor: p.bg,
      appBar: AppBar(
        title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(Loc.t('Hanna AI', 'حنا AI'), maxLines: 1, overflow: TextOverflow.ellipsis),
          Text(Loc.t('You check before saving', 'سیو سے پہلے آپ دیکھیں گے'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: AppText.caption, color: AppBrand.champagne)),
        ]),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 10),
            child: SegmentedButton<bool>(
              showSelectedIcon: false,
              style: SegmentedButton.styleFrom(
                visualDensity: VisualDensity.compact,
                selectedBackgroundColor: AppBrand.champagne,
                selectedForegroundColor: AppBrand.onFill(AppBrand.champagne),
                foregroundColor: AppBrand.champagne,
                side: BorderSide(color: AppBrand.champagne),
              ),
              segments: [
                ButtonSegment(value: true, label: Text(Loc.t('Step by step', 'قدم بہ قدم'))),
                ButtonSegment(value: false, label: Text(Loc.t('Ask', 'سوال'))),
              ],
              selected: {_stepMode},
              onSelectionChanged: (v) => _setMode(v.first),
            ),
          ),
        ],
      ),
      body: _stepMode
          ? AiStepView(
              products: _products,
              customers: _customers,
              customerRateType: _customerRateType,
              onReload: _load,
            )
          : Column(children: [
        SizedBox(
          height: 46,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
            children: [
              for (final (en, ur) in [
                ('aaj ki sale', 'آج کی سیل'),
                ('udhaar', 'ادھار'),
                ('kam stock', 'کم سٹاک'),
                ('is mahine ki sale', 'اس مہینے کی سیل'),
                ('help', 'مدد'),
              ])
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ActionChip(
                    label: Text(Loc.t(en, ur), style: const TextStyle(fontSize: AppText.small)),
                    side: BorderSide(color: AppBrand.champagne.withValues(alpha: 0.7)),
                    onPressed: _busy ? null : () => _send([en]),
                  ),
                ),
            ],
          ),
        ),
        Expanded(
          child: ListView.builder(
            controller: _scroll,
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
            itemCount: _msgs.length + (_busy ? 1 : 0),
            itemBuilder: (_, i) => i >= _msgs.length
                ? const Padding(padding: EdgeInsets.all(12), child: Center(child: CircularProgressIndicator()))
                : _bubble(i),
          ),
        ),
        _inputBar(p),
      ]),
    );
  }

  Widget _inputBar(AppPalette p) {
    return SafeArea(
      top: false,
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
        decoration: BoxDecoration(color: p.cardWhite, border: Border(top: BorderSide(color: p.border))),
        child: Row(children: [
          Expanded(
            child: TextField(
              controller: _ctrl,
              textInputAction: TextInputAction.send,
              onSubmitted: (v) => _send([v]),
              decoration: InputDecoration(
                hintText: Loc.t('Type or press the mic…', 'لکھیں یا مائیک دبائیں…'),
                isDense: true,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(24)),
              ),
            ),
          ),
          IconButton(
            tooltip: Loc.t('Send', 'بھیجیں'),
            onPressed: _busy ? null : () => _send([_ctrl.text]),
            icon: Icon(Icons.send_rounded, color: p.navyInk),
          ),
          if (VoiceInput.supported)
            FilledButton(
              onPressed: _busy ? null : _mic,
              style: FilledButton.styleFrom(
                shape: const CircleBorder(),
                padding: const EdgeInsets.all(12),
                backgroundColor: AppBrand.champagne,
                foregroundColor: AppBrand.onFill(AppBrand.champagne),
              ),
              child: const Icon(Icons.mic_rounded),
            ),
        ]),
      ),
    );
  }

  Widget _bubble(int index) {
    final m = _msgs[index];
    final p = ThemeManager.palette;
    if (m.mine) {
      return Align(
        alignment: Alignment.centerRight,
        child: Container(
          constraints: const BoxConstraints(maxWidth: 320),
          margin: const EdgeInsets.only(bottom: 10, left: 40),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          decoration: BoxDecoration(color: p.navy, borderRadius: BorderRadius.circular(14)),
          child: Text(m.text, style: const TextStyle(color: Colors.white, fontSize: AppText.body)),
        ),
      );
    }
    if (m.bill != null) return _billCard(index, m.bill!);
    return Align(
      alignment: Alignment.centerLeft,
      child: Container(
        constraints: const BoxConstraints(maxWidth: 360),
        margin: const EdgeInsets.only(bottom: 10, right: 24),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: p.cardWhite,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: m.warn ? p.orange : p.border),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (m.text.isNotEmpty)
            Text(m.text,
                style: TextStyle(
                    fontSize: AppText.body,
                    fontWeight: m.rows.isEmpty ? FontWeight.w400 : FontWeight.w700,
                    color: p.textDark)),
          for (final (k, v) in m.rows)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(child: Text(k, style: TextStyle(color: p.textMuted, fontSize: AppText.body))),
                const SizedBox(width: 10),
                Flexible(
                  child: Text(v,
                      textAlign: TextAlign.right,
                      style: TextStyle(fontWeight: FontWeight.w700, color: p.navyInk, fontSize: AppText.body)),
                ),
              ]),
            ),
        ]),
      ),
    );
  }

  /// Card ka bill badlo (chip se sahi customer / item chuna).
  void _replaceBill(int index, Command c) => setState(() => _msgs[index] = _Msg('', bill: c));

  Widget _chips(String label, List<String> names, void Function(int) onPick) {
    final p = ThemeManager.palette;
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Wrap(spacing: 6, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
        Text(label, style: TextStyle(color: p.textMuted, fontSize: AppText.caption)),
        for (var i = 0; i < names.length; i++)
          ActionChip(
            visualDensity: VisualDensity.compact,
            label: Text(names[i], style: const TextStyle(fontSize: AppText.small)),
            side: BorderSide(color: AppBrand.champagne),
            onPressed: () => onPick(i),
          ),
      ]),
    );
  }

  Widget _billCard(int index, Command c) {
    final p = ThemeManager.palette;
    final sale = c.kind == CmdKind.sale;
    final mode = _modeFor(c);
    var total = 0.0;
    var allPriced = true;
    final lines = <Widget>[];
    for (var n = 0; n < c.items.length; n++) {
      final it = c.items[n];
      final pr = it.product;
      final unit = it.unit ?? (sale ? defaultUnitFor(pr) : pr.unit);
      double rate = it.rate ?? 0;
      if (rate <= 0 && sale) rate = pr.fromPrimaryUnitRate(basePriceFor(pr, mode), unit);
      if (rate > 0) {
        total += rate * it.qty;
      } else {
        allPriced = false;
      }
      final short = sale && pr.toSmallestUnits(it.qty, unit) > pr.stock;
      lines.add(Padding(
        padding: const EdgeInsets.only(top: 6),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(
                child: Text(pr.name,
                    style: TextStyle(fontSize: AppText.body, fontWeight: FontWeight.w600, color: p.textDark))),
            Text(rate > 0 ? formatAmount(rate * it.qty) : '—',
                style: TextStyle(fontWeight: FontWeight.w700, color: p.navyInk, fontSize: AppText.body)),
          ]),
          Text(
              '${formatQty(it.qty)} $unit${rate > 0 ? ' × ${formatAmount(rate)}' : (sale ? '' : Loc.t(' × last rate', ' × پچھلا ریٹ'))}',
              style: TextStyle(color: p.textMuted, fontSize: AppText.small)),
          if (it.unsure)
            Text(Loc.t('Heard "${it.heard}" — check the item', '"${it.heard}" سنا — آئٹم چیک کریں'),
                style: TextStyle(color: p.orange, fontSize: AppText.caption)),
          if (it.alternatives.isNotEmpty)
            _chips(Loc.t('Or:', 'یا:'), [for (final a in it.alternatives) a.name],
                (i) {
              AiMemory.rememberItem(it.heard, it.alternatives[i].barcode);
              _replaceBill(index, c.withItem(n, it.alternatives[i]));
            }),
          if (short)
            Text(Loc.t('Stock is only ${pr.formatStockBreakdown()}', 'سٹاک صرف ${pr.formatStockBreakdown()} ہے'),
                style: TextStyle(color: p.orange, fontSize: AppText.caption)),
        ]),
      ));
    }
    final partyName = c.party.isEmpty ? (sale ? Loc.t('Walk-in', 'واک اِن') : Loc.t('Cash purchase', 'نقد خریداری')) : c.party;
    final modeLabel = switch (mode) {
      RateMode.shopkeeper => Loc.t('Shopkeeper', 'دکاندار'),
      RateMode.wholesale => Loc.t('Wholesale', 'تھوک'),
      RateMode.retail => Loc.t('Retail', 'پرچون'),
    };
    return Container(
      margin: const EdgeInsets.only(bottom: 10, right: 12),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: p.cardWhite,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: p.border),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Container(height: 3, color: AppBrand.champagne),
        Padding(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(
            sale
                ? Loc.t('Sale bill ready — check, then open', 'سیل بل تیار — چیک کر کے کھولیں')
                : Loc.t('Purchase ready — check, then open', 'خریداری تیار — چیک کر کے کھولیں'),
            style: TextStyle(color: p.textMuted, fontSize: AppText.small)),
        const SizedBox(height: 4),
        Text('$partyName${sale ? ' · $modeLabel' : ''}',
            style: TextStyle(fontWeight: FontWeight.w700, fontSize: AppText.title, color: p.textDark)),
        if (c.party.isNotEmpty && !c.partyKnown && c.partyAlternatives.isEmpty)
          Text(Loc.t('Not in your list — will be a new name', 'آپ کی لسٹ میں نہیں — نیا نام ہوگا'),
              style: TextStyle(color: p.orange, fontSize: AppText.caption)),
        if (!c.partyKnown && c.partyAlternatives.isNotEmpty)
          _chips(Loc.t('Did you mean:', 'کیا یہ مطلب تھا:'), c.partyAlternatives,
              (i) {
            AiMemory.rememberParty(c.party, c.partyAlternatives[i]);
            _replaceBill(index, c.withParty(c.partyAlternatives[i]));
          }),
        ...lines,
        if (c.missing.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(Loc.t('Not found: ${c.missing.join(', ')}', 'نہیں ملا: ${c.missing.join('، ')}'),
                style: TextStyle(color: p.red, fontSize: AppText.small)),
          ),
        if (total > 0) ...[
          Divider(height: 18, color: p.border),
          Row(children: [
            Expanded(
                child: Text(allPriced ? Loc.t('Total (approx.)', 'کل (اندازاً)') : Loc.t('Total so far', 'اب تک کل'),
                    style: TextStyle(fontWeight: FontWeight.w700, color: p.textDark))),
            Text(rsText(total),
                style: TextStyle(fontWeight: FontWeight.w800, fontSize: AppText.title, color: AppBrand.primary)),
          ]),
        ],
        const SizedBox(height: 10),
        SizedBox(
          width: double.infinity,
          child: FilledButton.icon(
            onPressed: () => _open(c),
            style: FilledButton.styleFrom(
                backgroundColor: AppBrand.champagne, foregroundColor: AppBrand.onFill(AppBrand.champagne)),
            icon: Icon(sale ? Icons.point_of_sale_rounded : Icons.inventory_2_outlined),
            label: Text(sale ? Loc.t('Open in Sale', 'سیل میں کھولیں') : Loc.t('Open in Purchase', 'خریداری میں کھولیں')),
          ),
        ),
      ]),
        ),
      ]),
    );
  }
}
