import 'package:flutter/material.dart';

import '../models/due_followup.dart';
import '../models/wasooli_plan.dart';
import '../theme/theme_manager.dart';
import '../utils/loc.dart';
import '../widgets/permission_guard.dart';
import 'collection_ticker_screen.dart';
import 'due_reminders_screen.dart';
import 'receivables_screen.dart';
import 'wasooli_screen.dart';

/// Wasooli — ab EK page ([WasooliScreen]): aaj ka kaam, "Wasooli shuru karo" (ek ek party), raat ki report.
/// Baqi screens (Aging, Display board, Bill-war tareekhen) "Mazeed" menu mein. Purani Autopilot list hata di —
/// "Wasooli shuru karo" wahi kaam karta hai.
///
/// Dashboard / notification wale purane rastay chalte rahen: [initialFilter] ko naye filter mein badla jata hai;
/// [initialTab] 2 = seedha "Kab se" (Aging).
class CollectionHubScreen extends StatelessWidget {
  final FollowUpFilter initialFilter;
  final int? initialTab;
  const CollectionHubScreen({super.key, this.initialFilter = FollowUpFilter.all, this.initialTab});

  static WasooliFilter _map(FollowUpFilter f) => switch (f) {
        FollowUpFilter.late || FollowUpFilter.brokenPromise => WasooliFilter.late,
        FollowUpFilter.collectToday || FollowUpFilter.today => WasooliFilter.today,
        _ => WasooliFilter.all,
      };

  @override
  Widget build(BuildContext context) {
    if (initialTab == 2) {
      return const PermissionGuard(permission: 'due_reminders', child: ReceivablesScreen());
    }
    final p = ThemeManager.palette;
    return PermissionGuard(
      permission: 'due_reminders',
      child: Scaffold(
        backgroundColor: p.bg,
        appBar: AppBar(
          backgroundColor: p.navy,
          foregroundColor: Colors.white,
          elevation: 0,
          title: Text(Loc.t('Collections', 'آج کس سے لینا ہے'),
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
          actions: [
            // Roz ka kaam isi page par (list + "Wasooli shuru karo"); baqi sab "Mazeed" mein.
            PopupMenuButton<int>(
              tooltip: Loc.t('More', 'مزید'),
              onSelected: (v) {
                final Widget page = switch (v) {
                  0 => const ReceivablesScreen(),
                  1 => const CollectionTickerScreen(),
                  _ => const DueRemindersScreen(),
                };
                Navigator.of(context).push(MaterialPageRoute(builder: (_) => page));
              },
              itemBuilder: (_) => [
                PopupMenuItem(value: 0, child: Text(Loc.t('Aging (how old)', 'کب سے باقی'))),
                PopupMenuItem(value: 1, child: Text(Loc.t('Shop display board (TV)', 'دکان کا ڈسپلے بورڈ'))),
                PopupMenuItem(value: 2, child: Text(Loc.t('Bill-wise due dates', 'بل وار تاریخیں'))),
              ],
            ),
          ],
        ),
        body: WasooliScreen(initialFilter: _map(initialFilter)),
      ),
    );
  }
}
