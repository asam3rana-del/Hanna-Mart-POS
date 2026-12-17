import 'package:flutter/material.dart';

import '../theme/theme_manager.dart';
import '../utils/loc.dart';

/// HANNA DESIGN SYSTEM (Step 4) — poori app ke liye EK jaisa:
///  * [AppText]  — sirf 6 font size (har screen apna 12.7 / 13.3 na banaye).
///  * [AppTone]  — kaam ke rang (acha / bura / dhyan / maloomat / khaas) theme ke mutabiq: Light, Dark, Premium
///                 teeno mein parhe jate hain. Screens `Color(0xFF...)` ki jagah yahi lein.
///  * [AppToast] — neeche chhota paigham: pichla hata kar, screen band ho chuki ho to kuch nahi; error par laal nishan.
///  * [AppDialogs.confirm] — "Pakka?" wala dialog, ek hi shakal (khatarnak kaam par laal button).
/// Raqam ka format: `utils/money_format.dart` (rsText) — wahi rahega.

/// Font size ki seerhi. Naya code inhi mein se le.
class AppText {
  AppText._();
  static const double caption = 11.5; // chhoti wazahat, chip, tareekh
  static const double small = 12.5; // label, section ka naam
  static const double body = 14; // aam likhai
  static const double title = 16; // card / row ka naam
  static const double heading = 19; // screen / dialog ka unwan
  static const double display = 26; // bari raqam

  static const all = [caption, small, body, title, heading, display];
}

/// Kaam ke rang — har theme mein sahi contrast. `fg` likhai / icon, `bg` narm pas-manzar (chip, strip).
class AppTone {
  final Color fg, bg;
  const AppTone(this.fg, this.bg);

  static AppPalette get _p => ThemeManager.palette;

  /// Acha / wasool / paisa mila.
  static AppTone get good => AppTone(_p.flatTealFg, _p.flatTealBg);

  /// Bura / late / nuqsan.
  static AppTone get bad => AppTone(ThemeManager.isDark.value ? _p.red : _p.redDark, _p.flatCoralBg);

  /// Dhyan do / aaj / thora late.
  static AppTone get warn => AppTone(_p.flatAmberFg, _p.flatAmberBg);

  /// Maloomat / wada / neela.
  static AppTone get info => AppTone(_p.flatBlueFg, _p.flatBlueBg);

  /// Khaas (purple) — wada, special.
  static AppTone get special => AppTone(_p.flatPurpleFg, _p.flatPurpleBg);

  /// Bebas / koi rang nahi.
  static AppTone get neutral => AppTone(_p.textMuted, _p.fieldFill);

  /// Brand ke rang jo har theme mein wese hi rehte hain.
  static const whatsApp = Color(0xFF25D366);
  static const pdf = Color(0xFFD64545);

  /// WhatsApp gol button ka narm pas-manzar (dark mein gehra, light mein halka hara).
  static Color get whatsAppSoft => ThemeManager.isDark.value ? const Color(0xFF14291F) : const Color(0xFFDDF6E8);
}

/// ULTRA PREMIUM brand (Sale / Purchase / Khata — sab ek jaisa): navy patti + sunehra kinara, asal kaam ka button
/// SONA, doosra button NAVY, link / heading sunehri. Laal / hara sirf paise ke matlab (baqi / mila) ke liye — AppTone.
class AppBrand {
  AppBrand._();
  static AppPalette get _p => ThemeManager.palette;
  static bool get _dark => ThemeManager.isDark.value;

  /// Header patti par chamakti dhaat — Navy Gold mein champagne sona; doosri schemes mein unka rang
  /// (rose gold / tamba / yaqoot). Naam purana hi rakha taake saari screens wese hi chalein.
  static Color get champagne => _p.headerAccent;

