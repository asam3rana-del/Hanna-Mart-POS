import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Mirrors ThemeManager.kt — poori app ka ek hi palette (light, dark ya premium).
/// Saari screens/widgets `ThemeManager.palette` se rang leti hain (Step 2 migration poori).
/// `AppColors` mein ab sirf `fade()` / `fadeDark()` helpers bache hain.
@immutable
class AppPalette {
  final Color bg, cardWhite, navy, teal, red, textDark, textMuted, border, amber, fieldFill;
  // AppColors se migrate hue extra rang. `navyInk` = navy jab text/icon/border ke tor par use ho (dark mode mein saaf dikhe);
  // `navy` sirf header/button jaisi surfaces ke liye.
  final Color navyInk, navyLight, tealDark, redDark, blue, orange, purple;
  final Color headerSubtitleColor, headerBadgeOverlay, savedHighlightBg;

  // Flat-minimal design system: har category ka soft "chip" background + matching icon/text rang.
  final Color flatPurpleBg, flatPurpleFg, flatCoralBg, flatCoralFg, flatBlueBg, flatBlueFg;
  final Color flatPinkBg, flatPinkFg, flatTealBg, flatTealFg, flatAmberBg, flatAmberFg;

  /// Khaas (brand) rang — Dashboard ka "Nayi Sale" button, dukaan ka naam, tabs ki lakeer, badges.
  /// [onAccent] = us ke upar likhai ka rang. Premium mein sona (gold), light mein navy.
  final Color accent, onAccent;

  /// Sunehre icon ke peeche ka narm dabba (Dashboard tiles / shortcuts).
  final Color accentSoft;

  /// Premium (Executive) theme — gehra navy-kala + sona. Kuch widgets (filled button) isi par apna rang lete hain.
  final bool premium;

  /// Header patti (gehra rang) par chamakti dhaat — sona / rose gold / tamba (rang-scheme ke hisaab se).
  final Color headerAccent;

  const AppPalette({
    required this.bg, required this.cardWhite, required this.navy, required this.teal, required this.red,
    required this.textDark, required this.textMuted, required this.border, required this.amber,
    required this.fieldFill, required this.headerSubtitleColor, required this.headerBadgeOverlay,
    required this.savedHighlightBg,
    required this.navyInk, required this.navyLight, required this.tealDark, required this.redDark,
    required this.blue, required this.orange, required this.purple,
    required this.flatPurpleBg, required this.flatPurpleFg, required this.flatCoralBg, required this.flatCoralFg,
    required this.flatBlueBg, required this.flatBlueFg, required this.flatPinkBg, required this.flatPinkFg,
    required this.flatTealBg, required this.flatTealFg, required this.flatAmberBg, required this.flatAmberFg,
    this.accent = const Color(0xFF0B2545), this.onAccent = const Color(0xFFFFFFFF), this.premium = false,
    this.accentSoft = const Color(0xFF1A2133), this.headerAccent = const Color(0xFFE2C27D),
  });

  /// Sirf brand (pehchaan) wale rang badle — hara/laal (paid/baqaya), likhai aur chips WAHI rehte hain.
  AppPalette withBrand({
    required Color bg, required Color cardWhite, required Color navy, required Color navyLight, required Color navyInk,
    required Color border, required Color fieldFill, required Color accent, required Color onAccent,
    required Color accentSoft, required Color headerAccent,
  }) =>
      AppPalette(
        bg: bg, cardWhite: cardWhite, navy: navy, teal: teal, red: red, textDark: textDark, textMuted: textMuted,
        border: border, amber: amber, fieldFill: fieldFill,
        headerSubtitleColor: Color.lerp(headerAccent, navy, 0.18)!,
        headerBadgeOverlay: headerAccent.withValues(alpha: 0.2), savedHighlightBg: savedHighlightBg,
        navyInk: navyInk, navyLight: navyLight, tealDark: tealDark, redDark: redDark, blue: blue, orange: orange,
        purple: purple,
        flatPurpleBg: flatPurpleBg, flatPurpleFg: flatPurpleFg, flatCoralBg: flatCoralBg, flatCoralFg: flatCoralFg,
        flatBlueBg: flatBlueBg, flatBlueFg: flatBlueFg, flatPinkBg: flatPinkBg, flatPinkFg: flatPinkFg,
        flatTealBg: flatTealBg, flatTealFg: flatTealFg, flatAmberBg: flatAmberBg, flatAmberFg: flatAmberFg,
        accent: accent, onAccent: onAccent, premium: premium, accentSoft: accentSoft, headerAccent: headerAccent,
      );
}

