import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:share_plus/share_plus.dart';

import '../db/daily_report_repository.dart';
import '../db/user_repository.dart';
import '../theme/theme_manager.dart';
import '../utils/loc.dart';
import '../widgets/app_ui.dart';

/// Din ki Report: ek din ka poora khulasa + WhatsApp / share. Reports aur Dashboard se khulti hai.
class DailyReportScreen extends StatefulWidget {
  const DailyReportScreen({super.key});

  @override
  State<DailyReportScreen> createState() => _DailyReportScreenState();
}

class _DailyReportScreenState extends State<DailyReportScreen> {
  DateTime _day = DateTime.now();
  ReportSpan _span = ReportSpan.day;
  DailyReport? _data;
  String? _error;
  bool _loading = true;
  String _shop = '';

  @override
  void initState() {
    super.initState();
    UserRepository.instance.getSetting('shop_name').then((v) {
      if (mounted) setState(() => _shop = v?.trim() ?? '');
    });
    _load();
  }

  bool get _isToday {
    final n = DateTime.now();
    return _day.year == n.year && _day.month == n.month && _day.day == n.day;
  }

  /// Chuna hua arsa abhi wala (aaj / is hafte / is mahine) hai? To aage nahi ja sakte.
  bool get _isCurrent {
    final (_, end) = spanBounds(_span, _day);
    return !end.isBefore(DateTime.now()) || _isToday;
  }

  String get _barLabel {
    final (s, _) = spanBounds(_span, _day);
    final cur = _isCurrent;
    switch (_span) {
      case ReportSpan.day:
        return cur
            ? '${Loc.t('Today', 'آج')} • ${DateFormat('dd MMM yyyy').format(_day)}'
            : DateFormat('EEE, dd MMM yyyy').format(_day);
      case ReportSpan.week:
        return cur
            ? '${Loc.t('This week', 'یہ ہفتہ')} • ${reportSpanLabel(_span, s)}'
            : reportSpanLabel(_span, s);
      case ReportSpan.month:
        return cur ? '${Loc.t('This month', 'یہ مہینہ')} • ${reportSpanLabel(_span, s)}' : reportSpanLabel(_span, s);
    }
  }

