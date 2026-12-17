import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../services/session.dart';
import '../sync/device_tag.dart';
import '../theme/theme_manager.dart';
import '../utils/loc.dart';
import '../utils/money_format.dart';
import 'mart_repository.dart';

/// Counter: is device ka naam, shift band (galla gin kar), aaj sab counters ki sale, purani shifts.
/// Har device = ek counter (bill number ke aakhir mein device ka tag hota hai).
class CounterScreen extends StatefulWidget {
  const CounterScreen({super.key});

  @override
  State<CounterScreen> createState() => _CounterScreenState();
}

class _CounterScreenState extends State<CounterScreen> {
  String _name = '';
  int _shiftStart = 0;
  CounterTotals? _mine;
  List<CounterTotals>? _all;
  List<ShiftClose> _shifts = const [];
  DateTime _day = DateTime.now();

  @override
  void initState() {
    super.initState();
    _load();
  }

  int get _dayStart => DateTime(_day.year, _day.month, _day.day).millisecondsSinceEpoch;
  int get _dayEnd => DateTime(_day.year, _day.month, _day.day, 23, 59, 59, 999).millisecondsSinceEpoch;

  Future<void> _load() async {
    final repo = MartRepository.instance;
    final name = await repo.myCounterName();
    final start = await repo.myShiftStart();
    final now = DateTime.now().millisecondsSinceEpoch;
    final mineList = await repo.counterReport(start, now);
    final all = Session.isAdminOrManager ? await repo.counterReport(_dayStart, _dayEnd) : null;
    final shifts = await repo.shifts(since: _dayStart);
    if (!mounted) return;
    setState(() {
      _name = name;
      _shiftStart = start;
      _mine = mineList.where((t) => t.tag == DeviceTag.current).firstOrNull ?? CounterTotals(DeviceTag.current, name);
      _all = all;
      _shifts = shifts.where((s) => s.closedAt <= _dayEnd).toList();
    });
  }