  /// Asal kaam (Save, Add Sale, Add item): sona.
  static Color get primary => _p.accent;
  static Color get primaryDeep => Color.lerp(_p.accent, Colors.black, _dark ? 0.12 : 0.18)!;
  static Color get onPrimary => _p.onAccent;

  /// Doosra kaam (Take Payment, chhote gol button): navy.
  static Color get secondary => _dark ? _p.navyLight : _p.navy;
  static Color get secondaryDeep => Color.lerp(secondary, Colors.black, 0.35)!;

  /// Link / heading / khaas raqam ki likhai (card par): sona.
  static Color get ink => _p.accent;

  /// Bhare rang par likhai: halka rang => gehri, gehra rang => safed.
  static Color onFill(Color c) => c.computeLuminance() > 0.35 ? const Color(0xFF1A1406) : Colors.white;

  /// Screen ki upar wali patti: navy gradient, bareek sunehra kinara, saaya.
  static BoxDecoration header({BorderRadius? radius}) => BoxDecoration(
        gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [_p.navy, _p.navyLight]),
        borderRadius: radius ?? const BorderRadius.vertical(bottom: Radius.circular(26)),
        border: Border.all(color: champagne.withValues(alpha: 0.35)),
        boxShadow: [BoxShadow(color: _p.navy.withValues(alpha: 0.30), blurRadius: 14, offset: const Offset(0, 5))],
      );

  /// Patti ka chhota unwan (BILL / RETAIL …).
  static Color get headerSub => _p.headerSubtitleColor;

  /// Patti par "History / Quick Sale" jaisa button: sheesha + sunehra kinara + sunehri likhai.
  static Widget headerChip(String label, VoidCallback onTap) => InkWell(
        borderRadius: BorderRadius.circular(30),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(30),
            border: Border.all(color: champagne.withValues(alpha: 0.6)),
          ),
          child: Text(label, style: TextStyle(color: champagne, fontSize: AppText.body, fontWeight: FontWeight.bold)),
        ),
      );
}

enum ToastKind { info, success, error }

class AppToast {
  AppToast._();

  /// Paigham dikhao. [context] ki screen band ho chuki ho to chup-chaap kuch nahi.
  static void show(BuildContext context, String message,
      {ToastKind kind = ToastKind.info, int seconds = 3, SnackBarAction? action}) {
    if (!context.mounted) return;
    final m = ScaffoldMessenger.maybeOf(context);
    if (m == null) return;
    final icon = switch (kind) {
      ToastKind.success => Icons.check_circle_rounded,
      ToastKind.error => Icons.error_rounded,
      ToastKind.info => null,
    };
    final iconColor = kind == ToastKind.error ? const Color(0xFFFF8A8A) : const Color(0xFF7EE2B8);
    m
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        duration: Duration(seconds: seconds),
        action: action,
        content: icon == null
            ? Text(message)
            : Row(children: [
                Icon(icon, size: 20, color: iconColor),
                const SizedBox(width: 10),
                Expanded(child: Text(message)),
              ]),
      ));
  }

  static void success(BuildContext context, String message) => show(context, message, kind: ToastKind.success);
  static void error(BuildContext context, String message) => show(context, message, kind: ToastKind.error, seconds: 4);
}

class AppDialogs {
  AppDialogs._();

  /// Haan => true; Nahi / bahar tap => false. [danger] par OK button laal.
  static Future<bool> confirm(BuildContext context,
      {required String title, required String message, String? okLabel, String? cancelLabel, bool danger = false}) async {
    final p = ThemeManager.palette;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: SingleChildScrollView(child: Text(message)),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(ctx).pop(false), child: Text(cancelLabel ?? Loc.t('Cancel', 'منسوخ'))),
          FilledButton(
            style: danger ? FilledButton.styleFrom(backgroundColor: p.red, foregroundColor: Colors.white) : null,
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(okLabel ?? Loc.t('OK', 'ٹھیک ہے')),
          ),
        ],
      ),
    );
    return ok == true;
  }
}
