part of 'product_screen.dart';

// product_screen.dart se alag kiya (sirf jagah badli, code wahi).

class _ProductCard extends StatelessWidget {
  final Product product;
  final bool isJustSaved;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  const _ProductCard({required this.product, required this.isJustSaved, required this.onEdit, required this.onDelete});

  @override
  Widget build(BuildContext context) {
    final accent = isJustSaved ? ThemeManager.palette.teal : ThemeManager.palette.navyInk;
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: isJustSaved ? ThemeManager.palette.savedHighlightBg : ThemeManager.palette.cardWhite,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: isJustSaved ? ThemeManager.palette.teal : ThemeManager.palette.border, width: 1.2),
        boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.05), blurRadius: 6, offset: const Offset(0, 2))],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 40,
                height: 40,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: LinearGradient(colors: [accent, isJustSaved ? ThemeManager.palette.tealDark : ThemeManager.palette.navyLight]),
                ),
                child: Text(
                  product.name.trim().isNotEmpty ? product.name.trim()[0].toUpperCase() : '?',
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      isJustSaved ? '✓ ${product.name}' : product.name,
                      style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: isJustSaved ? ThemeManager.palette.teal : ThemeManager.palette.textDark),
                    ),
                    Text(product.category, style: TextStyle(fontSize: 11.5, color: ThemeManager.palette.textMuted)),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(
                  gradient: LinearGradient(colors: [ThemeManager.palette.teal, ThemeManager.palette.tealDark]),
                  borderRadius: BorderRadius.circular(30),
                ),
                child: Text('📊 ${product.formatStockBreakdown()}', style: const TextStyle(color: Colors.white, fontSize: 10.5, fontWeight: FontWeight.bold)),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Divider(height: 1, color: ThemeManager.palette.border),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(child: _priceChip('🛒', Loc.t('Purchase', 'خریداری'), product.cost, ThemeManager.palette.textMuted)),
              const SizedBox(width: 6),
              Expanded(child: _priceChip('📦', Loc.t('Wholesale', 'تھوک'), product.wholesalePrice, ThemeManager.palette.blue)),
              const SizedBox(width: 6),
              Expanded(child: _priceChip('🏪', Loc.t('Retail', 'پرچون'), product.salePrice, ThemeManager.palette.teal)),
            ],
          ),
          if (product.secondaryUnit.isNotEmpty) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(color: ThemeManager.palette.fieldFill, borderRadius: BorderRadius.circular(10), border: Border.all(color: ThemeManager.palette.border)),
              child: Text(
                '📏 1 ${product.unit} = ${_trimNum(product.secondaryUnitQty)} ${product.secondaryUnit}'
                '${product.tertiaryUnit.isNotEmpty && product.tertiaryUnitQty > 0 ? "   •   1 ${product.secondaryUnit} = ${_trimNum(product.tertiaryUnitQty)} ${product.tertiaryUnit}" : ""}',
                style: TextStyle(fontSize: 11.5, color: ThemeManager.palette.textMuted),
              ),
            ),
          ],
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: GradientButton(
                  label: Loc.t('Edit', 'ترمیم کریں'),
                  emoji: '✏️',
                  start: ThemeManager.palette.navy,
                  end: ThemeManager.palette.navyLight,
                  onTap: onEdit,
                  padding: const EdgeInsets.symmetric(vertical: 12),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: GradientButton(
                  label: Loc.t('Delete', 'حذف کریں'),
                  emoji: '🗑️',
                  start: ThemeManager.palette.red,
                  end: ThemeManager.palette.redDark,
                  onTap: onDelete,
                  padding: const EdgeInsets.symmetric(vertical: 12),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _priceChip(String emoji, String label, double value, Color accent) {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(color: ThemeManager.palette.fieldFill, borderRadius: BorderRadius.circular(12), border: Border.all(color: ThemeManager.palette.border)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('$emoji $label', style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.bold, color: ThemeManager.palette.textMuted)),
          const SizedBox(height: 3),
          Text(value.toStringAsFixed(2), style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: accent)),
        ],
      ),
    );
  }

  String _trimNum(double v) => v == v.truncateToDouble() ? v.toInt().toString() : v.toString();
}
