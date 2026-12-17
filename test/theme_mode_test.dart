import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:ah_developer_kiryana_store/theme/theme_manager.dart';

/// WCAG contrast ratio (1..21).
double _contrast(Color a, Color b) {
  final la = a.computeLuminance(), lb = b.computeLuminance();
  final hi = la > lb ? la : lb, lo = la > lb ? lb : la;
  return (hi + 0.05) / (lo + 0.05);
}

void main() {
  group('resolveMode', () {
    test('light => light; dark / purana premium => dark', () {
      expect(ThemeManager.resolveMode('light', true), 'light');
      expect(ThemeManager.resolveMode('dark', false), 'dark');
      expect(ThemeManager.resolveMode('premium', null), 'dark');
    });
    test('pehli dafa / ajeeb value => dark (executive)', () {
      expect(ThemeManager.resolveMode(null, true), 'dark');
      expect(ThemeManager.resolveMode(null, false), 'dark');
      expect(ThemeManager.resolveMode(null, null), 'dark');
      expect(ThemeManager.resolveMode('ajeeb', null), 'dark');
    });
  });

  test('paletteFor: sirf do theme, dono premium', () {
    expect(ThemeManager.paletteFor('light').bg, ThemeManager.light.bg);
    expect(ThemeManager.paletteFor('dark').bg, ThemeManager.dark.bg);
    expect(ThemeManager.paletteFor('premium').bg, ThemeManager.dark.bg);
    expect(ThemeManager.light.premium, isTrue);
    expect(ThemeManager.dark.premium, isTrue);
  });

  group('rang-scheme', () {
    test('resolveScheme: maloom id wahi, baqi sab => navy_gold', () {
      expect(ThemeManager.resolveScheme(null), ThemeManager.navyGold);
      expect(ThemeManager.resolveScheme('ajeeb'), ThemeManager.navyGold);
      for (final s in ThemeManager.schemes) {
        expect(ThemeManager.resolveScheme(s.id), s.id);
      }
      expect(ThemeManager.schemes.map((s) => s.id).toSet().length, ThemeManager.schemes.length, reason: 'id dohri');
    });
    test('navy_gold / ghalat id => asal palette', () {
      expect(identical(ThemeManager.paletteFor('light', 'navy_gold'), ThemeManager.light), isTrue);
      expect(identical(ThemeManager.paletteFor('dark', 'ajeeb'), ThemeManager.dark), isTrue);
    });
    test('scheme sirf pehchaan ke rang badle — hisaab ke rang (hara / laal) wahi', () {
      for (final s in ThemeManager.schemes) {
        for (final (m, base) in [('light', ThemeManager.light), ('dark', ThemeManager.dark)]) {
          final p = ThemeManager.paletteFor(m, s.id);
          expect(p.navy, s.header, reason: s.id);
          expect(p.teal, base.teal, reason: '${s.id} teal');
          expect(p.red, base.red, reason: '${s.id} red');
          expect(p.amber, base.amber, reason: '${s.id} amber');
          expect(p.textDark, base.textDark, reason: '${s.id} textDark');
          expect(p.premium, isTrue);
          expect(identical(ThemeManager.paletteFor(m, s.id), p), isTrue, reason: 'cache');
        }
      }
    });
  });

  final all = <(String, AppPalette)>[
    ('light', ThemeManager.light),
    ('dark', ThemeManager.dark),
    for (final s in ThemeManager.schemes) ...[
      ('${s.id}-light', ThemeManager.paletteFor('light', s.id)),
      ('${s.id}-dark', ThemeManager.paletteFor('dark', s.id)),
    ],
  ];
  for (final (name, p) in all) {
    test('$name: likhai saaf parhi jaye (4.5:1) — bg aur card dono par', () {
      for (final surface in [p.bg, p.cardWhite]) {
        expect(_contrast(p.textDark, surface), greaterThan(4.5), reason: 'textDark');
        expect(_contrast(p.textMuted, surface), greaterThan(4.5), reason: 'textMuted');
        expect(_contrast(p.navyInk, surface), greaterThan(4.5), reason: 'navyInk');
        expect(_contrast(p.accent, surface), greaterThan(4.5), reason: 'accent');
      }
      expect(_contrast(p.onAccent, p.accent), greaterThan(4.5));
      // Navy header par safed likhai.
      expect(_contrast(const Color(0xFFFFFFFF), p.navy), greaterThan(4.5));
      // Header patti par chamakti dhaat (unwan / chip) — dono rangon par parhi jaye.
      expect(_contrast(p.headerAccent, p.navy), greaterThan(4.5), reason: 'headerAccent/navy');
      expect(_contrast(p.headerAccent, p.navyLight), greaterThan(4.5), reason: 'headerAccent/navyLight');
      for (final (bg, fg) in [
        (p.flatPurpleBg, p.flatPurpleFg),
        (p.flatCoralBg, p.flatCoralFg),
        (p.flatBlueBg, p.flatBlueFg),
        (p.flatPinkBg, p.flatPinkFg),
        (p.flatTealBg, p.flatTealFg),
        (p.flatAmberBg, p.flatAmberFg),
      ]) {
        expect(_contrast(fg, bg), greaterThan(4.5), reason: '$fg on $bg');
      }
    });
  }
}
