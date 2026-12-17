part of 'purchase_screen.dart';

// Hanna AI (ai_assistant_screen.dart) ki tayyar purchase. Har item asli raaste se: _onProductPicked (pichli
// khareed ka rate) -> unit -> bola gaya rate -> qty -> _addLine. Save admin khud karta hai.
extension _PurchaseAi on _PurchaseScreenState {
  Future<void> _applyAiItems() async {
    final items = widget.aiItems;
    if (items == null || items.isEmpty || _isEdit) return;
    final supplier = widget.initialSupplier?.trim() ?? '';

    // Kisi aur supplier ka adhoora bill khula ho to us mein na milao.
    final current = _supplierCtrl.text.trim();
    if (_lines.isNotEmpty && current.toLowerCase() != supplier.toLowerCase()) {
      _toast(Loc.t('An unsaved purchase for "$current" is open — save it first, then try Hanna AI again',
          '"$current" کی ادھوری خریداری کھلی ہے — پہلے اسے سیو کریں، پھر حنا AI دوبارہ'));
      return;
    }
    if (supplier.isNotEmpty) {
      _set(() => _supplierCtrl.text = supplier);
      _refreshSupplierBalance(supplier);
    }

    var added = 0;
    for (final it in items) {
      if (!mounted) return;
      final p = _products.where((x) => x.barcode == it.product.barcode).firstOrNull;
      if (p == null) continue;
      await _onProductPicked(p);
      if (!mounted) return;
      final unit = it.unit;
      if (unit != null && unit != _selectedUnit) _onUnitChanged(unit);
      final rate = it.rate;
      if (rate != null && rate > 0) {
        _rateCtrl.text = rateText(rate);
        _onRateChanged(_rateCtrl.text);
      }
      _qtyCtrl.text = qtyText(it.qty);
      final before = _lines.length;
      await _addLine();
      if (_lines.length > before) added++;
    }
    if (!mounted) return;
    if (added > 0) {
      _toast(Loc.t('$added item(s) added by Hanna AI — check and save', 'حنا AI سے $added آئٹم شامل — چیک کر کے سیو کریں'));
    }
  }
}
