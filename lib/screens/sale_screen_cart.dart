part of 'sale_screen.dart';

// _SaleScreenState ka hissa — sale_screen.dart se alag kiya (sirf jagah badli, code wahi; setState => _set).

extension _SaleCart on _SaleScreenState {
  Product? _findProductByName(String name) {
    final t = name.trim().toLowerCase();
    if (t.isEmpty) return null;
    for (final p in _products) {
      if (p.name.toLowerCase() == t) return p;
    }
    return null;
  }

  // ------------------------------------------------------------ item entry

  /// Camera / scanner se code aaya: product mile to chun lo (Qty par focus), na mile to batao.
  void _onScanned(String code) {
    final hit = _resolveScan(code);
    // Mart: tez scan ON (ya kanda ka barcode) => item seedha bill mein, cursor wapas item par (agla scan).
    if (hit != null && !_isEdit && (_martCfg.quickScanAdd || hit.weight != null || hit.amount != null)) {
      _addScanned(hit.product, weight: hit.weight, amount: hit.amount);
      return;
    }
    final p = hit?.product;
    if (p == null) {
      if (_toastUnknownPlu(code)) return;
      _toast(Loc.t('No item with barcode $code — add it in the item\'s Search Tag (Items > edit > Scan).',
          'بارکوڈ $code والا آئٹم نہیں ملا — آئٹم کے سرچ ٹیگ میں ڈالیں (آئٹمز > ایڈٹ > اسکین)۔'));
      return;
    }
    _onProductPicked(p);
    _focus(_qtyFocus);
  }

  /// Add Item ka "Scan" button: lagatar scan — har barcode par item 1 qty (default unit, auto rate) bill mein.
  /// Camera dobara khulta hai; wapas (back) dabane par band. Rate na ho / stock kam ho to wahin ruk jata hai.
  Future<void> _scanAndAdd() async {
    var added = 0;
    while (true) {
      // Pichla camera band hone ki animation poori ho le, phir naya kholo (foran push = screen atak sakti hai).
      if (added > 0) await Future<void>.delayed(const Duration(milliseconds: 350));
      if (!mounted) break;
      final code = await BarcodeScan.scan(context);
      if (code == null || code.trim().isEmpty || !mounted) break;
      final hit = _resolveScan(code.trim());
      if (hit == null) {
        if (!_toastUnknownPlu(code.trim())) _onScanned(code.trim()); // "item nahi mila" wala paigham
        break;
      }
      // Aam item 1 qty (wahi line ho to +1), kanda wala apne wazan se — Mart (sale_screen_mart.dart).
      if (!await _addScanned(hit.product, weight: hit.weight, amount: hit.amount)) break;
      if (!mounted) return;
      added++;
    }
    if (added > 0 && mounted) {
      _toast(Loc.t('$added item(s) added by scan', '$added آئٹم اسکین سے بل میں شامل'));
    }
  }

  /// Mic: "cheeni do kilo" => product chuno (kai milte julte hon to ek tap), miqdaar bharo. Line khud add NAHI —
  /// rate / qty dekh kar Add (ghalat item bill mein na jaye).
  Future<void> _onVoice(List<String> heard) async {
    // Phone ke sab andaaze product list se milao (pehla andaaza aksar ghalat hota hai, doosra sahi).
    final (ranked, q, qty) = rankHeard<Product>(heard, _products, (p) => p.name, extra: (p) => p.searchTag);
    if (ranked.isEmpty) {
      _set(() => _itemCtrl.text = q);
      _toast(Loc.t('No item like "$q" — type or speak again', '"$q" جیسا آئٹم نہیں ملا — لکھیں یا دوبارہ بولیں'));
      _focus(_itemFocus);
      return;
    }
    final p = await VoiceInput.pickMatch<Product>(context, q, ranked, (x) => x.name);
    if (p == null || !mounted) return;
    _onProductPicked(p);
    if (qty != null && !_qtyIsAmountMode) _qtyCtrl.text = formatQty(qty);
  }

  void _onProductPicked(Product p) {
    _set(() {
      _pickedProduct = p;
      _itemCtrl.text = p.name;
      // Manual default-unit override wins; otherwise the Auto rule
      // (1-tier: only unit, 3-tier: 2nd unit, 2-tier: 2nd unit except Beverages).
      _selectedUnit = defaultUnitFor(p);
      _lastMainPrice = 0.0;
      _customerRateName = null;
      _customerRateSkipNote = null;
      _lastBuyCost = null;
      _refillAutoPrice();
    });
    _loadLastBuyCost(p);
    // A regular customer's own usual rate replaces the standard one.
    _suggestCustomerRate();
    _focus(_qtyFocus);
    _revealItemEntry(); // item chunte hi unit / qty / rate wala card upar nazar aaye
  }

