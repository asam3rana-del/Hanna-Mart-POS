import 'package:flutter/material.dart';

/// Hanna Software Series — Hanna Mart ka HD logo (wahi app icon: navy background, patli gold ring, gold "H" ke
/// sutoon, beech mein POS ka nishan). Login / About / License par — Hanna Footwear ke HannaShoeLogo jaisa.
/// Tasveer: assets/images/hanna_pos_icon.png (512 px, app_icon/hanna_pos_icon_1024.png se).
class HannaPosLogo extends StatelessWidget {
  const HannaPosLogo({super.key, this.size = 64, this.glow = false});

  final double size;

  /// Sunehri chamak (gehre hero par).
  final bool glow;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(size * 0.22),
        boxShadow: [
          if (glow) BoxShadow(color: const Color(0xFFE2C27D).withValues(alpha: 0.35), blurRadius: size * 0.4),
          BoxShadow(color: Colors.black.withValues(alpha: 0.28), blurRadius: size * 0.12, offset: Offset(0, size * 0.04)),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(size * 0.22),
        child: Image.asset('assets/images/hanna_pos_icon.png',
            width: size, height: size, fit: BoxFit.cover, filterQuality: FilterQuality.high),
      ),
    );
  }
}
