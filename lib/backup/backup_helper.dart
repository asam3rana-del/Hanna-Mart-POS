import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:intl/intl.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';

import '../db/app_database.dart';
import '../services/demo_mode.dart';
import '../sync/device_tag.dart';
import '../sync/sync_repository.dart';
import 'backup_crypto.dart';
import 'offsite_backup.dart';
import 'pc_backup_mirror.dart';
import 'downloads_copy.dart';
import 'backup_password_store.dart';
import 'kotlin_import.dart';
import '../services/error_log.dart';
import '../app_info.dart';

/// Mirrors BackupHelper.kt — live SQLite DB ka encrypted backup / safe restore.
///
/// * Backup: `IBTISAAM_<deviceTag>_backup_<yyyy-MM-dd_HH-mm>.ibbackup` (IBB1 AES-GCM,
///   Android jaisa format), app ke apne folder `IBTISAAM POS Backups` mein.
/// * Restore: temp file -> decrypt/copy -> SQLite header + schema check -> tabhi live DB badalti hai
///   (Kotlin audit #3 fix). Ghalat password / kharab file par live DB bilkul nahi chhuti.
/// * Purane "IBAKV001" (AES-CBC) aur plain `.db` backups bhi restore ho jate hain.
///
/// Farq (Kotlin se):
///  * Public Downloads ki extra copy `DownloadsCopy` (chhota native MediaStore channel, MainActivity mein
///    `tools/android_fix.sh` se) — sirf jab app screen par ho (WorkManager ke background isolate mein
///    channel nahi hota, wahan copy chhod di jati hai). Share button hamesha kaam karta hai.
///  * Restore se pehle (agar live DB maujood ho) ek safety backup ban-ta hai; wo na bane to restore ruk jata hai.
///  * Restore ke waqt schema check: zaroori tables ho + `user_version` is app se naya na ho.
class BackupHelper {
  BackupHelper._();

  static String? lastError;

  /// Kotlin app ka backup import hua ho to uska khulasa (UI "Restore complete" mein dikhata hai); warna null.
  static String? lastImportSummary;

  /// Jagah (folder) wahi — badla to purane backups list / restore se gayab ho jate.
  static const folderName = 'IBTISAAM POS Backups';

  /// Nayi files ka naam (dukaan ka ya kisi aur ka naam nahi). Purani `IBTISAAM_…` files bhi wese hi chalti hain.
  static const backupFilePrefix = 'HannaMart_';
  static const legacyFilePrefixes = ['IBTISAAM_', 'HannaPOS_']; // Hanna POS ki backup bhi Mart mein restore ho sake

  /// Hamari backup file? (naya ya purana naam).
  static bool isOurBackupName(String name) =>
      name.endsWith('.$backupExtension') &&
      (name.startsWith(backupFilePrefix) || legacyFilePrefixes.any(name.startsWith));
  static const backupExtension = 'ibbackup';
  static const _lastBackupKey = 'backup_throttle_last_backup_at_millis';
  static const _pendingDownloadsKey = 'backup_downloads_pending';
  static const _maxPendingDownloads = 10;

  // Kotlin `SQLITE_HEADER`: "SQLite format 3\u0000"
  static const List<int> _sqliteHeader = [
    0x53, 0x51, 0x4C, 0x69, 0x74, 0x65, 0x20, 0x66, 0x6F, 0x72, 0x6D, 0x61, 0x74, 0x20, 0x33, 0x00,
  ];

  /// Restore ke baad app is DB ko chala sake — in tables ka hona zaroori hai.
  static const _requiredTables = <String>{
    'products', 'customers', 'suppliers', 'sales', 'sale_items', 'purchases',
    'purchase_items', 'payments', 'expenses', 'cash_transactions', 'users',
  };

  static bool _busy = false;

  /// Backup ya restore chal raha ho to true (scheduler dobara na chalaye).
  static bool get isBusy => _busy;

  // ---------------- device tag ----------------

  /// Kotlin `DeviceTag.current` — sync wala hi tag (pehle yahan alag random tag banta tha).
  /// `init()` dobara bulana safe hai; background isolate mein bhi sahi tag milta hai.
  static Future<String> deviceTag() async {
    await DeviceTag.init();
    return DeviceTag.current;
  }

  // ---------------- folders / listing ----------------