/// Rang-scheme (Dec 2026, user ki farmaish): har scheme ka Light + Dark dono. Sirf pehchaan ke rang badalte hain;
/// hisaab ke rang (hara = mila, laal = baqaya) har scheme mein ek jaise. Contrast >= 4.5:1 — test/theme_mode_test.dart.
@immutable
class ThemeScheme {
  final String id, nameEn, nameUr;
  final Color header, headerLight, metal, onMetal, lightAccent;
  final Color darkBg, darkCard, darkBorder, darkField, darkSoft, darkInk;
  final Color lightBg, lightBorder, lightField, lightSoft;
  const ThemeScheme({
    required this.id, required this.nameEn, required this.nameUr,
    required this.header, required this.headerLight, required this.metal, required this.onMetal,
    required this.lightAccent,
    required this.darkBg, required this.darkCard, required this.darkBorder, required this.darkField,
    required this.darkSoft, required this.darkInk,
    required this.lightBg, required this.lightBorder, required this.lightField, required this.lightSoft,
  });

  AppPalette lightOf(AppPalette base) => base.withBrand(
        bg: lightBg, cardWhite: const Color(0xFFFFFFFF), navy: header, navyLight: headerLight, navyInk: header,
        border: lightBorder, fieldFill: lightField, accent: lightAccent, onAccent: const Color(0xFFFFFFFF),
        accentSoft: lightSoft, headerAccent: metal,
      );

  AppPalette darkOf(AppPalette base) => base.withBrand(
        bg: darkBg, cardWhite: darkCard, navy: header, navyLight: headerLight, navyInk: darkInk,
        border: darkBorder, fieldFill: darkField, accent: metal, onAccent: onMetal,
        accentSoft: darkSoft, headerAccent: metal,
      );
}

class ThemeManager {
  ThemeManager._();

  static const _keyDarkMode = 'dark_mode';

  // Sirf DO theme — dono "Executive Premium" (user ki farmaish, Dec 2026): navy + sona.
  //  * LIGHT: halka ivory zameen, safed card, gehra navy header, gehra sona (safed par bhi parha jaye).
  //  * DARK : gehra navy-kala zameen, champagne sona (pehle "Premium" kehlata tha).
  // Har likhai / chip ka contrast 4.5:1 se upar — test/theme_mode_test.dart.
  static const light = AppPalette(
    bg: Color(0xFFF6F4EF), cardWhite: Color(0xFFFFFFFF), navy: Color(0xFF0B1426), teal: Color(0xFF0E7C5F),
    red: Color(0xFFD33D45), textDark: Color(0xFF151A2B), textMuted: Color(0xFF5E6678), border: Color(0xFFE6E1D3),
    amber: Color(0xFFC27C0E), fieldFill: Color(0xFFF3F0E8), headerSubtitleColor: Color(0xFFC9B98A),
    headerBadgeOverlay: Color(0x33E2C27D), savedHighlightBg: Color(0xFFEAF5EE),
    navyInk: Color(0xFF0B1F3F), navyLight: Color(0xFF1C2742), tealDark: Color(0xFF0A6B52), redDark: Color(0xFFB3343B),
    blue: Color(0xFF2F6FD6), orange: Color(0xFFD48A1E), purple: Color(0xFF6D4FD1),
    flatPurpleBg: Color(0xFFEEEBFA), flatPurpleFg: Color(0xFF3C2F96),
    flatCoralBg: Color(0xFFFBEDE6), flatCoralFg: Color(0xFFA8400F),
    flatBlueBg: Color(0xFFE8EFFC), flatBlueFg: Color(0xFF1C4FB0),
    flatPinkBg: Color(0xFFFAEDF2), flatPinkFg: Color(0xFF8E2F50),
    flatTealBg: Color(0xFFE3F4EC), flatTealFg: Color(0xFF0B6B43),
    flatAmberBg: Color(0xFFFBF1DE), flatAmberFg: Color(0xFF8A5400),
    accent: Color(0xFF85661D), onAccent: Color(0xFFFFFFFF), premium: true, accentSoft: Color(0xFFF4ECD8),
  );

