import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../db/customer_order_repository.dart';
import '../models/customer_order.dart';
import 'due_alert_service.dart';
import 'session.dart';

/// Roz subah ek notification: AAJ dene wale orders (tareekh guzar gayi aur abhi nahi diya => wo bhi) —
/// "kis ka order kis din" bhoolein nahi.
///
/// * [alertHour] baje ke baad, din mein ek baar (stamp SharedPreferences). App khulte waqt aur Android WorkManager
///   (backup_background.dart) dono [checkAndNotify] chalate hain — app band ho tab bhi.
/// * Due alert ka on/off ([DueAlertService.keyEnabled]) isi par bhi.
/// * Tap => Orders screen. Sirf Android; koi ghalti app ko nahi rokti.
class OrderAlertService {
  OrderAlertService._();

  static const keyLastDate = 'order_alert_last_date';
  static const alertHour = 9; // subah 9 ke baad (dukaan khulte hi)
  static const _channelId = 'order_alerts';
  static const _notificationId = 7303;

  static String _dateKey(DateTime t) =>
      '${t.year.toString().padLeft(4, '0')}-${t.month.toString().padLeft(2, '0')}-${t.day.toString().padLeft(2, '0')}';

  /// true = notification dikhayi gayi.
  static Future<bool> checkAndNotify({DateTime? now, bool force = false}) async {
    if (!DueAlertService.supported) return false;
    try {
      final t = now ?? DateTime.now();
      final prefs = await SharedPreferences.getInstance();
      await prefs.reload();
      if (!force) {
        if (prefs.getBool(DueAlertService.keyEnabled) == false) return false;
        if (t.hour < alertHour) return false;
        if (prefs.getString(keyLastDate) == _dateKey(t)) return false;
      }
      await Session.load(); // background isolate mein session yahin se
      if (!Session.isLoggedIn) return false;
      final due = ordersDueToday(await CustomerOrderRepository.instance.all(), t);
      if (due.isEmpty) return false;
      final title = '${due.length} order${due.length == 1 ? '' : 's'} to deliver today';
      await DueAlertService.init();
      await DueAlertService.plugin.show(
        _notificationId,
        title,
        orderAlertBody(due),
        const NotificationDetails(
          android: AndroidNotificationDetails(
            _channelId,
            'Order reminders',
            channelDescription: 'Customer orders to deliver today',
            importance: Importance.high,
            priority: Priority.high,
            styleInformation: BigTextStyleInformation(''),
          ),
        ),
        payload: DueAlertService.ordersPayload,
      );
      await prefs.setString(keyLastDate, _dateKey(t));
      return true;
    } catch (_) {
      return false;
    }
  }
}