  /// Loss warning average cost ki jagah aakhri purchase rate se (Rate Search ki "Last Cost" jaisa).
  Future<void> _loadLastBuyCost(Product p) async {
    try {
      final last = await ItemRateRepository.instance.lastPurchaseFor(p.barcode);
      if (!mounted || _pickedProduct?.barcode != p.barcode) return;
      final cost = last == null
          ? null
          : p.toPrimaryUnitRate(last.unitCost, last.unit.trim().isEmpty ? p.unit : last.unit);
      _set(() => _lastBuyCost = cost);
    } catch (e) {
      ErrorLog.note('sale lastBuyCost', e);
    }
  }

  void _refillAutoPrice() {
    final p = _pickedProduct;
    if (p == null) return;
    final basePrice = basePriceFor(p, _rateMode);
    final unit = _selectedUnit.isEmpty ? p.unit : _selectedUnit;
    final base = _lastMainPrice > 0 ? _lastMainPrice : basePrice;
    final price = p.fromPrimaryUnitRate(base, unit);
    _priceCtrl.text = price > 0 ? formatAmount(price) : '';
  }

  /// Retail sale mein jab miqdar item ki bulkMinQty tak pohnche to rate khud bulkPrice par aa jaye
  /// (aur kam hone par wapas retail). Cashier ka apna likha rate ya customer ka rate kabhi nahi chhera jata.
  void _applyBulkRate() {
    final p = _pickedProduct;
    if (p == null || _qtyIsAmountMode) return;
    // Shopkeeper rate pehle hi sab se kam hai: us par bulk rate nahi lagta.
    if (_isShopkeeper) return;
    // Retail ka apna bulk rate, wholesale ka apna (alag fields): dono mode mein miqdar par rate khud badle.
    final bulkPrice = _isWholesale ? p.wholesaleBulkPrice : p.bulkPrice;
    final bulkMin = _isWholesale ? p.wholesaleBulkMinQty : p.bulkMinQty;
    final normalPrice = _isWholesale ? p.wholesalePrice : p.salePrice;
    if (bulkPrice <= 0 || bulkMin <= 0) return;
    if (_lastMainPrice > 0 || _customerRateName != null) return;
    final unit = _selectedUnit.isEmpty ? p.unit : _selectedUnit;
    final qty = double.tryParse(_qtyCtrl.text.trim()) ?? 0.0;
    final factor = p.smallestUnitFactor();
    final mainQty = factor > 0 ? p.toSmallestUnits(qty, unit) / factor : qty;
    final base = mainQty >= bulkMin ? bulkPrice : normalPrice;
    final price = p.fromPrimaryUnitRate(base, unit);
    final text = price > 0 ? formatAmount(price) : '';
    if (_priceCtrl.text != text) _priceCtrl.text = text;
  }

  void _onPriceChanged(String v) {
    final p = _pickedProduct;
    if (p != null) {
      final unit = _selectedUnit.isEmpty ? p.unit : _selectedUnit;
      _lastMainPrice = p.toPrimaryUnitRate(double.tryParse(v.trim()) ?? 0.0, unit);
    }
    // The shopkeeper typed their own number: it wins over the suggestion.
    _set(() {
      _customerRateName = null;
      _customerRateSkipNote = null;
    });
  }

