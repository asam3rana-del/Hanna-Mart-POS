import 'package:flutter/material.dart';

import '../services/permissions.dart';
import '../utils/loc.dart';
import '../widgets/permission_guard.dart';
import 'cash_register_screen.dart';
import 'cash_screen.dart';
import 'day_book_screen.dart';

enum GallaTab { cash, register, dayBook }

/// GALLA: paise ki teen screens ek jagah — neeche tab: Cash In/Out | Register (din ka galla khol / band) |
/// Day book (din ka roznamcha). Pehle teeno alag alag jagah se khulti thin. Har tab apni PURI purani screen hai
/// (kuch nahi hata); ijazat wahi: Cash / Register = `cash_register`, Day book = sab.
class GallaScreen extends StatefulWidget {
  final GallaTab initial;
  const GallaScreen({super.key, this.initial = GallaTab.dayBook});

  /// Jo tab is user ko dikhne chahiyen (PURE — test).
  static List<GallaTab> visibleTabs({required bool canCash}) =>
      [if (canCash) GallaTab.cash, if (canCash) GallaTab.register, GallaTab.dayBook];

  @override
  State<GallaScreen> createState() => _GallaScreenState();
}

class _GallaScreenState extends State<GallaScreen> {
  late final List<GallaTab> _tabs = GallaScreen.visibleTabs(canCash: Permissions.can('cash_register'));
  late int _index = _tabs.contains(widget.initial) ? _tabs.indexOf(widget.initial) : _tabs.length - 1;

  // Tab pehli dafa khulne par hi banti hai (teeno screens shuru mein DB na parhein).
  final Set<int> _built = {};

  Widget _screen(GallaTab t) => switch (t) {
        GallaTab.cash => const PermissionGuard(permission: 'cash_register', child: CashScreen()),
        GallaTab.register => const PermissionGuard(permission: 'cash_register', child: CashRegisterScreen()),
        GallaTab.dayBook => const DayBookScreen(),
      };

  @override
  Widget build(BuildContext context) {
    if (_tabs.length == 1) return _screen(_tabs.single);
    _built.add(_index);
    return Scaffold(
      body: IndexedStack(
        index: _index,
        children: [
          for (var i = 0; i < _tabs.length; i++) _built.contains(i) ? _screen(_tabs[i]) : const SizedBox.shrink(),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (i) => setState(() => _index = i),
        destinations: [
          for (final t in _tabs)
            switch (t) {
              GallaTab.cash => NavigationDestination(
                  icon: const Icon(Icons.swap_vert), label: Loc.t('Cash In/Out', 'کیش ان/آؤٹ')),
              GallaTab.register => NavigationDestination(
                  icon: const Icon(Icons.point_of_sale), label: Loc.t('Register', 'رجسٹر')),
              GallaTab.dayBook => NavigationDestination(
                  icon: const Icon(Icons.menu_book_outlined), label: Loc.t('Day book', 'روزنامچہ')),
            },
        ],
      ),
    );
  }
}
