import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../db/wasooli_repository.dart';
import '../models/due_followup.dart';
import '../models/wasooli_plan.dart';
import '../services/collection_actions.dart';
import '../services/wasooli_actions.dart';
import '../theme/theme_manager.dart';
import '../utils/loc.dart';
import '../widgets/app_ui.dart';
import '../widgets/party_avatar.dart';
import 'followup_sheets.dart' show followUpOutcomeLabel;
import 'wasooli_screen.dart' show urgencyChip, urgencyColors, urgencyNote;
import 'wasooli_sheets.dart';

// Rang theme se (design system — widgets/app_ui.dart). Upar ki navy patti ke safed rang wese hi.
Color get _green => AppTone.good.fg;
Color get _red => AppTone.bad.fg;
Color get _blue => AppTone.info.fg;
Color get _purple => AppTone.special.fg;
Color get _muted => ThemeManager.palette.textMuted;
Color get _surface => ThemeManager.palette.cardWhite;

/// "Wasooli shuru karo": aaj ke baqi kaam ki parties EK EK kar ke — bari card, 5 button
/// (Call · WhatsApp · Wada · Kal · Paisa mila) aur "Chhoro". Kaam hote hi agli party; upar "5 / 12".
/// Khatam par: report WhatsApp par.
class WasooliRunScreen extends StatefulWidget {
  const WasooliRunScreen({super.key});

  @override
  State<WasooliRunScreen> createState() => _WasooliRunScreenState();
}