  void _setSpan(ReportSpan s) {
    if (s == _span) return;
    _span = s;
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final d = await DailyReportRepository.instance.load(_day, span: _span);
      if (!mounted) return;
      setState(() {
        _data = d;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString().replaceFirst('Bad state: ', '');
        _loading = false;
      });
    }
  }

  void _shift(int step) {
    final next = shiftSpan(_span, _day, step);
    if (next.isAfter(DateTime.now())) return;
    _day = next;
    _load();
  }

  Future<void> _pick() async {
    final d = await showDatePicker(
      context: context,
      initialDate: _day,
      firstDate: DateTime(2020),
      lastDate: DateTime.now(),
    );
    if (d == null) return;
    _day = d;
    _load();
  }

  Future<void> _share() async {
    final d = _data;
    if (d == null) return;
    final text = dailyReportText(d, shopName: _shop);
    try {
      await Share.share(text);
    } catch (_) {
      // PC / kuch devices par share sheet na khule to clipboard.
      await Clipboard.setData(ClipboardData(text: text));
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(Loc.t('Report copied — paste in WhatsApp', 'رپورٹ کاپی ہو گئی — واٹس ایپ میں پیسٹ کریں'))));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = ThemeManager.palette;
    return Scaffold(
      backgroundColor: p.bg,
      appBar: AppBar(
        backgroundColor: p.navy,
        foregroundColor: Colors.white,
        title: Text(reportSpanTitle(_span)),
        actions: [
          IconButton(
            tooltip: Loc.t('Copy', 'کاپی'),
            icon: const Icon(Icons.copy),
            onPressed: _data == null
                ? null
                : () async {
                    await Clipboard.setData(ClipboardData(text: dailyReportText(_data!, shopName: _shop)));
                    if (context.mounted) {
                      ScaffoldMessenger.of(context)
                          .showSnackBar(SnackBar(content: Text(Loc.t('Report copied', 'رپورٹ کاپی ہو گئی'))));
                    }
                  },
          ),
        ],
      ),
      floatingActionButton: _data == null
          ? null
          : FloatingActionButton.extended(
              onPressed: _share,
              backgroundColor: AppTone.whatsApp,
              foregroundColor: Colors.white,
              icon: const Icon(Icons.send),
              label: Text(Loc.t('Send on WhatsApp', 'واٹس ایپ پر بھیجیں')),
            ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 900),
          child: Column(children: [
            _spanBar(p),
            _dateBar(p),
            Expanded(child: _body(p)),
          ]),
        ),
      ),
    );
  }

  /// Din / Hafta / Mahina.
  Widget _spanBar(AppPalette p) {
    Widget chip(ReportSpan s, String label, IconData icon) {
      final on = _span == s;
      return Expanded(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () => _setSpan(s),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 150),
              padding: const EdgeInsets.symmetric(vertical: 10),
              decoration: BoxDecoration(
                color: on ? p.navy : p.cardWhite,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: on ? p.navy : p.border),
              ),
              child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                Icon(icon, size: 16, color: on ? Colors.white : p.navyInk),
                const SizedBox(width: 6),
                Text(label,
                    style: TextStyle(
                        fontWeight: FontWeight.w700, fontSize: 14, color: on ? Colors.white : p.textDark)),
              ]),
            ),
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 12, 8, 0),
      child: Row(children: [
        chip(ReportSpan.day, Loc.t('Day', 'دن'), Icons.today_outlined),
        chip(ReportSpan.week, Loc.t('Week', 'ہفتہ'), Icons.view_week_outlined),
        chip(ReportSpan.month, Loc.t('Month', 'مہینہ'), Icons.calendar_month_outlined),
      ]),
    );
  }

  Widget _dateBar(AppPalette p) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
      child: Row(children: [
        IconButton(onPressed: () => _shift(-1), icon: const Icon(Icons.chevron_left)),
        Expanded(
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: _pick,
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 12),
              decoration: BoxDecoration(
                color: p.cardWhite,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: p.border),
              ),
              child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                Icon(Icons.calendar_today_outlined, size: 18, color: p.navyInk),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    _barLabel,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontWeight: FontWeight.w800, color: p.textDark, fontSize: 16),
                  ),
                ),
              ]),
            ),
          ),
        ),
        IconButton(onPressed: _isCurrent ? null : () => _shift(1), icon: const Icon(Icons.chevron_right)),
      ]),
    );
  }

  Widget _body(AppPalette p) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(_error!, textAlign: TextAlign.center, style: TextStyle(color: p.red)),
        ),
      );
    }
    final d = _data!;
    final r = d.report;
    final lines = dailyReportLines(d);
    // SAADA: ek card, har line "naam ..... raqam"; khaas lines (Sale, Cash bacha, Munafa) motay.
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 96),
        children: [
          Container(
            decoration: BoxDecoration(
              color: p.cardWhite,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: p.border),
            ),
            child: Column(children: [
              for (var i = 0; i < lines.length; i++) ...[
                if (i > 0) Divider(height: 1, color: p.border),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
                  child: Row(children: [
                    Expanded(
                      child: Text(lines[i].$1,
                          style: TextStyle(
                              fontSize: 16,
                              fontWeight: lines[i].$3 ? FontWeight.w800 : FontWeight.w500,
                              color: p.textDark)),
                    ),
                    Text(lines[i].$2,
                        style: TextStyle(
                            fontSize: lines[i].$3 ? 16.5 : 15,
                            fontWeight: lines[i].$3 ? FontWeight.w800 : FontWeight.w600,
                            color: p.textDark)),
                  ]),
                ),
              ],
            ]),
          ),
          if (r.topProducts.isNotEmpty) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 14, 4, 8),
              child: Text(Loc.t('TOP ITEMS', 'زیادہ بکنے والے'),
                  style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, letterSpacing: 0.8, color: p.textMuted)),
            ),
            Container(
              decoration: BoxDecoration(
                color: p.cardWhite,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: p.border),
              ),
              child: Column(children: [
                for (var i = 0; i < r.topProducts.length; i++)
                  ListTile(
                    dense: true,
                    leading: CircleAvatar(
                      radius: 14,
                      backgroundColor: p.flatBlueBg,
                      child: Text('${i + 1}', style: TextStyle(color: p.flatBlueFg, fontWeight: FontWeight.bold)),
                    ),
                    title: Text(r.topProducts[i].product),
                    trailing: Text(
                      r.topProducts[i].totalQty == r.topProducts[i].totalQty.roundToDouble()
                          ? r.topProducts[i].totalQty.toInt().toString()
                          : r.topProducts[i].totalQty.toStringAsFixed(2),
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                  ),
              ]),
            ),
          ],
        ],
      ),
    );
  }
}