  /// If [customer] has bought the picked item before, use THEIR last rate
  /// instead of the standard retail/wholesale one so a deliberately
  /// custom-priced regular doesn't need it re-typed every bill. Silent when
  /// there is no match, or when the cashier already typed their own rate.
  /// Mirrors `suggestCustomerRate()`.
  Future<void> _suggestCustomerRate() async {
    final product = _pickedProduct;
    if (product == null) return;
    final name = _customerCtrl.text.trim();
    if (name.isEmpty) return;
    Customer? customer;
    for (final c in _customers) {
      if (c.name.toLowerCase() == name.toLowerCase()) {
        customer = c;
        break;
      }
    }
    final customerId = customer?.id;
    if (customer == null || customerId == null) return;
    final customerDisplayName = customer.name;
    // Their own typed rate (not one we applied) must never be overwritten.
    if (_lastMainPrice > 0 && _customerRateName == null) return;

    final priceBefore = _priceCtrl.text;
    final barcodeAtLookup = product.barcode;
    final last = await SaleRepository.instance.lastRateForCustomerItem(customerId, barcodeAtLookup);
    if (last == null || !mounted) return;
    // Bail if the item or the price changed while we were querying.
    if (_pickedProduct?.barcode != barcodeAtLookup) return;
    if (_priceCtrl.text != priceBefore) return;

    final unit = _selectedUnit.isEmpty ? product.unit : _selectedUnit;
    final outcome = evaluateCustomerRate(product,
        lastUnitPrice: last.unitPrice, lastUnit: last.unit, chosenUnit: unit, lastSoldAt: last.soldAt);
    final suggestion = outcome.suggestion;
    if (suggestion == null) {
      // Purana rate nahi lagana: item ka apna (naya) rate rehta hai, bas wajah dikha do.
      final note = switch (outcome.skip) {
        CustomerRateSkip.rateChanged => Loc.t(
            "Item's rate changed — new rate applied (not $customerDisplayName's old rate)",
            'آئٹم کا ریٹ بدل گیا ہے — نیا ریٹ لگا دیا گیا ($customerDisplayName کا پرانا ریٹ نہیں)'),
        CustomerRateSkip.belowCost => Loc.t(
            "$customerDisplayName's old rate is now below cost — new rate applied",
            '$customerDisplayName کا پرانا ریٹ اب لاگت سے کم ہے — نیا ریٹ لگا دیا گیا'),
        CustomerRateSkip.none => null,
      };
      if (note != null) _set(() => _customerRateSkipNote = note);
      return;
    }
    _set(() {
      _customerRateSkipNote = null;
      _lastMainPrice = suggestion.primaryRate;
      _priceCtrl.text = formatAmount(suggestion.priceInChosenUnit);
      _customerRateName = customerDisplayName;
    });
  }

  /// Customer ka rate-type tag ('' = kuch nahi) ho to bill ka rate khud usi par aa jaye (quantity se bila-wasta).
  /// true = customer ka type set tha aur laga diya gaya (to Sale Type poochne ki zaroorat nahi).
  bool _applyCustomerRateType() {
    final name = _customerCtrl.text.trim().toLowerCase();
    if (name.isEmpty) return false;
    for (final c in _customers) {
      if (c.name.toLowerCase() == name) {
        if (c.rateType.isEmpty) return false;
        final mode = rateModeFromString(c.rateType);
        _onSaleTypeChanged(mode == RateMode.shopkeeper ? 2 : (mode == RateMode.wholesale ? 1 : 0));
        return true;
      }
    }
    return false;
  }

  /// Customer chunne ke baad: type set hai to Sale Type dropdown nahi khulta, seedha Item Name par;
  /// set nahi (ya walk-in) to purani tarah dropdown khulta hai.
  /// Customer ke pichle bills wale "kis ke liye" naam (chips mein mehfooz naam ke saath).
  Future<void> _loadForWhomNames() async {
    final c = _customerCtrl.text.trim();
    try {
      final names = await ForWhomRepository.instance.namesFor(c);
      if (!mounted || _customerCtrl.text.trim() != c) return;
      _set(() => _forWhomNames = names);
    } catch (_) {}
  }

  void _afterCustomerChosen() {
    unawaited(_loadForWhomNames());
    if (_applyCustomerRateType()) {
      FocusManager.instance.primaryFocus?.unfocus();
      _focus(_itemFocus);
    } else {
      _goToSaleTypeFromCustomer();
    }
  }

  void _onSaleTypeChanged(int index) {
    final wholesale = index == 1;
    final shopkeeper = index == 2;
    if (wholesale == _isWholesale && shopkeeper == _isShopkeeper) return;
    _set(() {
      _isWholesale = wholesale;
      _isShopkeeper = shopkeeper;
      _lastMainPrice = 0.0;
      _customerRateName = null;
      _customerRateSkipNote = null;
      _refillAutoPrice();
      _applyBulkRate();
      // Lines already in the cart are re-rated too (cost untouched).
      final result = repriceLinesForSaleType(_lines, _products, isWholesale: wholesale, isShopkeeper: shopkeeper);
      if (result.changed) {
        _lines
          ..clear()
          ..addAll(result.lines);
      }
    });
    _suggestCustomerRate();
  }

