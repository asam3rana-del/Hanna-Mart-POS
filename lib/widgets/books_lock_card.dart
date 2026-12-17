import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../db/books_lock.dart';
import '../theme/theme_manager.dart';
import '../utils/loc.dart';
import 'app_ui.dart';

/// Settings > Admin: "Din band" (books lock) — kis din tak hisaab band hai; band karo / dobara kholo.
class BooksLockCard extends StatefulWidget {
  const BooksLockCard({super.key});

  @override
  State<BooksLockCard> createState() => _BooksLockCardState();
}

class _BooksLockCardState extends State<BooksLockCard> {
  int? _until;
  final _fmt = DateFormat('dd MMM yyyy');

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final u = await BooksLock.closedUntil();
    if (mounted) setState(() => _until = u);
  }

  Future<void> _close() async {
    final now = DateTime.now();
    final day = await showDatePicker(
      context: context,
      initialDate: DateTime(now.year, now.month, now.day - 1),
      firstDate: DateTime(2015),
      lastDate: now,
      helpText: Loc.t('Close books up to (including) this day', 'اس دن (سمیت) تک کھاتے بند کریں'),
    );
    if (day == null || !mounted) return;
    final ok = await AppDialogs.confirm(
      context,
      title: Loc.t('Close books?', 'کھاتے بند کریں؟'),
      message: Loc.t(
          'Up to ${_fmt.format(day)} no bill, payment or return can be added, edited, returned or deleted on any device. '
              'Only the Admin can reopen.',
          '${_fmt.format(day)} تک کسی ڈیوائس پر کوئی بل، ادائیگی یا واپسی نہ نئی بنے گی، نہ بدلے گی، نہ حذف ہو گی۔ '
              'صرف ایڈمن دوبارہ کھول سکتا ہے۔'),
      okLabel: Loc.t('Close books', 'کھاتے بند کریں'),
    );
    if (!ok || !mounted) return;
    try {
      await BooksLock.closeThrough(day);
      if (mounted) AppToast.success(context, Loc.t('Books closed', 'کھاتے بند ہو گئے'));
    } catch (e) {
      if (mounted) AppToast.error(context, '$e');
    }
    await _load();
  }

  Future<void> _reopen() async {
    final ok = await AppDialogs.confirm(
      context,
      title: Loc.t('Reopen books?', 'کھاتے دوبارہ کھولیں؟'),
      message: Loc.t('Old bills and payments can be changed again.', 'پرانے بل اور ادائیگیاں پھر سے بدلی جا سکیں گی۔'),
      okLabel: Loc.t('Reopen', 'کھولیں'),
      danger: true,
    );
    if (!ok || !mounted) return;
    try {
      await BooksLock.reopen();
    } catch (e) {
      if (mounted) AppToast.error(context, '$e');
    }
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final p = ThemeManager.palette;
    final u = _until;
    final closed = u != null && u > 0;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(
        Loc.t('Lock old days so finished accounts cannot change by mistake (all devices).',
            'پرانے دن بند کریں تاکہ مکمل حساب غلطی سے نہ بدلے (سب ڈیوائسز پر)۔'),
        style: TextStyle(fontSize: AppText.small, color: p.textMuted),
      ),
      const SizedBox(height: 10),
      Row(children: [
        Icon(closed ? Icons.lock_rounded : Icons.lock_open_rounded, color: closed ? AppBrand.ink : p.textMuted),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            u == null
                ? '…'
                : closed
                    ? Loc.t('Closed up to ${_fmt.format(DateTime.fromMillisecondsSinceEpoch(u))}',
                        '${_fmt.format(DateTime.fromMillisecondsSinceEpoch(u))} تک بند')
                    : Loc.t('Not closed', 'بند نہیں'),
            style: TextStyle(fontSize: AppText.body, fontWeight: FontWeight.bold, color: p.textDark),
          ),
        ),
      ]),
      const SizedBox(height: 10),
      Row(children: [
        Expanded(
          child: FilledButton.icon(
            onPressed: _close,
            icon: const Icon(Icons.lock_outline_rounded, size: 18),
            label: Text(Loc.t('Close up to…', 'تک بند کریں…')),
          ),
        ),
        if (closed) ...[
          const SizedBox(width: 10),
          Expanded(
            child: OutlinedButton.icon(
              onPressed: _reopen,
              icon: const Icon(Icons.lock_open_rounded, size: 18),
              label: Text(Loc.t('Reopen', 'کھولیں')),
            ),
          ),
        ],
      ]),
    ]);
  }
}
