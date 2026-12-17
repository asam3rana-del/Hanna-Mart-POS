part of 'sale_screen.dart';

// Hanna AI (ai_assistant_screen.dart) se aaya tayyar bill. Har item wahi raasta leta hai jo dukandar ke haath
// se hota hai (_onProductPicked -> unit -> customer ka rate -> qty -> _addLine), is liye rate, stock warning,
// loss warning aur customer ka apna rate sab pehle jaisa. Save dukandar khud karta hai.
extension _SaleAi on _SaleScreenState {
  Future<void> _applyAiItems() async {
    final items = widget.aiItems;
    if (items == null || items.isEmpty || _isEdit) return;

    // Pichla adhoora bill (draft) ho to usay Hold kar do — AI ke items us mein na milein.
    if (_lines.isNotEmpty) {
      await _holdBill();
      if (!mounted) return;
      _toast(Loc.t('Previous unsaved bill moved to Hold (get it back from Recall)',
          'پچھلا ادھورا بل ہولڈ میں چلا گیا (ریکال سے واپس لیں)'));
    }

    final c = widget.initialCustomer?.trim() ?? '';
    _set(() => _customerCtrl.text = c);
    if (c.isNotEmpty) _applyCustomerRateType();
    final mode = widget.aiRateMode;
    if (mode != null) _onSaleTypeChanged(mode == RateMode.shopkeeper ? 2 : (mode == RateMode.wholesale ? 1 : 0));

    var added = 0;
    for (final it in items) {
      if (!mounted) return;
      final p = _products.where((x) => x.barcode == it.product.barcode).firstOrNull;
      if (p == null) continue;
      _editingIndex = null;
      if (_qtyIsAmountMode) _set(() => _qtyIsAmountMode = false);
      _onProductPicked(p);
      final unit = it.unit;
      if (unit != null && unit != _selectedUnit) {
        _set(() {
          _selectedUnit = unit;
          _refillAutoPrice();
        });
      }
      await _suggestCustomerRate();
      if (!mounted) return;
      final rate = it.rate;
      if (rate != null && rate > 0) _priceCtrl.text = formatAmount(rate);
      _qtyCtrl.text = formatQty(it.qty);
      final before = _lines.length;
      _addLine();
      if (_lines.length > before) added++;
    }
    if (!mounted) return;
    if (added > 0) {
      _toast(Loc.t('$added item(s) added by Hanna AI — check and save', 'حنا AI سے $added آئٹم شامل — چیک کر کے سیو کریں'));
    }
  }
}
