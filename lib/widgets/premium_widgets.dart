import 'package:flutter/material.dart';
import '../theme/app_colors.dart';
import '../theme/theme_manager.dart';
import 'app_ui.dart';

/// Mirrors `premiumCard()` in ProductActivity.kt: white rounded card with an
/// optional colored two-tone gradient accent strip along the top edge.
class PremiumCard extends StatelessWidget {
  final Widget child;
  final Color? accentTop;
  final EdgeInsetsGeometry padding;

  const PremiumCard({
    super.key,
    required this.child,
    this.accentTop,
    this.padding = const EdgeInsets.all(20),
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      decoration: BoxDecoration(
        color: ThemeManager.palette.cardWhite,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: ThemeManager.palette.border, width: 1.2),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.06),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (accentTop != null)
            Container(
              height: 5,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [accentTop!, AppColors.fade(accentTop!)],
                ),
              ),
            ),
          Padding(padding: padding, child: child),
        ],
      ),
    );
  }
}

/// Mirrors `badgeIcon()`: a small round colored gradient badge with an emoji
/// / icon centered inside, with a soft shadow.
/// Ultra premium: rangeen emoji ki jagah EK RANG ka saaf icon (sunehra / accent). Jo emoji map mein nahi, wo emoji hi.
IconData? premiumIconFor(String emoji) => _premiumIcons[_emojiKey(emoji)];

/// '🗑️' aur '🗑' (variation selector ke saath / baghair) ek hi — har jagah ek jaisa icon.
String _emojiKey(String e) => e.replaceAll('\uFE0F', '').trim();

const _premiumIcons = <String, IconData>{
  '📏': Icons.straighten_rounded,
  '🧾': Icons.receipt_long_outlined,
  '📦': Icons.inventory_2_outlined,
  '💾': Icons.save_outlined,
  '💵': Icons.payments_outlined,
  '💰': Icons.account_balance_wallet_outlined,
  '₨': Icons.currency_rupee_rounded,
  '🔢': Icons.pin_outlined,
  '✔': Icons.check_rounded,
  '✓': Icons.check_rounded,
  '✅': Icons.check_circle_outline_rounded,
  '✚': Icons.add_rounded,
  '➕': Icons.add_rounded,
  '+': Icons.add_rounded,
  '➖': Icons.discount_outlined,
  '✕': Icons.close_rounded,
  '🧺': Icons.shopping_basket_outlined,
  '🤝': Icons.handshake_outlined,
  '🛒': Icons.shopping_cart_outlined,
  '🗑': Icons.delete_outline_rounded,
  '🗃': Icons.inventory_outlined,
  '🗂': Icons.folder_outlined,
  '📂': Icons.folder_open_outlined,
  '🔹': Icons.label_outline_rounded,
  '🔸': Icons.label_outline_rounded,
  '🏷': Icons.sell_outlined,
  '🏪': Icons.storefront_outlined,
  '⚡': Icons.bolt_rounded,
  '⚠': Icons.warning_amber_rounded,
  '📊': Icons.bar_chart_rounded,
  '📈': Icons.trending_up_rounded,
  '✏': Icons.edit_outlined,
  '📅': Icons.calendar_month_outlined,
  '🔍': Icons.search_rounded,
  '📄': Icons.picture_as_pdf_outlined,
  '🖨': Icons.print_outlined,
  '🔗': Icons.share_outlined,
  '🔑': Icons.key_outlined,
  '🔒': Icons.lock_outline_rounded,
  '📞': Icons.call_outlined,
  '📋': Icons.content_paste_rounded,
  '💳': Icons.credit_card_outlined,
  '🎉': Icons.celebration_outlined,
  '👤': Icons.person_outline_rounded,
  '👥': Icons.groups_outlined,
  '🏦': Icons.account_balance_outlined,
  '📱': Icons.smartphone_outlined,
  '💬': Icons.chat_outlined,
  '🔔': Icons.notifications_none_rounded,
  '⏰': Icons.alarm_outlined,
};

/// '📦 Full Backup' => (inventory icon, 'Full Backup'). Shuru mein pehchana hua emoji na ho => (null, poori likhai).
(IconData?, String) splitEmojiLabel(String label) {
  final t = label.trimLeft();
  if (t.isEmpty) return (null, label);
  final first = t.characters.first;
  final icon = premiumIconFor(first);
  if (icon == null) return (null, label);
  return (icon, t.substring(first.length).trim());
}

/// Button / unwan ki likhai jo emoji se shuru ho: rangeen emoji ki jagah saaf, ek rang ka icon (HD, har phone par
/// ek jaisa). Baqi likhai wese hi. Icon ka rang likhai jaisa (ya [iconColor]).
class EmojiLabel extends StatelessWidget {
  final String label;
  final TextStyle? style;
  final Color? iconColor;
  final double? iconSize;
  final TextAlign? textAlign;
  final MainAxisAlignment alignment;

  const EmojiLabel(this.label,
      {super.key, this.style, this.iconColor, this.iconSize, this.textAlign, this.alignment = MainAxisAlignment.center});

  @override
  Widget build(BuildContext context) {
    final (icon, text) = splitEmojiLabel(label);
    if (icon == null) return Text(label, style: style, textAlign: textAlign);
    final eff = DefaultTextStyle.of(context).style.merge(style);
    return Row(mainAxisSize: MainAxisSize.min, mainAxisAlignment: alignment, children: [
      Icon(icon, size: iconSize ?? ((eff.fontSize ?? 14) + 4), color: iconColor ?? eff.color),
      const SizedBox(width: 8),
      Flexible(child: Text(text, style: style, textAlign: textAlign)),
    ]);
  }
}

