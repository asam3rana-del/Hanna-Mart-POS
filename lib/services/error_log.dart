import 'package:shared_preferences/shared_preferences.dart';

import 'crash_reporter.dart';

/// CHUPKE SE PAKRI GHALTIYAN — wo jagah jahan app crash nahi hoti (catch kar ke aage chalti hai) magar kaam
/// nahi hua: khud-ba-khud backup, background kaam, PC backup copy waghera. Pehle in ka kahin record nahi tha.
///
///  * Aakhri [maxEntries] ghaltiyan SharedPreferences mein (background isolate se bhi).
///  * "App crashed" wala dialog NAHI dikhta (ye crash nahi).
///  * Dashboard khulne par, Cloud Sync juda ho to developer ko `crash_reports` mein (wahi dobara nahi).
///  * Settings > About > "Error log" se dekh / WhatsApp kar sakte hain.
class ErrorLog {
  ErrorLog._();

  static const _key = 'silent_error_log';
  static const maxEntries = 30;

  /// Ek line: "01/12 23:10 | auto backup | <ghalti> | <stack ki 2 lines>". PURE — test mein.
  static String formatEntry(String where, Object error, StackTrace? stack, DateTime at) {
    String two(int v) => v.toString().padLeft(2, '0');
    final st = (stack?.toString() ?? '').split('\n').where((l) => l.trim().isNotEmpty).take(2).join(' / ');
    var msg = error.toString().replaceAll('\n', ' ');
    if (msg.length > 300) msg = msg.substring(0, 300);
    return '${two(at.day)}/${two(at.month)} ${two(at.hour)}:${two(at.minute)} | $where | $msg${st.isEmpty ? '' : ' | $st'}';
  }

  /// Nayi line upar; pichli line wahi ghalti (waqt ke ilawa) ho to dobara nahi. PURE.
  static List<String> addEntry(List<String> list, String entry, {int max = maxEntries}) {
    String body(String e) => e.length > 12 ? e.substring(12) : e;
    if (list.isNotEmpty && body(list.first) == body(entry)) return list;
    final out = [entry, ...list];
    return out.length > max ? out.sublist(0, max) : out;
  }

  /// Fire-and-forget: khud kabhi throw nahi karta.
  static void note(String where, Object error, [StackTrace? stack]) {
    () async {
      try {
        final p = await SharedPreferences.getInstance();
        final list = p.getStringList(_key) ?? const <String>[];
        await p.setStringList(_key, addEntry(list, formatEntry(where, error, stack, DateTime.now())));
      } catch (_) {}
    }();
  }

  static Future<List<String>> entries() async {
    try {
      final p = await SharedPreferences.getInstance();
      await p.reload(); // background isolate ne likha ho
      return p.getStringList(_key) ?? const <String>[];
    } catch (_) {
      return const <String>[];
    }
  }

  static Future<void> clear() async {
    try {
      (await SharedPreferences.getInstance()).remove(_key);
    } catch (_) {}
  }

  static String asText(List<String> list) => 'SILENT ERRORS (${list.length})\n\n${list.join('\n')}';

  /// Developer ko (Cloud Sync ho to). Wahi list dobara nahi jati (CrashReporter ka fingerprint).
  static Future<void> uploadIfAny() async {
    final list = await entries();
    if (list.isEmpty) return;
    await CrashReporter.uploadIfNew(asText(list));
  }
}
