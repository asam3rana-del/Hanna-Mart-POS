import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../db/app_database.dart';
import '../utils/loc.dart';

/// Kiryana POS ke "extra" hisse — dukaan ke asal kaam (sale / purchase / khata / stock) se hat kar.
/// Settings > Extra tools se on / off. OFF karne se sirf menu / button chhupta hai — DATA KABHI NAHI MITTA,
/// dobara ON karte hi sab wapas. Har device ki apni pasand (sync nahi hoti).
///
/// Default (pehli dafa, setting pehle kabhi save nahi hui):
///  * PURANI dukaan (koi sale / item hai) => sab ON (kuch na badle);
///  * NAYI install => sirf wahi ON jis ka data hai (backup restore se aaya ho), baqi OFF — saaf POS.
enum ExtraTool { amanat, shopRent, workers, utilityBills, zakat, shellLedger }

class ExtraTools {
  ExtraTools._();

  /// Badalne par +1 — screens (Dashboard, Settings, Party) is ko sun kar dobara banti hain.
  static final ValueNotifier<int> revision = ValueNotifier<int>(0);
  static final Map<ExtraTool, bool> _on = {for (final t in ExtraTool.values) t: true};

  static String _key(ExtraTool t) => 'extra_tool_${t.name}';
  static const _kDecided = 'extra_tools_decided';

  /// Pehli dafa ka faisla. PURE — test/extra_tools_test.dart.
  static Map<ExtraTool, bool> firstDefaults({required bool existingShop, required Set<ExtraTool> withData}) => {
        for (final t in ExtraTool.values) t: existingShop || withData.contains(t),
      };

  /// Kis tool ka data maujood hai (har query alag — table na ho to woh tool "data nahi").
  static Future<(bool, Set<ExtraTool>)> _scan() async {
    final db = await AppDatabase.instance.database;
    Future<bool> any(String sql) async {
      try {
        return (await db.rawQuery(sql)).isNotEmpty;
      } catch (_) {
        return false;
      }
    }

    final existing = await any('SELECT 1 FROM sales LIMIT 1') || await any('SELECT 1 FROM products LIMIT 1');
    final data = <ExtraTool>{
      if (await any("SELECT 1 FROM customers WHERE kind IN ('amanat','loan') LIMIT 1")) ExtraTool.amanat,
      if (await any('SELECT 1 FROM shop_rents LIMIT 1')) ExtraTool.shopRent,
      if (await any('SELECT 1 FROM workers LIMIT 1')) ExtraTool.workers,
      if (await any('SELECT 1 FROM utility_bills LIMIT 1')) ExtraTool.utilityBills,
      if (await any('SELECT 1 FROM zakat_years LIMIT 1') || await any('SELECT 1 FROM zakat_payments LIMIT 1'))
        ExtraTool.zakat,
      if (await any('SELECT 1 FROM shell_customers LIMIT 1')) ExtraTool.shellLedger,
    };
    return (existing, data);
  }

  /// Dec 17: Customer / Supplier ka Amanat (deposit) / Qarz (loan) hissa app se hata diya — hamesha OFF aur
  /// Settings / Shop setup ki list mein bhi nahi. DATA NAHI MITA: purani entries party ke khate mein
  /// (sirf parhne ke liye) nazar aati rehti hain, taa ke koi raqam chhupi na rahe.
  static const removed = {ExtraTool.amanat};

  /// Settings / Shop setup mein dikhne wale tools (hataye hue nahi).
  static List<ExtraTool> get offered => [for (final t in ExtraTool.values) if (!removed.contains(t)) t];

  static bool on(ExtraTool t) => removed.contains(t) ? false : (_on[t] ?? true);

  static Future<void> load() async {
    try {
      final p = await SharedPreferences.getInstance();
      final anySaved = ExtraTool.values.any((t) => p.containsKey(_key(t)));
      if (!anySaved && !(p.getBool(_kDecided) ?? false)) {
        // Pehli dafa: nayi install par saaf POS. Ghalti ho to sab ON (purana rawaiyya) — app kabhi na ruke.
        var defaults = {for (final t in ExtraTool.values) t: true};
        try {
          final (existing, data) = await _scan();
          defaults = firstDefaults(existingShop: existing, withData: data);
        } catch (_) {}
        for (final t in ExtraTool.values) {
          await p.setBool(_key(t), defaults[t]!);
        }
        await p.setBool(_kDecided, true);
      }
      for (final t in ExtraTool.values) {
        _on[t] = p.getBool(_key(t)) ?? true;
      }
      revision.value++;
    } catch (_) {}
  }

  static Future<void> set(ExtraTool t, bool v) async {
    _on[t] = v;
    revision.value++;
    try {
      (await SharedPreferences.getInstance()).setBool(_key(t), v);
    } catch (_) {}
  }

  /// Test ke liye.
  @visibleForTesting
  static void resetForTest() {
    for (final t in ExtraTool.values) {
      _on[t] = true;
    }
  }

  static String title(ExtraTool t) => switch (t) {
        ExtraTool.amanat => Loc.t('Deposit / Loan', 'امانت / قرض'),
        ExtraTool.shopRent => Loc.t('Shop Rents', 'دکانوں کا کرایہ'),
        ExtraTool.workers => Loc.t('Workers', 'ورکرز'),
        ExtraTool.utilityBills => Loc.t('Utility Bills', 'یوٹیلیٹی بلز'),
        ExtraTool.zakat => Loc.t('Zakat', 'زکوٰۃ'),
        ExtraTool.shellLedger => Loc.t('Shell Ledger', 'شیل لیجر'),
      };
}
