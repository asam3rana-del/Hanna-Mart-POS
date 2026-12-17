import 'package:flutter/material.dart';

import '../utils/loc.dart';
import '../theme/theme_manager.dart';

/// Rang-scheme chunne ke gole (Settings > Appearance aur Shop Setup). Tap => poori app foran naye rang mein
/// (restart nahi). Light / Dark alag se — har scheme dono mein chalti hai.
class ThemeSchemePicker extends StatelessWidget {
  const ThemeSchemePicker({super.key});

  static const _navyGold = (
    id: ThemeManager.navyGold,
    en: 'Navy Gold',
    ur: 'نیوی سنہرا',
    header: Color(0xFF0B1426),
    metal: Color(0xFFE2C27D),
  );

  @override
  Widget build(BuildContext context) {
    final p = ThemeManager.palette;
    final items = [
      _navyGold,
      for (final s in ThemeManager.schemes) (id: s.id, en: s.nameEn, ur: s.nameUr, header: s.header, metal: s.metal),
    ];
    return ValueListenableBuilder<String>(
      valueListenable: ThemeManager.scheme,
      builder: (_, current, __) => Wrap(
        spacing: 10,
        runSpacing: 12,
        children: [
          for (final it in items)
            Semantics(
              button: true,
              selected: it.id == current,
              label: Loc.t(it.en, it.ur),
              child: InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () => ThemeManager.setScheme(it.id),
                child: SizedBox(
                  width: 76,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 48,
                        height: 48,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: [it.header, it.header, it.metal, it.metal],
                            stops: const [0, 0.55, 0.55, 1],
                          ),
                          border: Border.all(
                            color: it.id == current ? p.accent : p.border,
                            width: it.id == current ? 3 : 1,
                          ),
                        ),
                        child: it.id == current ? Icon(Icons.check_rounded, color: it.metal, size: 22) : null,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        Loc.t(it.en, it.ur),
                        textAlign: TextAlign.center,
                        maxLines: 2,
                        style: TextStyle(
                          fontSize: 11.5,
                          height: 1.15,
                          color: it.id == current ? p.textDark : p.textMuted,
                          fontWeight: it.id == current ? FontWeight.bold : FontWeight.normal,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