  void _toast(String m) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  Future<void> _rename() async {
    final c = TextEditingController(text: _name);
    final v = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(Loc.t('Counter name', 'کاؤنٹر کا نام')),
        content: TextField(
          controller: c,
          autofocus: true,
          decoration: InputDecoration(hintText: Loc.t('e.g. Counter 1', 'مثلاً کاؤنٹر 1')),
          onSubmitted: (t) => Navigator.pop(ctx, t),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(Loc.t('Cancel', 'منسوخ'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, c.text), child: Text(Loc.t('Save', 'محفوظ'))),
        ],
      ),
    );
    c.dispose();
    if (v == null || v.trim().isEmpty) return;
    await MartRepository.instance.setMyCounterName(v);
    _load();
  }

  Future<void> _closeShift() async {
    final mine = _mine;
    if (mine == null) return;
    final opening = TextEditingController();
    final counted = TextEditingController();
    final note = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(builder: (ctx, setD) {
        final o = double.tryParse(opening.text.trim()) ?? 0;
        final cnt = double.tryParse(counted.text.trim());
        final expected = o + mine.cash;
        final diff = cnt == null ? null : cnt - expected;
        final p = ThemeManager.palette;
        return AlertDialog(
          title: Text(Loc.t('Close shift', 'شفٹ بند کریں')),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(Loc.t('Cash sales this shift: ${rsText(mine.cash)}', 'اس شفٹ کی نقد سیل: ${rsText(mine.cash)}'),
                  style: const TextStyle(fontWeight: FontWeight.w700)),
              const SizedBox(height: 10),
              TextField(
                controller: opening,
                keyboardType: TextInputType.number,
                onChanged: (_) => setD(() {}),
                decoration: InputDecoration(
                    labelText: Loc.t('Opening cash in drawer (float)', 'شروع میں گلّے میں رقم'), border: const OutlineInputBorder()),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: counted,
                autofocus: true,
                keyboardType: TextInputType.number,
                onChanged: (_) => setD(() {}),
                decoration: InputDecoration(labelText: Loc.t('Cash counted now', 'ابھی گنی ہوئی رقم'), border: const OutlineInputBorder()),
              ),
              const SizedBox(height: 10),
              Text('${Loc.t('Should be', 'ہونی چاہیے')}: ${rsText(expected)}'),
              if (diff != null)
                Text(
                  diff.abs() < 0.5
                      ? Loc.t('✓ Matches', '✓ برابر')
                      : (diff > 0
                          ? Loc.t('Extra ${rsText(diff)}', 'زیادہ ${rsText(diff)}')
                          : Loc.t('Short ${rsText(-diff)}', 'کم ${rsText(-diff)}')),
                  style: TextStyle(
                      fontWeight: FontWeight.w800, color: diff.abs() < 0.5 ? p.flatTealFg : (diff > 0 ? p.amber : p.red)),
                ),
              const SizedBox(height: 10),
              TextField(
                controller: note,
                decoration: InputDecoration(labelText: Loc.t('Note (optional)', 'نوٹ (اختیاری)'), border: const OutlineInputBorder()),
              ),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(Loc.t('Cancel', 'منسوخ'))),
            FilledButton(onPressed: cnt == null ? null : () => Navigator.pop(ctx, true), child: Text(Loc.t('Close shift', 'شفٹ بند'))),
          ],
        );
      }),
    );
    if (ok == true) {
      try {
        final s = await MartRepository.instance.closeShift(
          from: _shiftStart,
          totals: mine,
          opening: double.tryParse(opening.text.trim()) ?? 0,
          counted: double.tryParse(counted.text.trim()) ?? 0,
          note: note.text,
        );
        _toast(Loc.t('Shift closed. Difference: ${rsText(s.difference)}', 'شفٹ بند۔ فرق: ${rsText(s.difference)}'));
      } catch (e) {
        _toast('$e');
      }
      await _load();
    }
    opening.dispose();
    counted.dispose();
    note.dispose();
  }

  Widget _fact(AppPalette p, String label, String value, {Color? color}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(children: [
          Expanded(child: Text(label, style: TextStyle(color: p.textMuted))),
          Text(value, style: TextStyle(fontWeight: FontWeight.w800, color: color ?? p.textDark)),
        ]),
      );

  Widget _card(AppPalette p, {required Widget child}) => Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: p.cardWhite, borderRadius: BorderRadius.circular(16), border: Border.all(color: p.border)),
        child: child,
      );

  @override
  Widget build(BuildContext context) {
    final p = ThemeManager.palette;
    final mine = _mine;
    final t = DateFormat('h:mm a');
    final dayLabel = DateFormat('d MMM yyyy').format(_day);
    return Scaffold(
      backgroundColor: p.bg,
      appBar: AppBar(title: Text(Loc.t('Counter & Shift', 'کاؤنٹر اور شفٹ'))),
      body: mine == null
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(padding: const EdgeInsets.all(12), children: [
                _card(p,
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      Row(children: [
                        Icon(Icons.point_of_sale_rounded, color: p.navyInk),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(_name.isEmpty ? Loc.t('This counter (no name)', 'یہ کاؤنٹر (نام نہیں)') : _name,
                              style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: p.textDark)),
                        ),
                        TextButton.icon(onPressed: _rename, icon: const Icon(Icons.edit, size: 18), label: Text(Loc.t('Name', 'نام'))),
                      ]),
                      Text(
                          '${Loc.t('Cashier', 'کیشیئر')}: ${Session.displayName.isEmpty ? (Session.username ?? '—') : Session.displayName}'
                          ' · ${Loc.t('Shift from', 'شفٹ')} ${t.format(DateTime.fromMillisecondsSinceEpoch(_shiftStart))}',
                          style: TextStyle(color: p.textMuted, fontSize: 12.5)),
                      const Divider(height: 20),
                      _fact(p, Loc.t('Bills', 'بل'), '${mine.bills}'),
                      _fact(p, Loc.t('Sale', 'سیل'), rsText(mine.sale)),
                      _fact(p, Loc.t('Cash', 'نقد'), rsText(mine.cash), color: p.flatTealFg),
                      _fact(p, Loc.t('Bank / card / wallet', 'بینک / کارڈ / والٹ'), rsText(mine.bank)),
                      _fact(p, Loc.t('Credit (udhaar)', 'ادھار'), rsText(mine.credit), color: mine.credit > 0 ? p.red : null),
                      if (mine.refunds > 0) _fact(p, Loc.t('Returns paid back', 'واپسی ادا'), rsText(mine.refunds), color: p.red),
                      const SizedBox(height: 10),
                      FilledButton.icon(
                        onPressed: _closeShift,
                        icon: const Icon(Icons.lock_clock),
                        label: Text(Loc.t('Close shift (count cash)', 'شفٹ بند (گلّہ گنیں)')),
                      ),
                    ])),
                if (_all != null) ...[
                  Row(children: [
                    Expanded(
                      child: Text(Loc.t('All counters — $dayLabel', 'سب کاؤنٹر — $dayLabel'),
                          style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: p.textDark)),
                    ),
                    IconButton(
                      icon: const Icon(Icons.calendar_month),
                      onPressed: () async {
                        final d = await showDatePicker(
                            context: context, initialDate: _day, firstDate: DateTime(2020), lastDate: DateTime.now());
                        if (d != null) {
                          _day = d;
                          _load();
                        }
                      },
                    ),
                  ]),
                  if (_all!.isEmpty)
                    Padding(padding: const EdgeInsets.all(12), child: Text(Loc.t('No sales.', 'کوئی سیل نہیں۔')))
                  else ...[
                    for (final c in _all!)
                      _card(p,
                          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                            Row(children: [
                              Expanded(
                                  child: Text('${c.label}${c.tag == DeviceTag.current ? Loc.t('  (this)', '  (یہ)') : ''}',
                                      style: const TextStyle(fontWeight: FontWeight.w800))),
                              Text(rsText(c.sale), style: TextStyle(fontWeight: FontWeight.w800, color: p.navyInk)),
                            ]),
                            Text(
                              '${c.bills} ${Loc.t('bills', 'بل')} · ${Loc.t('cash', 'نقد')} ${rsText(c.cash)} · ${Loc.t('bank', 'بینک')} ${rsText(c.bank)}'
                              '${c.credit > 0 ? ' · ${Loc.t('credit', 'ادھار')} ${rsText(c.credit)}' : ''}'
                              '${c.discount > 0 ? ' · ${Loc.t('discount', 'ڈسکاؤنٹ')} ${rsText(c.discount)}' : ''}',
                              style: TextStyle(color: p.textMuted, fontSize: 12.5),
                            ),
                          ])),
                    _card(p,
                        child: Column(children: [
                          _fact(p, Loc.t('Total sale', 'کل سیل'), rsText(_all!.fold(0.0, (s, c) => s + c.sale))),
                          _fact(p, Loc.t('Total cash', 'کل نقد'), rsText(_all!.fold(0.0, (s, c) => s + c.cash)), color: p.flatTealFg),
                          _fact(p, Loc.t('Total bank', 'کل بینک'), rsText(_all!.fold(0.0, (s, c) => s + c.bank))),
                        ])),
                  ],
                ],
                if (_shifts.isNotEmpty) ...[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(4, 6, 4, 8),
                    child: Text(Loc.t('Shifts closed — $dayLabel', 'بند شفٹیں — $dayLabel'),
                        style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: p.textDark)),
                  ),
                  for (final s in _shifts.where((s) => Session.isAdminOrManager || s.tag == DeviceTag.current))
                    _card(p,
                        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                          Row(children: [
                            Expanded(
                              child: Text('${s.counter.isEmpty ? 'Counter ${s.tag}' : s.counter} · ${s.cashier}',
                                  style: const TextStyle(fontWeight: FontWeight.w800)),
                            ),
                            Text(
                              s.difference.abs() < 0.5
                                  ? '✓'
                                  : (s.difference > 0 ? '+${rsText(s.difference)}' : '−${rsText(-s.difference)}'),
                              style: TextStyle(
                                  fontWeight: FontWeight.w800,
                                  color: s.difference.abs() < 0.5 ? p.flatTealFg : (s.difference > 0 ? p.amber : p.red)),
                            ),
                          ]),
                          Text(
                            '${t.format(DateTime.fromMillisecondsSinceEpoch(s.openedAt))} – ${t.format(DateTime.fromMillisecondsSinceEpoch(s.closedAt))}'
                            ' · ${s.bills} ${Loc.t('bills', 'بل')} · ${Loc.t('sale', 'سیل')} ${rsText(s.sale)}'
                            ' · ${Loc.t('should be', 'ہونا چاہیے')} ${rsText(s.expected)} · ${Loc.t('counted', 'گنا')} ${rsText(s.counted)}'
                            '${s.note.isEmpty ? '' : '\n${s.note}'}',
                            style: TextStyle(color: p.textMuted, fontSize: 12.5),
                          ),
                        ])),
                ],
              ]),
            ),
    );
  }
}