  void _toggleAmountMode() {
    _set(() {
      _qtyIsAmountMode = !_qtyIsAmountMode;
      _qtyCtrl.clear();
    });
  }

  void _addLine() {
    final name = _itemCtrl.text.trim();
    final product = _findProductByName(name);
    final price = double.tryParse(_priceCtrl.text.trim()) ?? 0.0;
    var qty = double.tryParse(_qtyCtrl.text.trim()) ?? 0.0;

    // Rs mode: the box holds a rupee amount — turn it into a quantity first
    // so nothing below needs to know which mode was used.
    if (_qtyIsAmountMode) {
      if (price <= 0) {
        _toast('Pehle Rate likhein, phir Rs se qty nikalegi');
        return;
      }
      final amount = double.tryParse(_qtyCtrl.text.trim()) ?? 0.0;
      final computed = qtyFromAmount(amount, price);
      if (computed == null) {
        _toast('Rs amount theek se likhen');
        return;
      }
      qty = computed;
    }

    if (product == null) {
      _toast('Ye item product list mein nahi hai');
      return;
    }
    if (qty <= 0) {
      _toast('Quantity theek se likhen');
      return;
    }

    final samePicked = _pickedProduct?.barcode == product.barcode;
    final unit = (samePicked && _selectedUnit.isNotEmpty) ? _selectedUnit : defaultUnitFor(product);
    final neededSmallest = product.toSmallestUnits(qty, unit);

    if (!product.isValidSmallestQty(neededSmallest)) {
      _toast('Qty (${formatQty(qty)} $unit) whole ${product.smallestUnitName()} mein convert nahi hoti');
      return;
    }

    // While correcting a line, that line's own qty must not count against
    // itself, or raising the qty would be wrongly rejected as "stock kam hai".
    final editIndex = _editingIndex;
    var alreadyInCartSmallest = 0.0;
    for (var i = 0; i < _lines.length; i++) {
      final l = _lines[i];
      if (l.barcode == product.barcode && i != editIndex) {
        alreadyInCartSmallest += product.toSmallestUnits(l.qty, l.unit);
      }
    }
    // Editing a SAVED bill: its own original qty is already out of `stock`.
    final availableForThisAdd =
        product.stock + (_originalSmallestByBarcode[product.barcode] ?? 0.0) - alreadyInCartSmallest;

    if (availableForThisAdd < neededSmallest) {
      final left = formatQty(availableForThisAdd < 0 ? 0 : availableForThisAdd);
      if (!StockPolicy.allowShortStock) {
        _toast('Stock kam hai — "${product.name}" mein sirf $left ${product.smallestUnitName()} bacha hai');
        return;
      }
      // Setting ON: item add ho jata hai, sirf warning.
      _toast('Stock kam hai — "${product.name}" mein sirf $left ${product.smallestUnitName()} bacha hai (sale phir bhi hogi, stock minus mein jayega)');
    }

    final factor = product.smallestUnitFactor();
    final costPerSmallest = costPerSmallestOf(product.cost, factor);
    final costForThisLine = costPerSmallest * neededSmallest;

    final newLine = SaleLine(
      itemName: product.name,
      barcode: product.barcode,
      qty: qty,
      unit: unit,
      unitPrice: price,
      cost: costForThisLine,
      amount: qty * price,
      // Unit ladder snapshot so a held bill can be recalled later.
      mainUnit: product.unit,
      secondaryUnit: product.secondaryUnit,
      secondaryUnitQty: product.secondaryUnitQty,
      tertiaryUnit: product.tertiaryUnit,
      tertiaryUnitQty: product.tertiaryUnitQty,
    );

    _set(() {
      // Correcting a line updates it in place instead of adding a duplicate.
      if (editIndex != null && editIndex >= 0 && editIndex < _lines.length) {
        _lines[editIndex] = newLine;
      } else {
        _lines.add(newLine);
      }
      _editingIndex = null;
      _clearItemEntry();
    });
    _focus(_itemFocus);
    _revealItemEntry(); // line add hone ke baad bhi screen upar, entry card nazar aaye
  }

  /// Add to Bill ki Enter wali raah: line add karo; na ho paye to wahin focus rakho.
  void _submitItemEntry() {
    _addLine();
    if (_itemCtrl.text.trim().isNotEmpty) {
      _focus(_qtyCtrl.text.trim().isEmpty ? _qtyFocus : _priceFocus);
    }
  }