  static const dark = AppPalette(
    bg: Color(0xFF0A0F1C), cardWhite: Color(0xFF121829), navy: Color(0xFF0B1426), teal: Color(0xFF1D9673),
    red: Color(0xFFF0707A), textDark: Color(0xFFF3F1EA), textMuted: Color(0xFF9AA3B5), border: Color(0xFF232B3E),
    amber: Color(0xFFE2A54C), fieldFill: Color(0xFF161D2E), headerSubtitleColor: Color(0xFFC9B98A),
    headerBadgeOverlay: Color(0x33E2C27D), savedHighlightBg: Color(0xFF1C2A24),
    navyInk: Color(0xFFE9D9AE), navyLight: Color(0xFF1C2742), tealDark: Color(0xFF18805F), redDark: Color(0xFFD45C64),
    blue: Color(0xFF7CB3F2), orange: Color(0xFFE8B05A), purple: Color(0xFFB6A2F5),
    flatPurpleBg: Color(0xFF1E2236), flatPurpleFg: Color(0xFFC9CDF2),
    flatCoralBg: Color(0xFF2E1F1A), flatCoralFg: Color(0xFFF2B08F),
    flatBlueBg: Color(0xFF16263D), flatBlueFg: Color(0xFF9CC6F2),
    flatPinkBg: Color(0xFF2D1C26), flatPinkFg: Color(0xFFEBB3CB),
    flatTealBg: Color(0xFF14291F), flatTealFg: Color(0xFF8ED9B2),
    flatAmberBg: Color(0xFF2E2614), flatAmberFg: Color(0xFFE9CB86),
    accent: Color(0xFFE2C27D), onAccent: Color(0xFF1A1406), premium: true, accentSoft: Color(0xFF1A2133),
  );

  static const _keyThemeMode = 'theme_mode';
  static const _keyScheme = 'theme_scheme';

  /// Asal (purani) scheme — upar wale [light] / [dark] palette hi.
  static const navyGold = 'navy_gold';

  static const schemes = <ThemeScheme>[
    ThemeScheme(
      id: 'emerald', nameEn: 'Emerald Royal', nameUr: 'زمرد شاہی',
      header: Color(0xFF0B3D2E), headerLight: Color(0xFF14513E), metal: Color(0xFFDDBF6E), onMetal: Color(0xFF1A1406),
      lightAccent: Color(0xFF765A12),
      darkBg: Color(0xFF071A14), darkCard: Color(0xFF0E241C), darkBorder: Color(0xFF1E3A2F), darkField: Color(0xFF11291F),
      darkSoft: Color(0xFF13281F), darkInk: Color(0xFFE9D9AE),
      lightBg: Color(0xFFF4F1E8), lightBorder: Color(0xFFE2DCCB), lightField: Color(0xFFEFEBDF),
      lightSoft: Color(0xFFF2EAD3),
    ),
    ThemeScheme(
      id: 'maroon', nameEn: 'Royal Maroon', nameUr: 'شاہی مرون',
      header: Color(0xFF4A0E1E), headerLight: Color(0xFF64182C), metal: Color(0xFFE6B79C), onMetal: Color(0xFF2A0A12),
      lightAccent: Color(0xFF8A4127),
      darkBg: Color(0xFF160A0E), darkCard: Color(0xFF221117), darkBorder: Color(0xFF3A2028), darkField: Color(0xFF1E0F14),
      darkSoft: Color(0xFF2A141B), darkInk: Color(0xFFF0CDBB),
      lightBg: Color(0xFFFAF3EF), lightBorder: Color(0xFFEBDDD6), lightField: Color(0xFFF5EBE6),
      lightSoft: Color(0xFFF6E4DA),
    ),
    ThemeScheme(
      id: 'onyx', nameEn: 'Onyx Copper', nameUr: 'سیاہ تانبا',
      header: Color(0xFF16181C), headerLight: Color(0xFF2A2E35), metal: Color(0xFFE0A070), onMetal: Color(0xFF1A0E06),
      lightAccent: Color(0xFF934A1A),
      darkBg: Color(0xFF0E0F12), darkCard: Color(0xFF1A1C21), darkBorder: Color(0xFF2C3038), darkField: Color(0xFF1F2228),
      darkSoft: Color(0xFF2A221C), darkInk: Color(0xFFEFC9A6),
      lightBg: Color(0xFFF4F2EF), lightBorder: Color(0xFFE2DED8), lightField: Color(0xFFEEEBE6),
      lightSoft: Color(0xFFF5E6D9),
    ),
    ThemeScheme(
      id: 'purple', nameEn: 'Royal Purple', nameUr: 'شاہی جامنی',
      header: Color(0xFF2E1A47), headerLight: Color(0xFF432A63), metal: Color(0xFFE3C77E), onMetal: Color(0xFF1E1030),
      lightAccent: Color(0xFF765A12),
      darkBg: Color(0xFF120B1C), darkCard: Color(0xFF1C1329), darkBorder: Color(0xFF33264A), darkField: Color(0xFF1A1226),
      darkSoft: Color(0xFF241A33), darkInk: Color(0xFFE9D9AE),
      lightBg: Color(0xFFF6F2FA), lightBorder: Color(0xFFE4DCEE), lightField: Color(0xFFF0EAF6),
      lightSoft: Color(0xFFF1E9D6),
    ),
    ThemeScheme(
      id: 'ruby', nameEn: 'Midnight Ruby', nameUr: 'آدھی رات یاقوت',
      header: Color(0xFF0D0D14), headerLight: Color(0xFF22222E), metal: Color(0xFFF08A99), onMetal: Color(0xFF2A0A10),
      lightAccent: Color(0xFF9E1B33),
      darkBg: Color(0xFF09090E), darkCard: Color(0xFF15151E), darkBorder: Color(0xFF2A2A38), darkField: Color(0xFF1A1A24),
      darkSoft: Color(0xFF2A1519), darkInk: Color(0xFFF4B9C2),
      lightBg: Color(0xFFF5F5F8), lightBorder: Color(0xFFE0E0E8), lightField: Color(0xFFEEEEF3),
      lightSoft: Color(0xFFF8E3E7),
    ),
  ];

