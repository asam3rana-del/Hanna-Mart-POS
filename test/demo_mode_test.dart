import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:ah_developer_kiryana_store/db/app_database.dart';
import 'package:ah_developer_kiryana_store/db/dashboard_repository.dart' show syncPendingMessage;
import 'package:ah_developer_kiryana_store/services/demo_mode.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await DemoMode.setEnabled(false);
  });

  tearDown(() async => DemoMode.setEnabled(false));

  test('Off by default: real shop file', () async {
    await DemoMode.init();
    expect(DemoMode.enabled, isFalse);
    expect(AppDatabase.databaseFileName, isNot(DemoMode.demoDbFileName));
  });

  test('On: a separate demo file, real file name never returned', () async {
    final real = AppDatabase.databaseFileName;
    await DemoMode.setEnabled(true);
    expect(AppDatabase.databaseFileName, DemoMode.demoDbFileName);
    expect(AppDatabase.databaseFileName, isNot(real));
    await DemoMode.setEnabled(false);
    expect(AppDatabase.databaseFileName, real);
  });

  test('Demo hata diya (Dec 2026): purana flag app khulne par band + demo ka login saaf', () async {
    SharedPreferences.setMockInitialValues({
      DemoMode.prefKey: true,
      'session_username': 'demo-admin',
      'session_role': 'admin',
      'theme_mode': 'dark',
    });
    DemoMode.notifier.value = false; // naya process jaisa
    await DemoMode.init();
    expect(DemoMode.enabled, isFalse);
    expect(AppDatabase.databaseFileName, isNot(DemoMode.demoDbFileName));
    final p = await SharedPreferences.getInstance();
    expect(p.getBool(DemoMode.prefKey), isNull);
    expect(p.getString('session_username'), isNull, reason: 'asal dukaan mein asal password se login');
    expect(p.getString('session_role'), isNull);
    expect(p.getString('theme_mode'), 'dark', reason: 'baqi settings wese hi');
  });

  test('Demo kabhi nahi chala => session ko haath nahi lagta', () async {
    SharedPreferences.setMockInitialValues({'session_username': 'owner'});
    await DemoMode.init();
    final p = await SharedPreferences.getInstance();
    expect(p.getString('session_username'), 'owner');
  });

  test('No "not yet synced" warning in demo', () async {
    expect(syncPendingMessage(5, urdu: false), isNotNull);
    await DemoMode.setEnabled(true);
    expect(syncPendingMessage(5, urdu: false), isNull);
  });
}
