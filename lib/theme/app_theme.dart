import 'package:flutter/material.dart';

import 'theme_manager.dart';

/// Hanna Software Series ka "premium" design system — poori app (67 screens) ek hi jagah se:
/// navy (#0B2545) + gold (#F5B841) brand, gol konay, saaf borders, bold buttons, floating snackbars.
///
/// Sirf shape / rang / typography — kisi button ya field ki unchai (size) nahi badli,
/// taa ke purani screens ka layout na toote. Jo screen apna style deti hai wo waise hi rehta hai.
class AppTheme {
  AppTheme._();

  /// Hanna brand gold (app icon ka barcode).
  static const gold = Color(0xFFF5B841);

  /// Navy header / snackbar (gehri zameen) par sona — Light aur Dark dono mein champagne (Light ka gehra sona navy par dab jata).
  static Color get accentGold => ThemeManager.palette.headerAccent;

  static ThemeData build(AppPalette p, bool dark) {
    final brightness = dark ? Brightness.dark : Brightness.light;
    final primary = dark ? p.navyInk : p.navy;
    final scheme = ColorScheme.fromSeed(seedColor: p.navy, brightness: brightness).copyWith(
      primary: primary,
      onPrimary: dark ? p.navy : Colors.white,
      secondary: p.teal,
      tertiary: p.premium ? p.accent : gold,
      surface: p.cardWhite,
      onSurface: p.textDark,
      onSurfaceVariant: p.textMuted,
      surfaceContainerLowest: p.cardWhite,
      surfaceContainerLow: p.cardWhite,
      surfaceContainer: p.cardWhite,
      surfaceContainerHigh: p.cardWhite,
      surfaceContainerHighest: p.fieldFill,
      outline: p.textMuted,
      outlineVariant: p.border,
      error: p.red,
    );

    final r12 = BorderRadius.circular(12);
    final r14 = BorderRadius.circular(14);
    final shape12 = RoundedRectangleBorder(borderRadius: r12);
    const btnText = TextStyle(fontWeight: FontWeight.w700, letterSpacing: 0.2);
    // Dark mode mein navy button background ke saath gum ho jata — wahan halka navy.
    final btnBg = dark ? p.navyLight : p.navy;
    // Premium: asal kaam wale (filled) button sunehre, un par gehri likhai — executive look.
    final fillBg = p.premium ? p.accent : btnBg;
    final fillFg = p.premium ? p.onAccent : Colors.white;
    final accentGold = p.premium ? p.accent : AppTheme.gold;

    final base = ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: p.bg,
      canvasColor: p.cardWhite,
      dividerColor: p.border,
      fontFamily: 'Roboto',
      visualDensity: VisualDensity.standard,
    );

