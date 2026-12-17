import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../db/balance_audit_repository.dart';
import '../theme/theme_manager.dart';
import '../utils/loc.dart';
import '../utils/money_format.dart';
import '../widgets/app_ui.dart';

/// BALANCE HISTORY (audit trail): is party ke balance ki har tabdeeli — kab, kis wajah se, kis bill / payment se,
/// kitni, baad mein kitna, kis user ne. Sirf dekhne ke liye (kuch badal nahi sakte). Sirf is device ki tabdeeliyan.
class BalanceHistoryScreen extends StatefulWidget {
  final bool isCustomer;
  final int partyId;
  final String partyName;
  const BalanceHistoryScreen({super.key, required this.isCustomer, required this.partyId, this.partyName = ''});

  @override
  State<BalanceHistoryScreen> createState() => _BalanceHistoryScreenState();
}

class _BalanceHistoryScreenState extends State<BalanceHistoryScreen> {
  List<BalanceAuditEntry>? _rows;
  String? _error;
  final _fmt = DateFormat('dd MMM yyyy, hh:mm a');

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final rows = await BalanceAuditRepository.instance.forParty(customer: widget.isCustomer, partyId: widget.partyId);
      if (mounted) setState(() => _rows = rows);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = ThemeManager.palette;
    final rows = _rows;
    return Scaffold(
      backgroundColor: p.bg,
      appBar: AppBar(
        title: Text(widget.partyName.isEmpty
            ? Loc.t('Balance history', 'بیلنس ہسٹری')
            : '${Loc.t('Balance history', 'بیلنس ہسٹری')} · ${widget.partyName}'),
      ),
      body: _error != null
          ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(_error!)))
          : rows == null
              ? const Center(child: CircularProgressIndicator())
              : rows.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(28),
                        child: Text(
                          Loc.t('No balance changes recorded yet on this device.\nEvery new change will appear here.',
                              'اس ڈیوائس پر ابھی کوئی تبدیلی درج نہیں۔\nہر نئی تبدیلی یہاں نظر آئے گی۔'),
                          textAlign: TextAlign.center,
                          style: TextStyle(fontSize: AppText.body, color: p.textMuted),
                        ),
                      ),
                    )
                  : RefreshIndicator(
                      onRefresh: _load,
                      child: ListView.separated(
                        padding: const EdgeInsets.fromLTRB(14, 12, 14, 24),
                        itemCount: rows.length + 1,
                        separatorBuilder: (_, __) => const SizedBox(height: 8),
                        itemBuilder: (_, i) => i == 0 ? _note(p) : _tile(p, rows[i - 1]),
                      ),
                    ),
    );
  }

  Widget _note(AppPalette p) => Text(
        Loc.t('Every change to this balance on this device — read only.', 'اس ڈیوائس پر اس بیلنس کی ہر تبدیلی — صرف دیکھنے کے لیے۔'),
        style: TextStyle(fontSize: AppText.small, color: p.textMuted),
      );

  Widget _tile(AppPalette p, BalanceAuditEntry e) {
    final up = e.delta > 0;
    final tone = up ? AppTone.bad : AppTone.good; // balance barha (lena / dena barha) => laal; ghata => hara
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: p.cardWhite,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: p.border),
      ),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Container(
          width: 34,
          height: 34,
          decoration: BoxDecoration(color: tone.bg, shape: BoxShape.circle),
          child: Icon(up ? Icons.arrow_upward_rounded : Icons.arrow_downward_rounded, size: 18, color: tone.fg),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(BalanceReason.label(e.reason),
                style: TextStyle(fontSize: AppText.body, fontWeight: FontWeight.w700, color: p.textDark)),
            const SizedBox(height: 2),
            Text(
              [
                _fmt.format(DateTime.fromMillisecondsSinceEpoch(e.createdAt)),
                if (e.reference.trim().isNotEmpty) e.reference.trim(),
                if (e.username.trim().isNotEmpty) e.username.trim(),
              ].join('  ·  '),
              style: TextStyle(fontSize: AppText.caption, color: p.textMuted),
            ),
          ]),
        ),
        const SizedBox(width: 8),
        Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Text('${up ? '+' : '−'} ${rsText(e.delta.abs())}',
              style: TextStyle(fontSize: AppText.body, fontWeight: FontWeight.bold, color: tone.fg)),
          const SizedBox(height: 2),
          Text('${Loc.t('Balance', 'بیلنس')} ${rsText(e.balanceAfter)}',
              style: TextStyle(fontSize: AppText.caption, color: p.textMuted)),
        ]),
      ]),
    );
  }
}