/// Gol nishan: narm (halka rang + bareek kinara) daire mein accent rang ka icon — bhara rangeen gola nahi.
class BadgeIcon extends StatelessWidget {
  final String emoji;
  final Color color;
  final double size;

  const BadgeIcon({super.key, required this.emoji, required this.color, this.size = 30});

  @override
  Widget build(BuildContext context) {
    final icon = premiumIconFor(emoji);
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: color.withValues(alpha: 0.12),
        border: Border.all(color: color.withValues(alpha: 0.45), width: 1.2),
      ),
      child: icon != null
          ? Icon(icon, size: size * 0.52, color: color)
          : Text(emoji, style: TextStyle(fontSize: size * 0.42)),
    );
  }
}

class SectionLabel extends StatelessWidget {
  final String emoji;
  final String label;
  final Color accent;

  /// Daayen kone ka button (jaise Add Item mein "Scan").
  final Widget? trailing;

  const SectionLabel({super.key, required this.emoji, required this.label, required this.accent, this.trailing});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Row(
        children: [
          BadgeIcon(emoji: emoji, color: accent),
          const SizedBox(width: 10),
          Text(
            label.toUpperCase(),
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.bold,
              color: ThemeManager.palette.textDark,
              letterSpacing: 0.4,
            ),
          ),
          if (trailing != null) ...[const Spacer(), trailing!],
        ],
      ),
    );
  }
}

/// Mirrors `premiumLabeledField()`: colored round badge + a small persistent
/// uppercase label ABOVE the input, so the field's meaning never disappears
/// once it has a value in it.
class PremiumLabeledField extends StatelessWidget {
  final String emoji;
  final String label;
  final Color accent;
  final TextEditingController controller;
  final TextInputType keyboardType;
  final String hint;
  final TextInputAction textInputAction;
  final ValueChanged<String>? onChanged;
  final FocusNode? focusNode;
  final VoidCallback? onSubmitted;

  /// false greys the box out (e.g. Paid Amount while a Split Payment is active).
  final bool enabled;

  /// true: badge icon chhupa kar kam jagah mein (ek row mein kai fields ke liye).
  final bool compact;

  /// true: Enter/OK dabane par Flutter ka default "agle field par jao / keyboard band karo" na chale
  /// (sirf `onSubmitted` chale). Tez OK dabane par focus beech mein dusre widget par jaa kar keyboard
  /// ki qism badalta aur rate kaat deta tha.
  final bool keepFocusOnSubmit;

  const PremiumLabeledField({
    super.key,
    required this.emoji,
    required this.label,
    required this.accent,
    required this.controller,
    this.keyboardType = const TextInputType.numberWithOptions(decimal: true),
    this.hint = '0',
    this.textInputAction = TextInputAction.next,
    this.onChanged,
    this.focusNode,
    this.onSubmitted,
    this.enabled = true,
    this.compact = false,
    this.keepFocusOnSubmit = false,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: compact ? 12 : 14, vertical: 8),
      decoration: BoxDecoration(
        color: ThemeManager.palette.fieldFill,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: ThemeManager.palette.border, width: 1.2),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          if (!compact) ...[
            BadgeIcon(emoji: emoji, color: accent, size: 38),
            const SizedBox(width: 14),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label.toUpperCase(),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 9.5,
                    fontWeight: FontWeight.bold,
                    color: accent,
                    letterSpacing: 0.4,
                  ),
                ),
                TextField(
                  controller: controller,
                  focusNode: focusNode,
                  enabled: enabled,
                  keyboardType: keyboardType,
                  textInputAction: textInputAction,
                  onChanged: onChanged,
                  onEditingComplete: keepFocusOnSubmit ? () {} : null,
                  onSubmitted: (_) => onSubmitted?.call(),
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: ThemeManager.palette.textDark,
                  ),
                  decoration: InputDecoration(
                    hintText: hint,
                    hintStyle: TextStyle(color: ThemeManager.palette.textMuted, fontWeight: FontWeight.normal),
                    isDense: true,
                    contentPadding: EdgeInsets.zero,
                    border: InputBorder.none,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Mirrors `gradientBg()` used on Save/Delete/action buttons: diagonal
/// two-color gradient pill with white bold text.
class GradientButton extends StatelessWidget {
  final String label;
  final String? emoji;
  final Color start;
  final Color end;
  final VoidCallback onTap;
  final double radius;
  final EdgeInsetsGeometry padding;

  const GradientButton({
    super.key,
    required this.label,
    this.emoji,
    required this.start,
    required this.end,
    required this.onTap,
    this.radius = 30,
    this.padding = const EdgeInsets.symmetric(horizontal: 22, vertical: 12),
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(radius),
        onTap: onTap,
        child: Ink(
          padding: padding,
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [start, end],
            ),
            borderRadius: BorderRadius.circular(radius),
            boxShadow: [
              BoxShadow(color: start.withValues(alpha: 0.35), blurRadius: 6, offset: const Offset(0, 2)),
            ],
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (emoji != null) ...[
                premiumIconFor(emoji!) != null
                    ? Icon(premiumIconFor(emoji!), size: 18, color: AppBrand.onFill(start))
                    : Text(emoji!, style: const TextStyle(fontSize: 12.5)),
                const SizedBox(width: 8),
              ],
              Text(
                label,
                style: TextStyle(
                  color: AppBrand.onFill(start),
                  fontWeight: FontWeight.bold,
                  fontSize: 12.5,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
