import 'dart:async';

import '../db/app_database.dart';
import '../db/user_repository.dart';
import '../services/demo_mode.dart';
import '../services/error_log.dart';
import '../sync/settings_sync.dart';
import '../sync/sync_queue_helper.dart';
import '../sync/sync_repository.dart';
import '../sync/sync_worker.dart';
import 'lan_config.dart';
import 'lan_relay.dart';
import 'lan_server.dart';

/// WiFi server chalana / mode badalna — ek jagah.
class LanBoot {
  LanBoot._();

  static String _shop = '';

  /// App shuru par (sync wiring ke baad): main PC ho to server + Relay chalu.
  static Future<void> startIfServer() async {
    if (!LanConfig.isServer || DemoMode.enabled) return;
    try {
      _shop = (await UserRepository.instance.getSetting('shop_name')) ?? '';
    } catch (e, st) {
      ErrorLog.note('lan shop name', e, st); // naam na mile to bhi server chale
    }
    LanServer.instance.shopName = () => _shop;
    try {
      await LanServer.instance.start();
      LanRelay.instance.start();
    } catch (e, st) {
      ErrorLog.note('lan boot', e, st);
    }
  }

  /// Ye PC main server bane: server chalu, sync apne server se, aur is PC ka SARA data server mein (pehli dafa
  /// counters ko sab mile). Cloud bhi set ho to Relay cloud ka data bhi server mein le aata hai.
  static Future<void> becomeServer() async {
    await LanConfig.setServer();
    await _rewire();
    await startIfServer();
    final db = await AppDatabase.instance.database;
    await SyncQueueHelper.resyncAllLocalData(db);
    await SyncRepository.resetSyncCheckpoint(0);
    unawaited(SettingsSync.trigger());
  }

  /// Ye device counter bane (server ka pata + password).
  static Future<void> becomeClient({required String host, required int port, required String key, String shop = ''}) async {
    await LanServer.instance.stop();
    LanRelay.instance.stop();
    await LanConfig.setClient(host: host, port: port, key: key, shop: shop);
    await _rewire();
    // Poora data server se (naya counter); is device ka bina-bheja kaam queue mein hai, wo bhi server ko.
    await SyncRepository.resetSyncCheckpoint(0);
    unawaited(SettingsSync.trigger());
  }

  /// Wapas seedha cloud.
  static Future<void> turnOff() async {
    await LanServer.instance.stop();
    LanRelay.instance.stop();
    await LanConfig.setOff();
    await _rewire();
    await SyncRepository.resetSyncCheckpoint(0);
    unawaited(SettingsSync.trigger());
  }

  static Future<void> _rewire() async {
    installSyncWiring();
    SyncWorker.instance.reschedule();
  }
}