  static Future<Directory> backupFolder() async {
    Directory? base;
    if (Platform.isAndroid) {
      base = await getExternalStorageDirectory(); // Android/data/<pkg>/files (permission nahi)
    }
    base ??= await getApplicationDocumentsDirectory();
    final dir = Directory(p.join(base.path, folderName));
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  /// App folder ke backups, sab se naya pehle. Purane plain `.db` bhi shamil.
  static Future<List<File>> listBackups() async {
    final dir = await backupFolder();
    final files = <File>[];
    await for (final e in dir.list()) {
      if (e is File) {
        final ext = p.extension(e.path).toLowerCase();
        if (ext == '.$backupExtension' || ext == '.db') files.add(e);
      }
    }
    final stamps = <String, DateTime>{};
    for (final f in files) {
      stamps[f.path] = await f.lastModified();
    }
    files.sort((a, b) => stamps[b.path]!.compareTo(stamps[a.path]!));
    return files;
  }

  /// Password chahiye? (sirf header dekhta hai.)
  static Future<bool> needsPassword(File file) async {
    if (await _isZip(file)) {
      // Zip: andar .ibbackup ho to password chahiye (wo hamesha encrypted hoti hai).
      try {
        final a = ZipDecoder().decodeBytes(await file.readAsBytes());
        return a.any((e) => e.isFile && e.name.toLowerCase().endsWith('.$backupExtension'));
      } catch (_) {
        return false;
      }
    }
    return await BackupCrypto.isEncryptedBackup(file) || await BackupCrypto.isLegacyEncryptedBackup(file);
  }

  // ---------------- backup ----------------

  /// Live DB ka consistent snapshot (VACUUM INTO) le kar encrypt + verify karta hai. Null => fail (dekhein [lastError]).
  static Future<File?> backupNow() async {
    // Demo dukaan ka backup asal backups ke saath (same naam / folder) na mile.
    if (DemoMode.enabled) {
      lastError = DemoMode.backupBlockedMessage;
      return null;
    }
    if (_busy) {
      lastError = 'Doosra backup / restore chal raha hai';
      return null;
    }
    _busy = true;
    try {
      return await _backupNowUnlocked();
    } catch (e) {
      lastError = e.toString();
      return null;
    } finally {
      _busy = false;
    }
  }

  static Future<File?> _backupNowUnlocked() async {
    final dbFile = File(await AppDatabase.instance.databasePath);
    if (!await dbFile.exists()) {
      lastError = 'Database file nahi mili';
      return null;
    }

    final stamp = DateFormat('yyyy-MM-dd_HH-mm').format(DateTime.now());
    final tag = await deviceTag();
    final fileName = '$backupFilePrefix${tag}_backup_$stamp.$backupExtension';
    // Password pehle: Keystore kharab ho to yahin ruk jao (naya password nahi banta).
    final password = await BackupPasswordStore.getOrCreate();
    final dest = File(p.join((await backupFolder()).path, fileName));

    final snapshot = File('${dest.path}.snapshot_tmp');
    final verifyTmp = File('${dest.path}.verify_tmp');
    try {
      // 1) Consistent snapshot (VACUUM INTO) — chalti writes ke beech adhoori copy nahi banti.
      // 2) Snapshot khud theek hai? (header + quick_check) — kharab DB ka backup na banao.
      // Fail ho to EK dafa naya snapshot (lamhati masla: file lock / WAL / storage). Asal wajah ab chhupti nahi.
      String? why;
      for (var attempt = 1; attempt <= 2; attempt++) {
        await _makeSnapshot(dbFile, snapshot);
        why = await _isValidSqliteDb(snapshot) ? await _snapshotProblem(snapshot.path) : 'snapshot file SQLite nahi';
        if (why == null) break;
        ErrorLog.note('backup snapshot check (koshish $attempt)', StateError(why));
      }
      if (why != null) {
        // Live DB khud theek hai? Farq batao — "data kharab" ka jhoota dar na ho.
        final live = await _liveQuickCheck();
        lastError = live == null
            ? 'Backup ki copy check mein fail ($why) — live database THEEK hai; dobara koshish karein'
            : 'Database check mein kharabi ($live) — backup nahi banaya; support se rabta karein';
        return null;
      }

      // 3) Encrypt, phir wapas decrypt kar ke snapshot se bytes-barabar compare (verify).
      await BackupCrypto.encryptFile(snapshot, dest, password);
      await BackupCrypto.decryptFile(dest, verifyTmp, password);
      if (!await _sameBytes(snapshot, verifyTmp)) {
        await _deleteQuietly(dest);
        lastError = 'Backup verify fail (decrypt ke baad data match nahi hua) — backup hata diya gaya';
        return null;
      }
    } catch (e) {
      await _deleteQuietly(dest);
      lastError = e is BackupCryptoException ? e.message : e.toString();
      return null;
    } finally {
      await _deleteQuietly(snapshot);
      await _deleteQuietly(verifyTmp);
    }

    // Kotlin copyToDownloads: public Downloads/<folderName> mein extra copy (best-effort, fail par backup theek rehta hai).
    // Background isolate mein channel nahi hota => copy fail; us file ko "pending" likh lete hain,
    // app agli dafa screen par aaye to [flushPendingDownloadsCopies] copy kar deta hai.
    final copied = await DownloadsCopy.copy(dest, folder: folderName, fileName: fileName);
    if (!copied && Platform.isAndroid) await _addPendingDownloads(dest.path);

    // PC (Windows): ek copy dusri drive (D: …) par — Windows kharab / format hone par bhi backup bache.
    if (PcBackupMirror.supported) await PcBackupMirror.copy(dest);

    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_lastBackupKey, DateTime.now().millisecondsSinceEpoch);
    return dest;
  }

