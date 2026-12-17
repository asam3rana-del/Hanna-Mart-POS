import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../db/due_followup_repository.dart';
import '../db/wasooli_repository.dart';
import '../models/due_followup.dart';
import '../models/wasooli_plan.dart';
import '../utils/loc.dart';
import '../utils/wasooli_report.dart';
import 'whatsapp_sender.dart';

/// Wasooli ke chhote kaam jo list aur "ek ek party" dono jagah lagte hain.

/// "Agli tareekh": aaj nahi — [dateMillis] (din ki shuruaat) ko phir list mein. Aaj ke kaam mein "ho gaya".
Future<void> wasooliNextDate(WasooliRow r, int dateMillis) async {
  final id = r.party.partyId;
  if (id == null) return;
  final d = DateTime.fromMillisecondsSinceEpoch(dateMillis);
  await DueFollowUpRepository.instance.add(
    partyId: id,
    partyName: r.party.partyName,
    method: FollowUpMethod.note,
    outcome: FollowUpOutcome.noAnswer,
    nextFollowUp: DateTime(d.year, d.month, d.day).millisecondsSinceEpoch,
    note: 'Agli tareekh ${d.day}/${d.month}',
  );
}

/// Agli tareekh chunne ki sheet: Kal · 3 din · 1 hafta · Mahine ke aakhir · Calendar. null = cancel.
Future<int?> pickNextDate(BuildContext context, {String title = ''}) async {
  final now = DateTime.now();
  DateTime day(int add) => DateTime(now.year, now.month, now.day + add);
  final monthEnd = DateTime(now.year, now.month + 1, 0);
  final options = <(String, DateTime)>[
    (Loc.t('Tomorrow', 'کل'), day(1)),
    (Loc.t('In 3 days', '3 دن بعد'), day(3)),
    (Loc.t('In 1 week', '1 ہفتے بعد'), day(7)),
    (Loc.t('Month end', 'مہینے کے آخر'), monthEnd.day == now.day ? DateTime(now.year, now.month + 2, 0) : monthEnd),
  ];
  String fmt(DateTime d) => '${d.day}/${d.month}';
  final picked = await showModalBottomSheet<Object>(
    context: context,
    showDragHandle: true,
    builder: (ctx) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(title.isEmpty ? Loc.t('Next date', 'اگلی تاریخ') : title,
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
          const SizedBox(height: 12),
          GridView.count(
            crossAxisCount: 2,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 8,
            crossAxisSpacing: 8,
            childAspectRatio: 3.2,
            children: [
              for (final o in options)
                OutlinedButton(
                  onPressed: () => Navigator.pop(ctx, o.$2),
                  child: Text('${o.$1} · ${fmt(o.$2)}', style: const TextStyle(fontWeight: FontWeight.w700)),
                ),
            ],
          ),
          const SizedBox(height: 8),
          SizedBox(
            height: 48,
            child: FilledButton.icon(
              onPressed: () => Navigator.pop(ctx, 'cal'),
              icon: const Icon(Icons.calendar_month_rounded),
              label: Text(Loc.t('Pick from calendar', 'کیلنڈر سے چنیں')),
            ),
          ),
        ]),
      ),
    ),
  );
  if (picked is DateTime) return picked.millisecondsSinceEpoch;
  if (picked != 'cal' || !context.mounted) return null;
  final d = await showDatePicker(
    context: context,
    initialDate: day(1),
    firstDate: day(1),
    lastDate: DateTime(now.year + 2, now.month, now.day),
  );
  return d?.millisecondsSinceEpoch;
}

const _reportPhoneKey = 'wasooli_report_phone';

/// Aaj ki wasooli report malik ke WhatsApp par. Number pehli dafa poochh kar yaad rakhta hai
/// ([changeNumber] = dobara poochho).
Future<void> sendWasooliReport(BuildContext context, {WasooliDay? day, bool changeNumber = false}) async {
  final prefs = await SharedPreferences.getInstance();
  var phone = changeNumber ? '' : (prefs.getString(_reportPhoneKey) ?? '');
  if (phone.trim().isEmpty) {
    if (!context.mounted) return;
    final entered = await askWhatsAppNumber(context);
    if (entered == null) return;
    phone = entered;
    await prefs.setString(_reportPhoneKey, phone);
  }
  final d = day ?? await WasooliRepository.instance.load();
  final shop = await loadShopHeader();
  final text = buildWasooliReport(
    rows: d.rows,
    paidToday: d.paidToday,
    nowMillis: DateTime.now().millisecondsSinceEpoch,
    shop: shop.name,
  );
  if (!context.mounted) return;
  await sendOnWhatsApp(context, phone: phone, text: text);
}

/// Report ka number badalna (lambi dabane par).
Future<void> changeWasooliReportNumber(BuildContext context) => sendWasooliReport(context, changeNumber: true);

