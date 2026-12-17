import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ah_developer_kiryana_store/theme/theme_manager.dart';
import 'package:ah_developer_kiryana_store/widgets/app_ui.dart';

double _lum(Color c) {
  double ch(double v) => v <= 0.03928 ? v / 12.92 : math.pow((v + 0.055) / 1.055, 2.4).toDouble();
  return 0.2126 * ch(c.r) + 0.7152 * ch(c.g) + 0.0722 * ch(c.b);
}

double contrast(Color a, Color b) {
  final x = _lum(a), y = _lum(b);
  return (math.max(x, y) + 0.05) / (math.min(x, y) + 0.05);
}

void _setMode(String m) {
  ThemeManager.mode.value = m;
  ThemeManager.isDark.value = m != ThemeManager.lightMode;
}

void main() {
  tearDown(() => _setMode(ThemeManager.lightMode));

  test('AppText: 6 size, chhote se bare', () {
    expect(AppText.all.length, 6);
    for (var i = 1; i < AppText.all.length; i++) {
      expect(AppText.all[i], greaterThan(AppText.all[i - 1]));
    }
  });

  for (final m in [ThemeManager.lightMode, ThemeManager.darkMode]) {
    test('AppTone ($m): likhai card aur apne chip dono par parhi jaye', () {
      _setMode(m);
      final p = ThemeManager.palette;
      for (final t in [AppTone.good, AppTone.bad, AppTone.warn, AppTone.info, AppTone.special]) {
        expect(contrast(t.fg, p.cardWhite), greaterThanOrEqualTo(3.0), reason: '$m ${t.fg} on card');
        expect(contrast(t.fg, t.bg), greaterThanOrEqualTo(3.0), reason: '$m ${t.fg} on ${t.bg}');
        // Ulta (bhara button): fg pas-manzar, card ka rang likhai.
        expect(contrast(p.cardWhite, t.fg), greaterThanOrEqualTo(3.0), reason: '$m filled ${t.fg}');
      }
    });
  }

  test('Wasooli screens: fixed light rang nahi (theme se)', () {
    for (final f in ['wasooli_sheets.dart', 'wasooli_run_screen.dart', 'wasooli_screen.dart']) {
      final src = File('lib/screens/$f').readAsStringSync();
      for (final hex in ['0xFF4B5563', '0xFF6B7280', '0xFF374151', '0xFF111827', '0xFFD1D5DB', '0xFFEFF6FF', '0xFFF0FDF4']) {
        expect(src.contains(hex), isFalse, reason: '$f mein $hex');
      }
    }
  });

  testWidgets('AppToast: paigham dikhe, naya purane ko hata de', (t) async {
    late BuildContext ctx;
    await t.pumpWidget(MaterialApp(home: Scaffold(body: Builder(builder: (c) {
      ctx = c;
      return const SizedBox();
    }))));
    AppToast.show(ctx, 'pehla');
    await t.pump();
    AppToast.error(ctx, 'doosra');
    await t.pump(const Duration(seconds: 1));
    expect(find.text('doosra'), findsOneWidget);
    expect(find.byIcon(Icons.error_rounded), findsOneWidget);
  });

  testWidgets('AppDialogs.confirm: Haan => true, Cancel => false', (t) async {
    late BuildContext ctx;
    await t.pumpWidget(MaterialApp(home: Scaffold(body: Builder(builder: (c) {
      ctx = c;
      return const SizedBox();
    }))));
    var f = AppDialogs.confirm(ctx, title: 'T', message: 'M', okLabel: 'Haan', danger: true);
    await t.pumpAndSettle();
    await t.tap(find.text('Haan'));
    await t.pumpAndSettle();
    expect(await f, isTrue);

    f = AppDialogs.confirm(ctx, title: 'T', message: 'M', okLabel: 'Haan', cancelLabel: 'Nahi');
    await t.pumpAndSettle();
    await t.tap(find.text('Nahi'));
    await t.pumpAndSettle();
    expect(await f, isFalse);
  });
}
