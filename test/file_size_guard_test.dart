import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Code ki safai ka pehra (Dec 2026 — Step 5 + 10/10 Phase 3).
///  * Bari files hisson mein tooti (part files). Koi file dobara itni na phoole ke parhna aur badalna mushkil ho.
///    Had se upar ho to us ka koi hissa alag karo (UI builders => `extension ... on _State`, alag dialog / model /
///    section => apni part file).
///  * Chupi ghaltiyan (`catch (_) {}`): paise / database wali files (lib/db) mein BILKUL nahi — wahan ghalti kam se
///    kam Error log mein jaye (`ErrorLog.note`). Baqi app mein ginti sirf GHAT sakti hai (ratchet).
const _maxScreenLines = 1100; // lib/screens, lib/widgets
const _maxDataLines = 1450; // lib/db, lib/sync (sync_queue_helper: static API — 1402)
const _maxSilentCatches = 113; // poori lib; kam karo to yeh number bhi ghatao

List<File> _dart(String dir) =>
    Directory(dir).listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.dart')).toList();

void main() {
  test('lib/screens aur lib/widgets mein koi file $_maxScreenLines lines se bari nahi', () {
    final big = [
      for (final dir in ['lib/screens', 'lib/widgets'])
        for (final f in _dart(dir))
          if (f.readAsLinesSync().length > _maxScreenLines) '${f.path}: ${f.readAsLinesSync().length}',
    ];
    expect(big, isEmpty, reason: 'Bari files: ${big.join(', ')}');
  });

  test('lib/db aur lib/sync mein koi file $_maxDataLines lines se bari nahi', () {
    final big = [
      for (final dir in ['lib/db', 'lib/sync'])
        for (final f in _dart(dir))
          if (f.readAsLinesSync().length > _maxDataLines) '${f.path}: ${f.readAsLinesSync().length}',
    ];
    expect(big, isEmpty, reason: 'Bari files: ${big.join(', ')}');
  });

  test('lib/db mein koi chupi ghalti (catch (_) {}) nahi; poori lib mein $_maxSilentCatches se ziada nahi', () {
    final silent = RegExp(r'catch\s*\(\s*_\s*\)\s*\{\s*\}');
    final inDb = <String>[];
    var total = 0;
    for (final f in _dart('lib')) {
      final lines = f.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        if (!silent.hasMatch(lines[i])) continue;
        total++;
        if (f.path.replaceAll('\\', '/').contains('lib/db/')) inDb.add('${f.path}:${i + 1}');
      }
    }
    expect(inDb, isEmpty, reason: 'lib/db mein ghalti ko ErrorLog.note karo: ${inDb.join(', ')}');
    expect(total, lessThanOrEqualTo(_maxSilentCatches),
        reason: 'Nayi chupi ghalti ($total > $_maxSilentCatches) — ErrorLog.note use karo.');
  });
}