  /// Restore/import ke andar safety backup: lock (`_busy`) pehle se hamare paas hai, isliye usay
  /// chhode baghair seedha backup banata hai — scheduler beech mein doosra backup/restore shuru nahi kar sakta.
  static Future<File?> _safetyBackup() async {
    try {
      return await _backupNowUnlocked();
    } catch (e) {
      lastError = e.toString();
      return null;
    }
  }

  /// Pichla backup [minGapMinutes] se kam pehle hua ho to skip (null) — app-close trigger ke liye.
  static Future<File?> backupIfDue({int minGapMinutes = 30}) async {
    final prefs = await SharedPreferences.getInstance();
    final last = prefs.getInt(_lastBackupKey) ?? 0;
    final gap = minGapMinutes * 60000;
    if (DateTime.now().millisecondsSinceEpoch - last < gap) return null;
    return backupNow();
  }

  /// Backup file ko share sheet (Drive / WhatsApp / Gmail ...) se bhejta hai.
  static Future<bool> shareBackup(File file) async {
    try {
      final r = await Share.shareXFiles([XFile(file.path)], subject: '${AppInfo.appName} backup');
      // Kahin bhi bheja (WhatsApp / Drive ...) => "bahar backup" ho gaya; sirf band (dismiss) kiya to nahi.
      if (r.status != ShareResultStatus.dismissed) await OffsiteBackup.markShared();
      return true;
    } catch (e) {
      lastError = e.toString();
      return false;
    }
  }

  // ---------------- Downloads copy (uninstall se bachao) ----------------