  /// Quantity ke baad OK: rate pehle se auto-bhara ho (ya customer ka rate) to seedha bill mein add —
  /// rate par ruke baghair (time bachta hai). Rate khali ho to rate par jao. Rate badalna ho to rate box par tap karen.
  void _onQtySubmitted() {
    final qty = double.tryParse(_qtyCtrl.text.trim()) ?? 0.0;
    final price = double.tryParse(_priceCtrl.text.trim()) ?? 0.0;
    if (_pickedProduct == null && _itemCtrl.text.trim().isEmpty) {
      // Line abhi add ho chuki (tez doosra OK): item box par rahen, price par na jayen.
      _focus(_itemFocus);
      return;
    }
    if (_pickedProduct != null && qty > 0 && price > 0) {
      _submitItemEntry();
    } else {
      _focus(_priceFocus);
    }
  }

  void _clearItemEntry() {
    _itemCtrl.clear();
    _qtyCtrl.clear();
    _priceCtrl.clear();
    _pickedProduct = null;
    _selectedUnit = '';
    _lastMainPrice = 0.0;
    _qtyIsAmountMode = false;
    _customerRateName = null;
    _customerRateSkipNote = null;
  }

  /// Loads a billed line back into the entry fields so a mistake can be
  /// corrected instead of deleting and retyping the line. Mirrors `editLine()`.
  void _editLine(int index) {
    if (index < 0 || index >= _lines.length) return;
    final line = _lines[index];
    Product? product;
    for (final p in _products) {
      if (p.barcode == line.barcode) {
        product = p;
        break;
      }
    }
    if (product == null) {
      for (final p in _products) {
        if (p.name.toLowerCase() == line.itemName.toLowerCase()) {
          product = p;
          break;
        }
      }
    }
    final Product? prod = product; // final copy: stays promotable in the closure
    _set(() {
      _editingIndex = index;
      _pickedProduct = prod; // null if the product was renamed/removed
      _itemCtrl.text = prod?.name ?? line.itemName;
      final choices = prod != null ? saleUnitChoices(prod) : <String>[line.unit];
      _selectedUnit = choices.contains(line.unit) ? line.unit : choices.first;
      _qtyCtrl.text = formatQty(line.qty);
      _qtyIsAmountMode = false;
      _customerRateName = null;
      _customerRateSkipNote = null;
      _priceCtrl.text = line.unitPrice == line.unitPrice.truncateToDouble()
          ? line.unitPrice.toInt().toString()
          : line.unitPrice.toString();
      // So switching the unit re-converts THIS line's own rate.
      _lastMainPrice = prod != null ? prod.toPrimaryUnitRate(line.unitPrice, _selectedUnit) : 0.0;
    });
    if (_scrollCtrl.hasClients) {
      _scrollCtrl.animateTo(0, duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
    }
    _focus(_qtyFocus);
  }

  void _cancelLineEdit() {
    _set(() {
      _editingIndex = null;
      _clearItemEntry();
    });
  }

  void _removeLine(int index) {
    _set(() {
      // Keep an in-progress edit pointed at the right line.
      final editing = _editingIndex;
      if (editing != null) {
        if (editing == index) {
          _editingIndex = null;
          _clearItemEntry();
        } else if (editing > index) {
          _editingIndex = editing - 1;
        }
      }
      _lines.removeAt(index);
    });
  }

  void _clearAll() {
    _loadPartyRows(); // bill ke baad customers ka baqaya taza
    _set(() {
      _lines.clear();
      _customerCtrl.clear();
      _forWhomCtrl.clear();
      _forWhomNames = const [];
      _discountCtrl.clear();
      _paidCtrl.clear();
      _dueDateMillis = 0;
      _splitPayments = [];
      _paymentMethod = 'Cash';
      _saleDate = DateTime.now();
      _isWholesale = false;
      _isShopkeeper = false;
      _editingIndex = null;
      _fromEstimateId = null;
      _fromOrderId = null;
      _loyaltyPoints = 0;
      _loyaltyBal = null;
      _loyaltyCustId = null;
      _clearItemEntry();
    });
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _saleDate,
      firstDate: DateTime(2020),
      lastDate: DateTime(2100),
    );
    if (picked != null) _set(() => _saleDate = picked);
  }
}
