part of 'purchase_screen.dart';

// _PurchaseScreenState ka hissa — purchase_screen.dart se alag kiya (sirf jagah badli, code wahi; setState => _set).
extension _PurchaseDialogs on _PurchaseScreenState {
  /// Mic: "cheeni das kilo" => product chuno (kai hon to ek tap), miqdaar bharo; rate pichli khareedari se.
  Future<void> _onVoice(List<String> heard) async {
    // Phone ke sab andaaze product list se milao (pehla andaaza aksar ghalat hota hai, doosra sahi).
    final (ranked, q, qty) = rankHeard<Product>(heard, _products, (p) => p.name, extra: (p) => p.searchTag);
    if (ranked.isEmpty) {
      _set(() => _itemCtrl.text = q);
      _toast(Loc.t('No item like "$q" — type it (new item) or speak again',
          '"$q" جیسا آئٹم نہیں ملا — لکھیں (نیا آئٹم) یا دوبارہ بولیں'));
      return;
    }
    final p = await VoiceInput.pickMatch<Product>(context, q, ranked, (x) => x.name);
    if (p == null || !mounted) return;
    await _onProductPicked(p);
    if (qty != null && mounted) _set(() => _qtyCtrl.text = qtyText(qty));
  }

  // ------------------------------------------------------------ new product