  static Future<void> _addPendingDownloads(String path) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.reload(); // foreground / background isolate dono ki list mile
      final list = prefs.getStringList(_pendingDownloadsKey) ?? <String>[];
      if (!list.contains(path)) list.add(path);
      // Sirf sab se naye rakhein — warna channel hamesha fail ho to list barhti rahe.
      final trimmed = list.length > _maxPendingDownloads ? list.sublist(list.length - _maxPendingDownloads) : list;
      await prefs.setStringList(_pendingDownloadsKey, trimmed);
    } catch (_) {}
  }

  /// Jin backups ki public Downloads copy background mein nahi ban saki, unki copy ab banata hai.
  /// SIRF foreground (app screen par) se bulayein — channel yahin hota hai. Kitni copy huin wo wapas.
  static Future<int> flushPendingDownloadsCopies() async {
    if (!Platform.isAndroid) return 0;
    var done = 0;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.reload();
      final list = prefs.getStringList(_pendingDownloadsKey) ?? <String>[];
      if (list.isEmpty) return 0;
      final remaining = <String>[];
      for (final path in list) {
        final f = File(path);
        if (!await f.exists()) continue; // file hat chuki — list se nikal do
        final ok = await DownloadsCopy.copy(f, folder: folderName, fileName: p.basename(path));
        if (ok) {
          done++;
        } else {
          remaining.add(path);
        }
      }
      await prefs.setStringList(_pendingDownloadsKey, remaining);
    } catch (_) {}
    return done;
  }

  // ---------------- restore ----------------

  /// App folder ki file se restore. [pass] encrypted backup ke liye zaroori.
  static Future<bool> restore(File backupFile, {String? pass}) => _restoreGuarded(backupFile, pass);

  /// File picker se chuni file (cache path) se restore — chuni hui file baad mein hata di jati hai.
  static Future<bool> restoreFromPath(String pickedPath, {String? pass}) async {
    final picked = File(pickedPath);
    if (!await picked.exists()) {
      lastError = 'Backup file khul nahi saki';
      return false;
    }
    try {
      return await _restoreGuarded(picked, pass);
    } finally {
      // Sirf cache/temp mein rakhi hui copy hatayein; user ki asal file ko haath nahi lagate.
      final tmp = (await getTemporaryDirectory()).path;
      if (p.isWithin(tmp, pickedPath)) {
        try {
          await picked.delete();
        } catch (_) {}
      }
    }
  }

  static Future<bool> _restoreGuarded(File backupFile, String? pass) async {
    // Asal dukaan ka backup demo file mein (ya ulta) restore na ho.
    if (DemoMode.enabled) {
      lastError = DemoMode.backupBlockedMessage;
      return false;
    }
    if (_busy) {
      lastError = 'Doosra backup / restore chal raha hai';
      return false;
    }
    _busy = true;
    Directory? zipTemp;
    try {
      var source = backupFile;
      // Kotlin jaisa "IMPORT BACKUP FILE": .zip bhi chalta hai — andar ki backup file nikal kar wahi restore flow.
      if (await _isZip(backupFile)) {
        zipTemp = await Directory.systemTemp.createTemp('ib_zip_import_');
        final inner = await _extractBackupFromZip(backupFile, zipTemp);
        if (inner == null) {
          lastError = 'Zip ke andar koi backup file (.ibbackup / .db) nahi mili';
          return false;
        }
        source = inner;
      }
      return await _restoreSafely(source, pass);
    } catch (e) {
      lastError = e is BackupCryptoException ? e.message : e.toString();
      return false;
    } finally {
      _busy = false;
      if (zipTemp != null) {
        try {
          await zipTemp.delete(recursive: true);
        } catch (_) {}
      }
    }
  }

  static Future<bool> _isZip(File f) async {
    try {
      final raf = await f.open();
      try {
        final h = await raf.read(4);
        return h.length == 4 && h[0] == 0x50 && h[1] == 0x4B && h[2] == 3 && h[3] == 4;
      } finally {
        await raf.close();
      }
    } catch (_) {
      return false;
    }
  }

  /// Zip ki saari files temp folder mein (flat) utaro, phir sab se munasib backup chuno:
  /// .ibbackup pehle, warna .db/.sqlite (sab se bari). Agar .db ke saath -wal ho to pehle checkpoint
  /// taake WAL ka naya data bhi shamil ho.
  static Future<File?> _extractBackupFromZip(File zip, Directory out) async {
    final archive = ZipDecoder().decodeBytes(await zip.readAsBytes());
    final written = <File>[];
    for (final entry in archive) {
      if (!entry.isFile) continue;
      final name = p.basename(entry.name);
      if (name.isEmpty || name.startsWith('.') || entry.name.contains('__MACOSX')) continue;
      final f = File(p.join(out.path, name));
      await f.writeAsBytes(entry.content as List<int>, flush: true);
      written.add(f);
    }
    bool ext(File f, List<String> e) => e.any((x) => f.path.toLowerCase().endsWith(x));
    final ib = written.where((f) => ext(f, ['.$backupExtension'])).toList();
    final dbs = written.where((f) => ext(f, ['.db', '.sqlite', '.sqlite3'])).toList();
    int bySize(File a, File b) => b.lengthSync().compareTo(a.lengthSync());
    ib.sort(bySize);
    dbs.sort(bySize);
    if (ib.isNotEmpty) return ib.first;
    if (dbs.isEmpty) return null;
    final db = dbs.first;
    final wal = File('${db.path}-wal');
    if (await wal.exists() && await wal.length() > 0) {
      try {
        final d = await openDatabase(db.path, singleInstance: false);
        await d.rawQuery('PRAGMA wal_checkpoint(TRUNCATE)');
        await d.close();
      } catch (_) {}
    }
    return db;
  }

  static Future<bool> _restoreSafely(File backupFile, String? pass) async {
    lastError = null;
    lastImportSummary = null;
    final dbPath = await AppDatabase.instance.databasePath;
    final dbFile = File(dbPath);
    final temp = File('$dbPath.restore_tmp');
    try {
      final encrypted = await BackupCrypto.isEncryptedBackup(backupFile);
      final legacy = !encrypted && await BackupCrypto.isLegacyEncryptedBackup(backupFile);

      if (encrypted || legacy) {
        if (pass == null || pass.isEmpty) {
          lastError = 'Password chahiye';
          return false;
        }
        if (encrypted) {
          await BackupCrypto.decryptFile(backupFile, temp, pass);
        } else {
          await BackupCrypto.decryptLegacyFile(backupFile, temp, pass);
        }
      } else {
        await backupFile.copy(temp.path);
      }

      if (!await _isValidSqliteDb(temp)) {
        lastError = 'Backup file corrupt hai ya password ghalat hai';
        await _deleteQuietly(temp);
        return false;
      }
      // Kotlin (Room) app ka backup: user_version 48 aur alag columns hain, isliye file badalne ki jagah
      // uska data column-by-column Flutter DB mein copy karte hain (KotlinBackupImporter).
      if (await KotlinBackupImporter.isRoomDatabase(temp.path)) {
        return await _importKotlinBackup(temp, dbFile);
      }

      final schemaError = await _schemaError(temp.path);
      if (schemaError != null) {
        lastError = schemaError;
        await _deleteQuietly(temp);
        return false;
      }

      // Live DB maujood ho to pehle uska encrypted safety backup (na bane to restore ruk jaye).
      if (await dbFile.exists()) {
        final safety = await _safetyBackup(); // _busy true hi rehta hai
        if (safety == null) {
          lastError = 'Restore se pehle safety backup nahi ban saka: ${lastError ?? ''}'.trim();
          await _deleteQuietly(temp);
          return false;
        }
      }

      // Sab check paas — ab hi live DB band kar ke badalte hain.
      await AppDatabase.instance.close();
      await _deleteQuietly(File('$dbPath-wal'));
      await _deleteQuietly(File('$dbPath-shm'));
      await _deleteQuietly(File('$dbPath-journal'));
      try {
        await temp.rename(dbPath); // same folder => atomic
      } catch (_) {
        await temp.copy(dbPath);
        await _deleteQuietly(temp);
      }
      await _resetSyncCheckpoint();
      return true;
    } catch (e) {
      lastError = e is BackupCryptoException ? e.message : e.toString();
      await _deleteQuietly(temp);
      return false;
    }
  }

  /// Kotlin backup ka data live DB mein copy. Pehle safety backup; import transaction mein — fail => live data same.
  static Future<bool> _importKotlinBackup(File temp, File dbFile) async {
    try {
      if (await dbFile.exists()) {
        final safety = await _safetyBackup(); // _busy true hi rehta hai
        if (safety == null) {
          lastError = 'Import se pehle safety backup nahi ban saka: ${lastError ?? ''}'.trim();
          await _deleteQuietly(temp);
          return false;
        }
      }
      final live = await AppDatabase.instance.database;
      final report = await KotlinBackupImporter.importInto(live, temp.path);
      lastImportSummary = report.summary();
      // Import ke baad password nahi maanga jayega (user ki request): login skip flag.
      await live.insert('app_settings', {'key': 'skip_login', 'value': '1'}, conflictAlgorithm: ConflictAlgorithm.replace);
      await live.insert('app_settings', {'key': 'admin_seeded', 'value': '1'}, conflictAlgorithm: ConflictAlgorithm.replace);
      await _deleteQuietly(temp);
      await _resetSyncCheckpoint();
      return true;
    } catch (e) {
      lastError = e is KotlinImportException ? e.message : e.toString();
      await _deleteQuietly(temp);
      return false;
    }
  }

  /// Restore/import ke baad pull checkpoint 0: purana data aaya hai, is liye server ka naya data
  /// dobara pull hona chahiye (apply idempotent hai; pending edits ki guards wahi). Fail par nazar-andaz.
  static Future<void> _resetSyncCheckpoint() async {
    try {
      await SyncRepository.resetSyncCheckpoint(0);
    } catch (_) {}
  }

  static Future<bool> _isValidSqliteDb(File file) async {
    try {
      if (await file.length() < _sqliteHeader.length) return false;
      final raf = await file.open();
      try {
        final Uint8List head = await raf.read(_sqliteHeader.length);
        if (head.length != _sqliteHeader.length) return false;
        for (var i = 0; i < head.length; i++) {
          if (head[i] != _sqliteHeader[i]) return false;
        }
        return true;
      } finally {
        await raf.close();
      }
    } catch (_) {
      return false;
    }
  }

  /// Null => theek. Warna insani paighaam. Temp DB read-only khol kar dekhta hai (live DB nahi).
  static Future<String?> _schemaError(String path) async {
    Database? db;
    try {
      db = await openDatabase(path, readOnly: true, singleInstance: false);
      final check = await db.rawQuery('PRAGMA quick_check');
      if (check.isEmpty || check.first.values.first.toString().toLowerCase() != 'ok') {
        return 'Backup ka database kharab hai';
      }
      final ver = Sqflite.firstIntValue(await db.rawQuery('PRAGMA user_version')) ?? 0;
      if (ver > AppDatabase.schemaVersion) {
        return 'Ye backup is app se naye version ka hai (v$ver) — pehle app update karein [E-KTIMPORT-OFF]';
      }
      final rows = await db.rawQuery("SELECT name FROM sqlite_master WHERE type='table'");
      final have = rows.map((r) => r['name'].toString()).toSet();
      final missing = _requiredTables.where((t) => !have.contains(t)).toList();
      if (missing.isNotEmpty) {
        return 'Ye backup is app ke database se match nahi karta (missing: ${missing.join(', ')})';
      }
      return null;
    } catch (e) {
      return 'Backup file parhi nahi ja saki: $e';
    } finally {
      try {
        await db?.close();
      } catch (_) {}
    }
  }

  /// Live DB ka consistent snapshot [out] mein. Pehle `VACUUM INTO` (SQLite 3.27+); purane Android
  /// SQLite par na chale to WAL checkpoint + file copy (purana tareeqa) par wapas.
  static Future<void> _makeSnapshot(File dbFile, File out) async {
    await _deleteQuietly(out);
    try {
      final db = await AppDatabase.instance.database;
      final lit = out.path.replaceAll("'", "''");
      await db.execute("VACUUM INTO '$lit'");
      return;
    } catch (e, st) {
      ErrorLog.note('backup VACUUM (file copy se kiya)', e, st);
      await _deleteQuietly(out); // adhoori file na rahe
    }
    try {
      await AppDatabase.instance.checkpointWal();
    } catch (_) {}
    await dbFile.copy(out.path);
  }

  /// Snapshot ka quick_check. Null => theek; warna ASAL wajah (quick_check ki line ya khulne ki ghalti).
  /// Snapshot hamari apni temp copy hai — isay read-write kholte hain aur rollback journal par le aate hain:
  /// WAL-mode copy read-only khulne par (-shm na ho) kuch phones par "unable to open" deti thi aur pehle
  /// yahi "integrity fail" ban kar backup rok deti thi (jhoota alarm; Dec 2026 error log).
  static Future<String?> _snapshotProblem(String path) async {
    Database? db;
    try {
      db = await openDatabase(path, singleInstance: false);
      try {
        await db.rawQuery('PRAGMA journal_mode=DELETE');
      } catch (e, st) {
        ErrorLog.note('backup snapshot journal_mode', e, st); // na badle to bhi quick_check chalta hai
      }
      final check = await db.rawQuery('PRAGMA quick_check(5)');
      final lines = [for (final r in check) ...r.values.map((v) => '$v')];
      if (lines.length == 1 && lines.single.toLowerCase() == 'ok') return null;
      return lines.isEmpty ? 'quick_check khali' : lines.take(3).join(' | ');
    } catch (e) {
      return 'snapshot khula nahi: $e';
    } finally {
      try {
        await db?.close();
      } catch (_) {}
      for (final ext in const ['-wal', '-shm', '-journal']) {
        await _deleteQuietly(File('$path$ext'));
      }
    }
  }

  /// Live DB ka quick_check (sirf parhta hai). Null => theek ya check na chal saka.
  static Future<String?> _liveQuickCheck() async {
    try {
      final db = await AppDatabase.instance.database;
      final check = await db.rawQuery('PRAGMA quick_check(5)');
      final lines = [for (final r in check) ...r.values.map((v) => '$v')];
      if (lines.length == 1 && lines.single.toLowerCase() == 'ok') return null;
      return lines.take(3).join(' | ');
    } catch (e, st) {
      ErrorLog.note('backup live quick_check', e, st);
      return null;
    }
  }

  static Future<bool> _sameBytes(File a, File b) async {
    if (await a.length() != await b.length()) return false;
    final x = await a.readAsBytes();
    final y = await b.readAsBytes();
    for (var i = 0; i < x.length; i++) {
      if (x[i] != y[i]) return false;
    }
    return true;
  }

  static Future<void> _deleteQuietly(File f) async {
    try {
      if (await f.exists()) await f.delete();
    } catch (_) {}
  }
}