  /// Chuni hui rang-scheme ('navy_gold' ya [schemes] mein se koi id).
  static final ValueNotifier<String> scheme = ValueNotifier<String>(navyGold);

  /// PURE: saved value => maloom id, warna asal Navy Gold.
  static String resolveScheme(String? saved) =>
      schemes.any((x) => x.id == saved) ? saved! : navyGold;

  static ThemeScheme? schemeById(String id) {
    for (final x in schemes) {
      if (x.id == id) return x;
    }
    return null;
  }

  static Future<void> setScheme(String id) async {
    final v = resolveScheme(id);
    final p = await SharedPreferences.getInstance();
    await p.setString(_keyScheme, v);
    scheme.value = v;
  }

  /// 'light' | 'dark'. MaterialApp is par (aur [isDark] par) listen karta hai — badalne par poori app dobara banti hai.
  static final ValueNotifier<String> mode = ValueNotifier<String>(lightMode); // load() asal setting deta hai (tests mein Light)

  /// Dark => true.
  static final ValueNotifier<bool> isDark = ValueNotifier<bool>(false);

  static const lightMode = 'light', darkMode = 'dark';

  /// Purani saved setting "premium" (ab alag theme nahi) => Dark.
  static const legacyPremiumMode = 'premium';

  static AppPalette get palette => paletteFor(mode.value, scheme.value);

  // Har (mode, scheme) ka palette ek hi dafa banta hai (har rebuild par naya object nahi).
  static final _cache = <String, AppPalette>{};

  /// PURE — test/theme_mode_test.dart. [schemeId] na mile => asal Navy Gold.
  static AppPalette paletteFor(String m, [String schemeId = navyGold]) {
    final isLight = m == lightMode;
    final sc = schemeById(schemeId);
    if (sc == null) return isLight ? light : dark;
    return _cache.putIfAbsent('$schemeId-$isLight', () => isLight ? sc.lightOf(light) : sc.darkOf(dark));
  }

  /// PURE: saved setting => theme. "light" => Light; "dark" / purana "premium" / pehli dafa => Dark (executive).
  /// [legacyDark] (purana `dark_mode` switch) ab farq nahi dalta — pehle bhi bina `theme_mode` sab ko andheri theme milti thi.
  static String resolveMode(String? saved, bool? legacyDark) => saved == lightMode ? lightMode : darkMode;

  static Future<void> load() async {
    final p = await SharedPreferences.getInstance();
    scheme.value = resolveScheme(p.getString(_keyScheme));
    _apply(resolveMode(p.getString(_keyThemeMode), p.getBool(_keyDarkMode)));
  }

  static void _apply(String m) {
    isDark.value = m != lightMode;
    mode.value = m;
  }

  static Future<void> setMode(String m) async {
    final v = resolveMode(m, null);
    final p = await SharedPreferences.getInstance();
    await p.setString(_keyThemeMode, v);
    await p.setBool(_keyDarkMode, v == darkMode);
    _apply(v);
  }

  static Future<void> setDarkMode(bool enabled) => setMode(enabled ? darkMode : lightMode);

  /// Current setting ulat kar naya value wapas deta hai.
  static Future<bool> toggleDarkMode() async {
    final v = !isDark.value;
    await setDarkMode(v);
    return v;
  }
}