class _WasooliRunScreenState extends State<WasooliRunScreen> {
  WasooliDay? _day;
  String? _error;
  bool _busy = false;
  final _skipped = <int>{}; // is dafa "Chhoro" kiye (log nahi hote, sirf is daur se bahar)

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final d = await WasooliRepository.instance.load();
      if (mounted) {
        setState(() {
          _day = d;
          _error = null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  List<WasooliRow> get _queue => [
        for (final r in _day?.todo ?? const <WasooliRow>[])
          if (!_skipped.contains(r.party.partyId)) r,
      ];

  Future<void> _do(Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
    await _load();
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _call(WasooliRow r) async {
    final phone = r.party.partyPhone.trim();
    if (phone.isNotEmpty) {
      try {
        await launchUrl(Uri(scheme: 'tel', path: phone));
      } catch (_) {}
    }
    if (!mounted) return;
    await showRabtaSheet(context, row: r, method: FollowUpMethod.call);
  }

  @override
  Widget build(BuildContext context) {
    final p = ThemeManager.palette;
    final day = _day;
    final prog = day?.progress ?? WasooliProgress.empty;
    final queue = _queue;
    return Scaffold(
      backgroundColor: p.bg,
      appBar: AppBar(
        backgroundColor: p.navy,
        foregroundColor: Colors.white,
        title: Text(Loc.t('Collection', 'وصولی'), style: const TextStyle(fontWeight: FontWeight.bold)),
        actions: [
          if (day != null)
            Center(
              child: Padding(
                padding: const EdgeInsets.only(right: 16),
                child: Text('${prog.done} / ${prog.total}',
                    style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: Colors.white)),
              ),
            ),
        ],
        bottom: day == null
            ? null
            : PreferredSize(
                preferredSize: const Size.fromHeight(6),
                child: LinearProgressIndicator(
                  value: prog.fraction,
                  minHeight: 6,
                  backgroundColor: Colors.white24,
                  valueColor: const AlwaysStoppedAnimation(Color(0xFF4ADE80)),
                ),
              ),
      ),
      body: day == null
          ? Center(child: _error == null ? const CircularProgressIndicator() : Text(_error!))
          : queue.isEmpty
              ? _finished(day, prog)
              : _current(queue.first, queue.length, day),
    );
  }

  Widget _finished(WasooliDay day, WasooliProgress prog) => Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(Icons.celebration_rounded, size: 64, color: _green),
            const SizedBox(height: 12),
            Text(Loc.t('Done for today!', 'آج کا کام ختم!'), style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800)),
            const SizedBox(height: 8),
            Text(
              Loc.t('Received today: ${wasooliRs(prog.received)} from ${prog.receivedParties}',
                  'آج ملا: ${wasooliRs(prog.received)} (${prog.receivedParties} سے)'),
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 16),
            ),
            if (_skipped.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(Loc.t('${_skipped.length} skipped — still in the list', '${_skipped.length} چھوڑے — فہرست میں باقی'),
                  style: TextStyle(color: _muted)),
              TextButton(
                onPressed: () => setState(_skipped.clear),
                child: Text(Loc.t('Go through skipped', 'چھوڑے ہوئے دوبارہ')),
              ),
            ],
            const SizedBox(height: 20),
            SizedBox(
              width: double.infinity,
              height: 54,
              child: FilledButton.icon(
                onPressed: () => sendWasooliReport(context, day: day),
                icon: const Icon(Icons.send_rounded),
                label: Text(Loc.t("Send today's report", 'آج کی رپورٹ بھیجیں'), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
              ),
            ),
            const SizedBox(height: 8),
            TextButton(onPressed: () => Navigator.pop(context), child: Text(Loc.t('Close', 'بند کریں'))),
          ]),
        ),
      );

  Widget _current(WasooliRow r, int left, WasooliDay day) {
    final (fg, bg) = urgencyColors(r.urgency);
    final last = r.entries.isEmpty ? null : r.entries.first;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
      children: [
        Text(Loc.t('$left left', '$left باقی'),
            style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: _muted)),
        const SizedBox(height: 8),
        Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(color: _surface, borderRadius: BorderRadius.circular(20)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              PartyAvatar(isCustomer: true, partyId: r.party.partyId, name: r.party.partyName, radius: 28),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(r.party.partyName, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
                  if (r.party.partyPhone.trim().isNotEmpty)
                    Text(r.party.partyPhone, style: TextStyle(fontSize: 12.5, color: _muted)),
                ]),
              ),
            ]),
            const SizedBox(height: 14),
            Text(wasooliRs(r.total), style: const TextStyle(fontSize: 32, fontWeight: FontWeight.w900)),
            const SizedBox(height: 8),
            Wrap(spacing: 8, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(10)),
                child: Text(urgencyChip(r), style: TextStyle(color: fg, fontSize: 14, fontWeight: FontWeight.w800)),
              ),
              Text(urgencyNote(r), style: TextStyle(fontSize: 14, color: _muted)),
              if (r.brokenCount > 0)
                Text(Loc.t('promise broken ${r.brokenCount}x', '${r.brokenCount} دفعہ وعدہ ٹوٹا'),
                    style: TextStyle(fontSize: 12.5, color: _red, fontWeight: FontWeight.w700)),
            ]),
            if (last != null) ...[
              const SizedBox(height: 10),
              Text(
                '${Loc.t('Last', 'پچھلی بات')}: ${wasooliDate(last.createdAt)} · ${followUpOutcomeLabel(last.outcome)}'
                '${last.note.trim().isEmpty ? '' : ' · ${last.note.trim()}'}',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12.5, color: _muted),
              ),
            ],
          ]),
        ),
        const SizedBox(height: 16),
        Row(children: [
          _big(Loc.t('Call', 'کال'), Icons.call, _blue, () => _do(() => _call(r))),
          const SizedBox(width: 10),
          _big(Loc.t('WhatsApp', 'واٹس ایپ'), Icons.chat, _green, () => _do(() => sendReminderTo(context, r.party))),
        ]),
        const SizedBox(height: 10),
        Row(children: [
          _big(Loc.t('Promise', 'وعدہ'), Icons.event_available, _purple,
              () => _do(() => showRabtaSheet(context, row: r, method: FollowUpMethod.note, startWithPromise: true))),
          const SizedBox(width: 10),
          _big(Loc.t('Next date', 'اگلی تاریخ'), Icons.event_repeat_rounded, _muted, () async {
            final d = await pickNextDate(context, title: r.party.partyName);
            if (d != null) await _do(() => wasooliNextDate(r, d));
          }),
        ]),
        const SizedBox(height: 10),
        SizedBox(
          height: 60,
          child: FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: _green, foregroundColor: _surface,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            ),
            onPressed: _busy || r.party.partyId == null
                ? null
                : () => _do(() => receiveFromParty(context, partyId: r.party.partyId!, partyName: r.party.partyName, due: r.total)),
            icon: const Icon(Icons.payments_rounded),
            label: Text(Loc.t('Got paid', 'پیسے ملے'), style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800)),
          ),
        ),
        const SizedBox(height: 6),
        TextButton.icon(
          onPressed: _busy ? null : () => setState(() => _skipped.add(r.party.partyId ?? -1)),
          icon: const Icon(Icons.skip_next_rounded),
          label: Text(Loc.t('Skip for now', 'ابھی چھوڑیں')),
        ),
      ],
    );
  }

  Widget _big(String label, IconData icon, Color color, VoidCallback onTap) => Expanded(
        child: SizedBox(
          height: 56,
          child: OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              foregroundColor: color,
              side: BorderSide(color: color.withValues(alpha: 0.5), width: 1.5),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              backgroundColor: _surface,
            ),
            onPressed: _busy ? null : onTap,
            icon: Icon(icon),
            label: FittedBox(child: Text(label, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700))),
          ),
        ),
      );
}