    // HD hindse (Dec 2026): har raqam barabar chaurai ki (tabular) — Rs 1,111 aur Rs 8,888 ek seedh mein, list /
    // bill / report mein column saaf. Har likhai DefaultTextStyle se ye le leti hai (apna style dene wali bhi).
    const nums = [FontFeature.tabularFigures()];
    TextStyle? tab(TextStyle? t) => t?.copyWith(fontFeatures: nums);
    final applied = base.textTheme.apply(bodyColor: p.textDark, displayColor: p.textDark);
    final text = applied.copyWith(
          bodyLarge: tab(applied.bodyLarge),
          bodyMedium: tab(applied.bodyMedium),
          bodySmall: tab(applied.bodySmall?.copyWith(color: p.textMuted)),
          titleLarge: tab(base.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800, color: p.textDark, letterSpacing: 0.1)),
          titleMedium: tab(base.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700, color: p.textDark)),
          titleSmall: tab(base.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700, color: p.textDark)),
          labelLarge: tab(base.textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w700)),
          headlineSmall: tab(applied.headlineSmall?.copyWith(fontWeight: FontWeight.w800)),
          headlineMedium: tab(applied.headlineMedium?.copyWith(fontWeight: FontWeight.w800)),
        );

    return base.copyWith(
      textTheme: text,

      // Screen badalna: har jagah narm fade + halki slide — "sasta jhatka" nahi.
      pageTransitionsTheme: const PageTransitionsTheme(builders: {
        TargetPlatform.android: FadeForwardsPageTransitionsBuilder(),
        TargetPlatform.windows: FadeForwardsPageTransitionsBuilder(),
        TargetPlatform.linux: FadeForwardsPageTransitionsBuilder(),
        TargetPlatform.iOS: FadeForwardsPageTransitionsBuilder(),
        TargetPlatform.macOS: FadeForwardsPageTransitionsBuilder(),
      }),

      // Premium: app bar zameen jaisa gehra, icon sunehre, neeche bareek lakeer — doosri themes waisi hi.
      appBarTheme: p.premium
          ? AppBarTheme(
              backgroundColor: p.bg,
              foregroundColor: p.textDark,
              surfaceTintColor: Colors.transparent,
              elevation: 0,
              scrolledUnderElevation: 0,
              iconTheme: IconThemeData(color: p.accent),
              actionsIconTheme: IconThemeData(color: p.accent),
              titleTextStyle: TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: p.textDark, letterSpacing: 0.2),
              shape: Border(bottom: BorderSide(color: p.border)),
            )
          : null,

      // Cards: safed, halka border, gol konay — shadow nahi (saaf "flat premium").
      // + Light mein bohat halka saya (card zameen se upar uthta lage — HD gehrai); Dark mein saya nahi dikhta, border kaafi.
      cardTheme: CardThemeData(
        color: p.cardWhite,
        surfaceTintColor: Colors.transparent,
        elevation: dark ? 0 : 1.2,
        shadowColor: p.navy.withValues(alpha: 0.10),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: p.border)),
      ),

      // Input boxes: gol konay (outline). SIRF `border` — enabled/focused colors Flutter khud state se deta hai,
      // aur jo field `border: InputBorder.none` deti hai (28 jagah) wo bina line ke hi rehti hai.
      // `filled` jaan boojh kar nahi: bina-border fields ke peeche rang ka dabba aa jata.
      inputDecorationTheme: InputDecorationThemeData(
        border: OutlineInputBorder(borderRadius: r12),
        floatingLabelStyle: TextStyle(color: p.navyInk, fontWeight: FontWeight.w700),
        hintStyle: TextStyle(color: p.textMuted.withValues(alpha: 0.85)),
      ),

      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: fillBg,
          foregroundColor: fillFg,
          shape: shape12,
          textStyle: btnText,
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(shape: shape12, textStyle: btnText, elevation: 0),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: p.navyInk,
          side: BorderSide(color: p.border, width: 1.3),
          shape: shape12,
          textStyle: btnText,
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(foregroundColor: p.navyInk, shape: shape12, textStyle: btnText),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: fillBg,
        foregroundColor: fillFg,
        elevation: 2,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),

      dialogTheme: DialogThemeData(
        backgroundColor: p.cardWhite,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
        titleTextStyle: TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: p.textDark),
        contentTextStyle: TextStyle(fontSize: 14.5, height: 1.4, color: p.textDark),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: p.cardWhite,
        surfaceTintColor: Colors.transparent,
        modalBackgroundColor: p.cardWhite,
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: p.cardWhite,
        surfaceTintColor: Colors.transparent,
        elevation: 6,
        shape: RoundedRectangleBorder(borderRadius: r14, side: BorderSide(color: p.border)),
        textStyle: TextStyle(color: p.textDark, fontSize: 14, fontWeight: FontWeight.w500),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: dark ? p.navyLight : p.navy,
        contentTextStyle: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w500),
        actionTextColor: AppTheme.accentGold,
        shape: RoundedRectangleBorder(borderRadius: r14),
        elevation: 4,
      ),
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(color: p.navy, borderRadius: BorderRadius.circular(8)),
        textStyle: const TextStyle(color: Colors.white, fontSize: 12),
        waitDuration: const Duration(milliseconds: 400),
      ),

      chipTheme: ChipThemeData(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        side: BorderSide(color: p.border),
        backgroundColor: p.cardWhite,
        selectedColor: p.flatBlueBg,
        labelStyle: TextStyle(color: p.textDark, fontWeight: FontWeight.w600),
        checkmarkColor: p.flatBlueFg,
      ),
      listTileTheme: ListTileThemeData(
        iconColor: p.navyInk,
        titleTextStyle: TextStyle(color: p.textDark, fontSize: 15, fontWeight: FontWeight.w600),
        subtitleTextStyle: TextStyle(color: p.textMuted, fontSize: 12.5),
        shape: shape12,
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? Colors.white : null),
        trackColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? p.teal : null),
        trackOutlineColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? p.teal : null),
      ),
      checkboxTheme: CheckboxThemeData(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(5)),
        fillColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? p.teal : null),
      ),
      radioTheme: RadioThemeData(
        fillColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? p.teal : null),
      ),
      // Tareekh chunna (23 jagah): upar header patti dukaan ke rang mein + chamakti dhaat — baqi app jaisa premium.
      datePickerTheme: DatePickerThemeData(
        backgroundColor: p.cardWhite,
        surfaceTintColor: Colors.transparent,
        headerBackgroundColor: p.navy,
        headerForegroundColor: p.headerAccent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
        dayStyle: const TextStyle(fontWeight: FontWeight.w600, fontFeatures: nums),
        todayForegroundColor: WidgetStatePropertyAll(p.navyInk),
        todayBorder: BorderSide(color: p.accent, width: 1.5),
        dayBackgroundColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? fillBg : null),
        dayForegroundColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? fillFg : null),
        yearBackgroundColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? fillBg : null),
        yearForegroundColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? fillFg : null),
        rangeSelectionBackgroundColor: p.accentSoft,
        confirmButtonStyle: TextButton.styleFrom(foregroundColor: p.navyInk, textStyle: btnText),
        cancelButtonStyle: TextButton.styleFrom(foregroundColor: p.textMuted, textStyle: btnText),
      ),
      timePickerTheme: TimePickerThemeData(
        backgroundColor: p.cardWhite,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
        dialHandColor: fillBg,
        hourMinuteShape: RoundedRectangleBorder(borderRadius: r14),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          shape: WidgetStatePropertyAll(shape12),
          side: WidgetStatePropertyAll(BorderSide(color: p.border)),
          textStyle: const WidgetStatePropertyAll(btnText),
          backgroundColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? p.accentSoft : p.cardWhite),
          foregroundColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? p.navyInk : p.textMuted),
          iconColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? p.accent : p.textMuted),
        ),
      ),
      expansionTileTheme: ExpansionTileThemeData(
        shape: const RoundedRectangleBorder(side: BorderSide.none),
        collapsedShape: const RoundedRectangleBorder(side: BorderSide.none),
        iconColor: p.accent,
        collapsedIconColor: p.textMuted,
        textColor: p.textDark,
      ),
      menuTheme: MenuThemeData(
        style: MenuStyle(
          backgroundColor: WidgetStatePropertyAll(p.cardWhite),
          surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
          shape: WidgetStatePropertyAll(RoundedRectangleBorder(borderRadius: r14, side: BorderSide(color: p.border))),
        ),
      ),
      badgeTheme: BadgeThemeData(backgroundColor: p.red, textColor: Colors.white),
      progressIndicatorTheme: ProgressIndicatorThemeData(color: p.teal, linearTrackColor: p.border),
      dividerTheme: DividerThemeData(color: p.border, thickness: 1, space: 1),
      tabBarTheme: TabBarThemeData(
        labelColor: p.navyInk,
        unselectedLabelColor: p.textMuted,
        indicatorColor: accentGold,
        indicatorSize: TabBarIndicatorSize.label,
        labelStyle: const TextStyle(fontWeight: FontWeight.w800),
        unselectedLabelStyle: const TextStyle(fontWeight: FontWeight.w600),
        dividerColor: p.border,
      ),
      dataTableTheme: DataTableThemeData(
        headingRowColor: WidgetStatePropertyAll(p.fieldFill),
        headingTextStyle: TextStyle(color: p.textDark, fontWeight: FontWeight.w800, fontSize: 13),
        dataTextStyle: TextStyle(color: p.textDark, fontSize: 13),
        dividerThickness: 1,
      ),
      // PC: patla, gol, halka scrollbar.
      scrollbarTheme: ScrollbarThemeData(
        radius: const Radius.circular(8),
        thickness: const WidgetStatePropertyAll(8),
        thumbColor: WidgetStatePropertyAll(p.textMuted.withValues(alpha: 0.45)),
      ),
    );
  }
}