  /// Kotlin openAddProductDialog(): purchase ke beech mein naya product (naam, unit, retail, wholesale).
  /// Cost isi purchase se banti hai; stock isi bill ke save par lagta hai.
  Future<void> _promptAddProduct(String prefillName) async {
    final nameCtrl = TextEditingController(text: prefillName);
    final tagCtrl = TextEditingController();
    final categoryCtrl = TextEditingController(text: 'General');
    final retailCtrl = TextEditingController(text: _retailCtrl.text);
    final wholesaleCtrl = TextEditingController(text: _wholesaleCtrl.text);
    final shopkeeperCtrl = TextEditingController(text: _shopkeeperCtrl.text);
    final unitNames = <String>{};
    try {
      final units = await UnitRepository.instance.listAll();
      for (final u in units) {
        if (u.name.trim().isNotEmpty) unitNames.add(u.name.trim());
      }
    } catch (_) {}
    if (unitNames.isEmpty) unitNames.add('pcs');
    final categoryNames = <String>['General'];
    try {
      final cats = await CategoryRepository.instance.listAll();
      for (final c in cats) {
        final n = c.name.trim();
        if (n.isNotEmpty && !categoryNames.any((e) => e.toLowerCase() == n.toLowerCase())) categoryNames.add(n);
      }
    } catch (_) {}
    var unit = unitNames.contains(_selectedUnit) ? _selectedUnit : unitNames.first;
    var secondaryUnit = 'None';
    var secondaryQty = 0.0;
    var tertiaryUnit = 'None';
    var tertiaryQty = 0.0;
    var saleDefaultIdx = -1;
    var quickSaleDefaultIdx = -1;
    if (!mounted) return;

    List<String> tiers() => <String>[
          unit,
          if (secondaryUnit != 'None') secondaryUnit,
          if (secondaryUnit != 'None' && tertiaryUnit != 'None') tertiaryUnit,
        ];

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text(Loc.t('Add New Product', 'نیا پروڈکٹ شامل کریں')),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(controller: nameCtrl, decoration: InputDecoration(labelText: Loc.t('Product name', 'پروڈکٹ کا نام'))),
                const SizedBox(height: 12),
                TextField(
                  controller: tagCtrl,
                  decoration: InputDecoration(
                    labelText: Loc.t('English tag (optional)', 'انگلش ٹیگ (اختیاری)'),
                    hintText: 'e.g. Aloo Bukhara',
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: categoryCtrl,
                  textCapitalization: TextCapitalization.words,
                  decoration: InputDecoration(
                    labelText: Loc.t('Category', 'کیٹیگری'),
                    hintText: Loc.t('Type new or pick — new is added automatically', 'نئی لکھیں یا چنیں — نئی خود شامل ہو جائے گی'),
                    suffixIcon: PopupMenuButton<String>(
                      icon: const Icon(Icons.arrow_drop_down),
                      tooltip: Loc.t('Pick category', 'کیٹیگری چنیں'),
                      onSelected: (v) => setD(() => categoryCtrl.text = v),
                      itemBuilder: (_) => [
                        for (final c in categoryNames) PopupMenuItem(value: c, child: Text(c)),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  value: unit,
                  decoration: InputDecoration(labelText: Loc.t('Unit', 'یونٹ')),
                  items: [for (final u in unitNames) DropdownMenuItem(value: u, child: Text(u))],
                  onChanged: (v) => setD(() {
                    unit = v ?? unit;
                    saleDefaultIdx = -1;
                    quickSaleDefaultIdx = -1;
                    secondaryUnit = 'None';
                    secondaryQty = 0.0;
                    tertiaryUnit = 'None';
                    tertiaryQty = 0.0;
                  }),
                ),
                const SizedBox(height: 8),
                InkWell(
                  borderRadius: BorderRadius.circular(10),
                  onTap: () async {
                    final res = await showUnitDialog(
                      ctx,
                      knownUnits: unitNames.toList(),
                      initialPrimary: unit,
                      initialSecondary: secondaryUnit,
                      initialSecondaryQty: secondaryQty,
                      initialTertiary: tertiaryUnit,
                      initialTertiaryQty: tertiaryQty,
                      initialDefaultUnitIndex: saleDefaultIdx,
                      initialQuickSaleDefaultUnitIndex: quickSaleDefaultIdx,
                    );
                    if (res == null) return;
                    setD(() {
                      unitNames.add(res.primaryUnit);
                      if (res.secondaryUnit != 'None') unitNames.add(res.secondaryUnit);
                      if (res.tertiaryUnit != 'None') unitNames.add(res.tertiaryUnit);
                      unit = res.primaryUnit;
                      secondaryUnit = res.secondaryUnit;
                      secondaryQty = res.secondaryQty;
                      tertiaryUnit = res.tertiaryUnit;
                      tertiaryQty = res.tertiaryQty;
                      saleDefaultIdx = res.defaultUnitIndex;
                      quickSaleDefaultIdx = res.quickSaleDefaultUnitIndex;
                    });
                  },
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Text(
                      Loc.t('✚  Add more units (dozen, carton…)', '✚  مزید یونٹس (درجن، کارٹن…)'),
                      style: TextStyle(color: ThemeManager.palette.teal, fontSize: 12.5, fontWeight: FontWeight.bold),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                DropdownButtonFormField<int>(
                  key: ValueKey('sale_$saleDefaultIdx${tiers().length}'),
                  value: saleDefaultIdx < tiers().length ? saleDefaultIdx : -1,
                  decoration: InputDecoration(labelText: Loc.t('Default unit — Sale', 'ڈیفالٹ یونٹ — سیل')),
                  items: [
                    DropdownMenuItem(value: -1, child: Text(Loc.t('Auto', 'آٹو'))),
                    for (var i = 0; i < tiers().length; i++) DropdownMenuItem(value: i, child: Text(tiers()[i])),
                  ],
                  onChanged: (v) => setD(() => saleDefaultIdx = v ?? -1),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<int>(
                  key: ValueKey('qs_$quickSaleDefaultIdx${tiers().length}'),
                  value: quickSaleDefaultIdx < tiers().length ? quickSaleDefaultIdx : -1,
                  decoration: InputDecoration(labelText: Loc.t('Default unit — Quick Sale', 'ڈیفالٹ یونٹ — کوئیک سیل')),
                  items: [
                    DropdownMenuItem(value: -1, child: Text(Loc.t('Auto', 'آٹو'))),
                    for (var i = 0; i < tiers().length; i++) DropdownMenuItem(value: i, child: Text(tiers()[i])),
                  ],
                  onChanged: (v) => setD(() => quickSaleDefaultIdx = v ?? -1),
                ),
                const SizedBox(height: 12),
                const SizedBox(height: 4),
                TextField(
                  controller: retailCtrl,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(labelText: Loc.t('Retail rate (optional)', 'ریٹیل ریٹ (اختیاری)')),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: wholesaleCtrl,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(labelText: Loc.t('Wholesale rate (optional)', 'ہول سیل ریٹ (اختیاری)')),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: shopkeeperCtrl,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(labelText: Loc.t('Shopkeeper rate (optional)', 'دکاندار ریٹ (اختیاری)')),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(Loc.t('Cancel', 'منسوخ کریں'))),
            FilledButton(
              onPressed: () {
                if (nameCtrl.text.trim().isEmpty) {
                  _toast('Product name is required');
                  return;
                }
                Navigator.pop(ctx, true);
              },
              child: Text(Loc.t('Save', 'محفوظ کریں')),
            ),
          ],
        ),
      ),
    );

    final name = nameCtrl.text.trim();
    final tag = tagCtrl.text.trim();
    var category = categoryCtrl.text.trim();
    categoryCtrl.dispose();
    final retail = double.tryParse(retailCtrl.text.trim()) ?? 0.0;
    final wholesale = double.tryParse(wholesaleCtrl.text.trim()) ?? 0.0;
    final shopkeeper = double.tryParse(shopkeeperCtrl.text.trim()) ?? 0.0;
    nameCtrl.dispose();
    tagCtrl.dispose();
    retailCtrl.dispose();
    wholesaleCtrl.dispose();
    shopkeeperCtrl.dispose();
    if (ok != true || !mounted) return;

    final existing = _productByName(name);
    if (existing != null) {
      _toast(Loc.t('A product with this name already exists — picked it', 'اس نام کا پروڈکٹ پہلے سے ہے — وہی چن لیا'));
      await _onProductPicked(existing);
      return;
    }
    // Category maujood nahi to khud add karo.
    if (category.isEmpty) category = 'General';
    final sameCat = categoryNames.where((e) => e.toLowerCase() == category.toLowerCase());
    if (sameCat.isNotEmpty) {
      category = sameCat.first;
    } else {
      try {
        await CategoryRepository.instance.insert(models.Category(category));
      } catch (_) {}
    }
    // Nayi units (dialog mein likhi hui) units table mein bhi save karo.
    try {
      final known = (await UnitRepository.instance.listAll()).map((e) => e.name.toLowerCase()).toSet();
      for (final u in [unit, secondaryUnit, tertiaryUnit]) {
        if (u != 'None' && u.trim().isNotEmpty && !known.contains(u.toLowerCase())) {
          await UnitRepository.instance.insert(models.UnitType(u));
          known.add(u.toLowerCase());
        }
      }
    } catch (_) {}
    final hasSecondary = secondaryUnit != 'None' && secondaryQty > 0;
    final hasTertiary = hasSecondary && tertiaryUnit != 'None' && tertiaryQty > 0;
    final product = Product(
      barcode: 'P${DateTime.now().millisecondsSinceEpoch}',
      name: name,
      category: category,
      unit: unit,
      secondaryUnit: hasSecondary ? secondaryUnit : '',
      secondaryUnitQty: hasSecondary ? secondaryQty : 0.0,
      tertiaryUnit: hasTertiary ? tertiaryUnit : '',
      tertiaryUnitQty: hasTertiary ? tertiaryQty : 0.0,
      salePrice: retail,
      wholesalePrice: wholesale,
      shopkeeperPrice: shopkeeper,
      searchTag: tag,
      defaultUnitIndex: saleDefaultIdx,
      quickSaleDefaultUnitIndex: quickSaleDefaultIdx,
      updatedAt: DateTime.now().millisecondsSinceEpoch,
      dirty: true,
    );
    await ProductRepository.instance.upsert(product, isNew: true);
    if (!mounted) return;
    _toast(Loc.t('Product added', 'پروڈکٹ شامل ہو گیا'));
    // Rate jo user pehle likh chuka tha, wahi rakho — sirf product/unit/rates set karo.
    final typedRate = double.tryParse(_rateCtrl.text.trim()) ?? 0.0;
    _set(() {
      _pickedProduct = product;
      _itemCtrl.text = product.name;
      _selectedUnit = product.unit;
      _mainRate = typedRate;
      _mainRetail = retail;
      _mainWholesale = wholesale;
      _mainShopkeeper = shopkeeper;
    });
    _fillRateText();
    _fillRetailWholesaleText();
  }

  // -------------------------------------------------------------- Split payment

  void _applySplitPayments(List<PayEntry> entries) {
    _set(() {
      _splitPayments = entries;
      _paidCtrl.text = plainAmount(effectivePaidInput(entries, 0.0));
    });
    _saveDraftSoon();
  }

  void _clearSplitPayments() => _set(() => _splitPayments = []);

  /// Rs 300 Cash + Rs 200 Bank ek bill par. Mirrors openSplitPaymentDialog().
  Future<void> _openSplitPaymentDialog() async {
    const methods = ['Cash', 'Bank'];
    final amountCtrls = <TextEditingController>[];
    final rowMethods = <String>[];
    void addRow(String method, double amount) {
      amountCtrls.add(TextEditingController(text: amount > 0 ? plainAmount(amount) : ''));
      rowMethods.add(method);
    }

    final hadSplit = _splitPayments.isNotEmpty;
    if (hadSplit) {
      for (final p in _splitPayments) {
        addRow(p.method, p.amount);
      }
    } else {
      addRow('Cash', 0);
      addRow('Bank', 0);
    }
    final billTotal = _grandTotal;

    final result = await showDialog<List<PayEntry>?>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text(Loc.t('Split Payment', 'ادائیگی تقسیم کریں')),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  Loc.t('Bill Total: Rs ${billTotal.round()}', 'بل کل: Rs ${billTotal.round()}'),
                  style: TextStyle(fontSize: 12.5, color: ThemeManager.palette.textMuted),
                ),
                const SizedBox(height: 8),
                for (var i = 0; i < amountCtrls.length; i++)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(
                      children: [
                        Expanded(
                          child: DropdownButton<String>(
                            isExpanded: true,
                            value: rowMethods[i],
                            items: [for (final m in methods) DropdownMenuItem(value: m, child: Text(m))],
                            onChanged: (v) => setD(() => rowMethods[i] = v ?? 'Cash'),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: amountCtrls[i],
                            textAlign: TextAlign.end,
                            keyboardType: const TextInputType.numberWithOptions(decimal: true),
                            decoration: const InputDecoration(hintText: '0.00', isDense: true),
                          ),
                        ),
                        IconButton(
                          tooltip: Loc.t('Remove', 'ہٹائیں'),
                          icon: Icon(Icons.close, color: ThemeManager.palette.red, size: 20),
                          onPressed: () => setD(() {
                            amountCtrls[i].dispose();
                            amountCtrls.removeAt(i);
                            rowMethods.removeAt(i);
                          }),
                        ),
                      ],
                    ),
                  ),
                TextButton(
                  onPressed: () => setD(() => addRow('Cash', 0)),
                  child: Text(Loc.t('+ Add another method', '+ ایک اور طریقہ شامل کریں')),
                ),
              ],
            ),
          ),
          actions: [
            if (hadSplit)
              TextButton(
                onPressed: () => Navigator.pop(ctx, const <PayEntry>[]),
                child: Text(Loc.t('Remove Split', 'تقسیم ہٹائیں')),
              ),
            TextButton(onPressed: () => Navigator.pop(ctx, null), child: Text(Loc.t('Cancel', 'منسوخ کریں'))),
            FilledButton(
              onPressed: () {
                final entries = <PayEntry>[];
                for (var i = 0; i < amountCtrls.length; i++) {
                  final amt = parseMoneyOrWarn(ctx, amountCtrls[i].text, 'Payment Amount', 'ادائیگی کی رقم');
                  if (amt == null) return; // ghalat text: warn kiya, dialog khula rakho
                  if (amt > 0.009) entries.add(PayEntry(rowMethods[i], amt));
                }
                if (entries.isEmpty) {
                  _toast(Loc.t('Kam az kam ek payment amount daalen', 'کم از کم ایک ادائیگی کی رقم درج کریں'));
                  return;
                }
                Navigator.pop(ctx, entries);
              },
              child: Text(Loc.t('Apply', 'لاگو کریں')),
            ),
          ],
        ),
      ),
    );
    for (final c in amountCtrls) {
      c.dispose();
    }
    if (result == null || !mounted) return;
    if (result.isEmpty) {
      _clearSplitPayments();
    } else {
      _applySplitPayments(result);
    }
  }

  // ---------------------------------------------------------------------- save

  Future<bool> _confirm({required String title, required String message, required String yes, String? no}) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: Text(no ?? Loc.t('Cancel', 'منسوخ کریں'))),
          TextButton(onPressed: () => Navigator.of(ctx).pop(true), child: Text(yes)),
        ],
      ),
    );
    return ok == true;
  }
}
