import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ah_developer_kiryana_store/app_info.dart';
import 'package:ah_developer_kiryana_store/backup/backup_helper.dart';
import 'package:ah_developer_kiryana_store/utils/escpos.dart';

/// Commercial: app doosri dukaanon ko bechi jati hai — kisi EK dukaan ka naam code mein pakka na ho.
/// Dukaan ka naam Settings se; khali ho to app ka naam (Hanna Mart).
void main() {
  test('lib mein "IBTISAAM Kiryana Store" pakka likha nahi', () {
    final hits = <String>[];
    for (final f in Directory('lib').listSync(recursive: true).whereType<File>()) {
      if (!f.path.endsWith('.dart')) continue;
      final lines = f.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        final l = lines[i].trimLeft();
        if (l.startsWith('//')) continue;
        if (l.contains("'IBTISAAM Kiryana Store'")) hits.add('${f.path}:${i + 1}');
      }
    }
    expect(hits, isEmpty, reason: hits.join(', '));
  });

  test('dukaan ka naam khali => Hanna Mart; diya ho => wahi', () {
    expect(AppInfo.defaultShopName, 'Hanna Mart');
    expect(EscPos.testText(), contains('Hanna Mart'));
    expect(EscPos.testText(shopName: 'Ali Store'), contains('Ali Store'));
  });

  test('backup: naye (HannaMart_) aur purane (IBTISAAM_) dono naam hamare', () {
    expect(BackupHelper.isOurBackupName('HannaMart_main_backup_2026-12-08_21-00.ibbackup'), isTrue);
    expect(BackupHelper.isOurBackupName('IBTISAAM_main_backup_2026-01-01_10-00.ibbackup'), isTrue);
    expect(BackupHelper.isOurBackupName('kuch_aur.ibbackup'), isFalse);
    expect(BackupHelper.isOurBackupName('HannaMart_x.db'), isFalse);
    expect(BackupHelper.isOurBackupName('HannaPOS_main_backup_2026-12-08_21-00.ibbackup'), isTrue);
    // Jagah wahi rehni chahiye (purane backups ki list / restore).
    expect(BackupHelper.folderName, 'IBTISAAM POS Backups');
  });
}
