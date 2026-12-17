import '../services/error_log.dart';
import 'app_database.dart';

/// Database ki sehat (Dec 2026): app khulne ke thori der baad SQLite `PRAGMA quick_check` — file kharab ho
/// (phone band hua likhte waqt, storage kharab) to PEHLE pata chale, warna kisi din bill / khata ajeeb aata.
/// Sirf parhta hai, kuch badalta nahi. Kharabi => Dashboard par laal patti + Error log (support ko).
class DbHealthResult {
  final bool ok;

  /// quick_check ki pehli kuch lines (khali jab ok).
  final List<String> problems;
  const DbHealthResult(this.ok, [this.problems = const []]);
}

/// PURE: `PRAGMA quick_check` ki rows => nateeja. Sirf ek row "ok" = sehatmand.
DbHealthResult interpretQuickCheck(List<Map<String, Object?>> rows) {
  final lines = [
    for (final r in rows)
      for (final v in r.values)
        if (v != null && v.toString().trim().isNotEmpty) v.toString().trim(),
  ];
  if (lines.length == 1 && lines.single.toLowerCase() == 'ok') return const DbHealthResult(true);
  return DbHealthResult(false, lines.isEmpty ? const ['quick_check ne kuch nahi bataya'] : lines.take(5).toList());
}

class DbHealth {
  DbHealth._();

  /// Is app session ka nateeja (ek dafa hi chalta hai).
  static DbHealthResult? last;

  static Future<DbHealthResult> check() async {
    final cached = last;
    if (cached != null) return cached;
    DbHealthResult r;
    try {
      final db = await AppDatabase.instance.database;
      // quick_check: poore integrity_check se kafi tez; indexes ke ilawa sab dekhta hai. Pehli 5 ghaltiyan kaafi.
      r = interpretQuickCheck(await db.rawQuery('PRAGMA quick_check(5)'));
    } catch (e, st) {
      ErrorLog.note('db_health.quick_check', e, st);
      // Check hi na chal saka — kharabi ka elaan nahi (jhoota alarm), sirf log.
      r = const DbHealthResult(true);
    }
    if (!r.ok) ErrorLog.note('db_health', StateError('Database quick_check: ${r.problems.join(' | ')}'));
    last = r;
    return r;
  }
}
