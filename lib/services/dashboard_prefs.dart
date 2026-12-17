import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Dashboard ki chhoti settings (sirf is device par — har counter ki apni marzi).
class DashboardPrefs {
  DashboardPrefs._();

  static const _keyHide = 'dash_hide_amounts';

  /// true (default) => Aaj ki sale, Munafa, Lene hain, Dene hain "Rs ••••"; card tap karne par dikhte hain.
  /// Gahak counter ke saamne khara ho to dukaan ka hisaab nazar na aaye.
  static final ValueNotifier<bool> hideAmounts = ValueNotifier<bool>(true);

  static Future<void> load() async {
    final p = await SharedPreferences.getInstance();
    hideAmounts.value = p.getBool(_keyHide) ?? true;
  }

  static Future<void> setHideAmounts(bool v) async {
    hideAmounts.value = v;
    final p = await SharedPreferences.getInstance();
    await p.setBool(_keyHide, v);
  }
}
