import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../theme/theme_manager.dart';
import 'app_ui.dart';

/// Pehli dafa ki chhoti madad (Dec 2026): screen ke upar ek narm patti — "Samajh gaya" dabane ke baad is device
/// par dobara kabhi nahi. Nayi dukaan / naya staff app khud seekhe. Settings > "Tips dobara dikhao" sab wapas.
class TipBanner extends StatefulWidget {
  /// Har tip ka apna pakka naam (e.g. 'sale').
  final String id;
  final String text;
  final IconData icon;
  const TipBanner({super.key, required this.id, required this.text, this.icon = Icons.lightbulb_outline_rounded});

  static String prefKey(String id) => 'tip_seen_$id';

  /// Sab tips dobara (Settings).
  static Future<void> resetAll() async {
    try {
      final p = await SharedPreferences.getInstance();
      for (final k in p.getKeys().where((k) => k.startsWith('tip_seen_')).toList()) {
        await p.remove(k);
      }
    } catch (_) {}
  }

  @override
  State<TipBanner> createState() => _TipBannerState();
}

class _TipBannerState extends State<TipBanner> {
  bool _show = false;

  @override
  void initState() {
    super.initState();
    () async {
      try {
        final seen = (await SharedPreferences.getInstance()).getBool(TipBanner.prefKey(widget.id)) ?? false;
        if (mounted && !seen) setState(() => _show = true);
      } catch (_) {}
    }();
  }

  Future<void> _dismiss() async {
    setState(() => _show = false);
    try {
      await (await SharedPreferences.getInstance()).setBool(TipBanner.prefKey(widget.id), true);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    if (!_show) return const SizedBox.shrink();
    final p = ThemeManager.palette;
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.fromLTRB(12, 10, 4, 10),
      decoration: BoxDecoration(
        color: AppBrand.primary.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppBrand.primary.withValues(alpha: 0.4)),
      ),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(padding: const EdgeInsets.only(top: 2), child: Icon(widget.icon, size: 20, color: AppBrand.ink)),
        const SizedBox(width: 10),
        Expanded(
          child: Text(widget.text, style: TextStyle(fontSize: AppText.small, height: 1.35, color: p.textDark)),
        ),
        TextButton(
          onPressed: _dismiss,
          style: TextButton.styleFrom(foregroundColor: AppBrand.ink, minimumSize: const Size(44, 36)),
          child: const Text('OK'),
        ),
      ]),
    );
  }
}
