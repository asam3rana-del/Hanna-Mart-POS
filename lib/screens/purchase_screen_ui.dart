part of 'purchase_screen.dart';

// _PurchaseScreenState ka hissa — purchase_screen.dart se alag kiya (sirf jagah badli, code wahi; setState => _set).
extension _PurchaseUi on _PurchaseScreenState {
  Widget _kCard({
    required Widget child,
    EdgeInsets padding = const EdgeInsets.fromLTRB(22, 16, 22, 16),
    double radius = 18,
    double bottom = 14,
  }) =>
      Container(
        margin: EdgeInsets.only(bottom: bottom),
        padding: padding,
        decoration: BoxDecoration(
          color: ThemeManager.palette.cardWhite,
          borderRadius: BorderRadius.circular(radius),
          border: Border.all(color: ThemeManager.palette.border),
          boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.06), blurRadius: 8, offset: const Offset(0, 2))],
        ),
        child: child,
      );

  Widget _kLabel(String text, {double size = 10.5}) => Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Text(
          text.toUpperCase(),
          style: TextStyle(fontSize: size, fontWeight: FontWeight.bold, letterSpacing: 0.5, color: ThemeManager.palette.textMuted),
        ),
      );

  /// Kotlin innerField(): label upar, neeche input, fieldFill box.
  Widget _kInner({required String label, required Widget child}) => Container(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
        decoration: BoxDecoration(
          color: ThemeManager.palette.fieldFill,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: ThemeManager.palette.border, width: 1.2),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [_kLabel(label), child],
        ),
      );

  Widget _kField({
    required TextEditingController controller,
    required FocusNode focus,
    required String hint,
    ValueChanged<String>? onChanged,
    VoidCallback? onSubmitted,
    TextInputAction action = TextInputAction.next,
    bool number = true,
  }) =>
      TextField(
        controller: controller,
        focusNode: focus,
        keyboardType: number ? const TextInputType.numberWithOptions(decimal: true) : TextInputType.text,
        textInputAction: action,
        // Keyboard + Save bar ke upar field nazar aaye (Retail/Wholesale chhupti thi).
        scrollPadding: const EdgeInsets.fromLTRB(20, 20, 20, 220),
        onChanged: onChanged,
        onSubmitted: (_) => onSubmitted?.call(),
        style: TextStyle(fontSize: 16, color: ThemeManager.palette.textDark),
        decoration: InputDecoration(
          hintText: hint,
          hintStyle: TextStyle(color: ThemeManager.palette.textMuted),
          isDense: true,
          contentPadding: const EdgeInsets.symmetric(vertical: 4),
          border: InputBorder.none,
        ),
      );

  Widget _kCircle(String glyph, Color color, double size, VoidCallback onTap, {String? tooltip}) => Padding(
        padding: const EdgeInsets.only(left: 6),
        child: Tooltip(
          message: tooltip ?? '',
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: onTap,
            child: Container(
              width: size,
              height: size,
              alignment: Alignment.center,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
              child: premiumIconFor(glyph) != null
                  ? Icon(premiumIconFor(glyph), size: size * 0.56, color: AppBrand.onFill(color))
                  : Text(glyph, style: TextStyle(color: AppBrand.onFill(color), fontWeight: FontWeight.bold, fontSize: size * 0.55, height: 1.0)),
            ),
          ),
        ),
      );

  Widget _kButton(String label, Color color, VoidCallback onTap, {double vPad = 16}) => Material(
        color: color,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: Padding(
            padding: EdgeInsets.symmetric(vertical: vPad),
            child: Center(
              child: Text(label, style: TextStyle(color: AppBrand.onFill(color), fontWeight: FontWeight.bold, fontSize: 16, letterSpacing: 0.5)),
            ),
          ),
        ),
      );

  Widget _buildHeader() {
    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.fromLTRB(24, 22, 14, 20),
      decoration: AppBrand.header(radius: const BorderRadius.vertical(top: Radius.circular(10), bottom: Radius.circular(26))),
      child: Row(
        children: [
          const DesktopBackButton(), // PC: wapas (phone par system back)
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _isEdit ? Loc.t('Edit Purchase', 'خریداری میں ترمیم') : Loc.t('Purchase', 'خریداری'),
                  style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 4),
                Text(
                  _isEdit ? 'BILL ${widget.editBillNo}' : 'STOCK IN · SUPPLIER BILLING',
                  style: TextStyle(color: AppBrand.headerSub, fontSize: 10.5, fontWeight: FontWeight.bold, letterSpacing: 0.8),
                ),
              ],
            ),
          ),
          if (Session.isAdmin) ...[
            AppBrand.headerChip(Loc.t('History', 'ہسٹری'),
                () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const PurchaseHistoryScreen()))),
            const SizedBox(width: 8),
          ],
          // Print / Share = saved bill ka Bill Preview (naya bill => "Save the purchase first").
          PopupMenuButton<String>(
            tooltip: Loc.t('More', 'مزید'),
            padding: EdgeInsets.zero,
            onSelected: (v) => _printOrShare(),
            itemBuilder: (_) => [
              PopupMenuItem(value: 'print', child: Text(Loc.t('Print', 'پرنٹ'))),
              PopupMenuItem(value: 'share', child: Text(Loc.t('Share', 'شیئر کریں'))),
            ],
            child: Container(
              width: 36,
              height: 36,
              alignment: Alignment.center,
              decoration: const BoxDecoration(color: Color(0x33FFFFFF), shape: BoxShape.circle),
              child: const Icon(Icons.more_vert, color: Colors.white, size: 20),
            ),
          ),
        ],
      ),
    );
  }

  /// Phone: Kotlin ki tarah ek hi column (original flow).
  Widget _buildSinglePane() {
    return Column(
      children: [
        Expanded(
          child: SingleChildScrollView(
            // FIX: pehle `onDrag` tha — scroll karte hi keyboard band + Item field ka focus chala jata, aur
            // item ki suggestion list gayab ho jati thi. Keyboard ab Back se band karein.
            padding: const EdgeInsets.fromLTRB(16, 20, 16, 180),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _buildHeader(),
                _buildDateRow(),
                _buildFirmCard(),
                _buildSupplierCard(),
                _buildItemEntryCard(),
                _buildLinesList(),
                _buildTotalsCard(),
              ],
            ),
          ),
        ),
        _buildSaveBar(),
      ],
    );
  }

  /// Tablet (>= 700dp): Kotlin twoPane — left = supplier/item entry (scroll),
  /// right = billed items (apni scroll) + Total/Payment/Due/Save neeche pinned,
  /// taa ke keyboard ya lambi list se Total/Paid/Save kabhi gayab na hon.
  Widget _buildTwoPane() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            flex: 13,
            child: SingleChildScrollView(
              // FIX: pehle `onDrag` tha — scroll karte hi keyboard band + Item field ka focus chala jata, aur
              // item ki suggestion list gayab ho jati thi. Keyboard ab Back se band karein.
              padding: const EdgeInsets.fromLTRB(4, 20, 16, 180),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: DesktopPrefs.wide(MediaQuery.of(context).size.width)
                    // PC: Supplier card + (date, Firm/Party balance) saath saath — Item ka khana bina scroll nazar aaye.
                    ? [
                        _buildHeader(),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(flex: 3, child: _buildSupplierCard()),
                            const SizedBox(width: 12),
                            Expanded(
                              flex: 2,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [_buildDateRow(), _buildFirmCard()],
                              ),
                            ),
                          ],
                        ),
                        _buildItemEntryCard(),
                      ]
                    : [
                        _buildHeader(),
                        TipBanner(
                          id: 'purchase',
                          text: Loc.t(
                              'Pick the supplier → item → qty and rate → "Add item". Paid less = rest to the supplier khata. '
                                  'Goods missing? Purchase History > bill > "Goods coming later".',
                              'سپلائر چنیں ← آئٹم ← مقدار اور ریٹ ← "Add item"۔ کم ادا = باقی سپلائر کے کھاتے میں۔ '
                                  'مال کم آیا؟ خریداری ہسٹری > بل > "مال بعد میں آئے گا"۔'),
                        ),
                        _buildDateRow(),
                        _buildFirmCard(),
                        _buildSupplierCard(),
                        _buildItemEntryCard(),
                      ],
              ),
            ),
          ),
          VerticalDivider(width: 1, thickness: 1, color: ThemeManager.palette.border),
          Expanded(
            flex: 10,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(16, 20, 4, 8),
                    child: _lines.isEmpty
                        ? Padding(
                            padding: const EdgeInsets.only(top: 40),
                            child: Center(
                              child: Text(
                                Loc.t('No items added yet', 'ابھی کوئی آئٹم شامل نہیں'),
                                style: TextStyle(color: ThemeManager.palette.textMuted),
                              ),
                            ),
                          )
                        : _buildLinesList(),
                  ),
                ),
                Flexible(
                  flex: 0,
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(16, 0, 4, 0),
                    child: _buildTotalsCard(),
                  ),
                ),
                _buildSaveBar(),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// Kotlin dateChip: "📅  01/10/2026  ›".
  Widget _buildDateRow() {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Align(
        alignment: Alignment.centerLeft,
        child: InkWell(
          borderRadius: BorderRadius.circular(30),
          onTap: _pickDate,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 12),
            decoration: BoxDecoration(
              color: ThemeManager.palette.cardWhite,
              borderRadius: BorderRadius.circular(30),
              border: Border.all(color: ThemeManager.palette.border),
              boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.05), blurRadius: 4, offset: const Offset(0, 1))],
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.calendar_month_outlined, size: 16, color: _kBlueText),
                const SizedBox(width: 6),
                Text(DateFormat('dd/MM/yyyy').format(_purchaseDate),
                    style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold, color: ThemeManager.palette.textDark)),
                Text('  ›', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold, color: _kBlueText)),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Kotlin "FIRM NAME" + "PARTY BALANCE" card.
  Widget _buildFirmCard() {
    final bal = _supplierBalance;
    var balColor = ThemeManager.palette.textMuted;
    if (bal != null && bal.abs() > 0.009) balColor = bal > 0 ? ThemeManager.palette.red : _kGreenText;
    return _kCard(
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _kLabel(Loc.t('Firm Name', 'فرم کا نام'), size: 9.5),
                Text(_firmName,
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: ThemeManager.palette.textDark)),
              ],
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              _kLabel(Loc.t('Party Balance', 'پارٹی بیلنس'), size: 9.5),
              Text('Rs ${(bal ?? 0.0).round()}',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: balColor)),
            ],
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------- Print / Share / Hold / Recall

  /// Kotlin overflow Print/Share: sirf SAVED bill (edit mode) ka Bill Preview; naya bill => "Save the purchase first".
  Future<void> _printOrShare() async {
    final billNo = widget.editBillNo;
    if (billNo == null) return _toast(Loc.t('Save the purchase first', 'پہلے خریداری محفوظ کریں'));
    if (_lines.isEmpty) return;
    final paid = _effectivePaid.clamp(0.0, _grandTotal).toDouble();
    await _showBillPreview(
      billNo: billNo,
      supplier: _supplierCtrl.text.trim(),
      date: _purchaseDate,
      lines: List<PurchaseLine>.of(_lines),
      total: _grandTotal,
      paid: paid,
      method: paid <= 0.009 ? 'Credit' : paymentMethodLabel(paid: paid, payments: _splitPayments, singleMethod: _paymentMethod),
    );
  }

  // ---------------------------------------------------------- Add Supplier (+)

  /// Kotlin promptAddSupplier(): Name*, Phone, Opening Balance. Add ke baad naam supplier field mein.
  Future<void> _promptAddSupplier() async {
    final nameCtrl = TextEditingController(text: _supplierCtrl.text.trim());
    final phoneCtrl = TextEditingController();
    final openingCtrl = TextEditingController();
    const decimal = TextInputType.numberWithOptions(decimal: true);
    Widget field(String label, TextEditingController c, {TextInputType? type, String? hint}) => Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: TextField(
            controller: c,
            keyboardType: type,
            decoration: InputDecoration(
              labelText: label,
              hintText: hint,
              border: const OutlineInputBorder(),
              isDense: true,
              // Phone field: contacts se chunne ka button (naam khali ho to woh bhi bhar jata hai).
              suffixIcon: type == TextInputType.phone ? ContactPickButton(phone: c, name: nameCtrl) : null,
            ),
          ),
        );
    final added = await showDialog<String?>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(Loc.t('Add Supplier', 'سپلائر شامل کریں')),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            field('NAME *', nameCtrl, hint: 'Supplier name'),
            field('PHONE (OPTIONAL)', phoneCtrl, type: TextInputType.phone, hint: 'Phone'),
            field('OPENING BALANCE (RS, IF ANY PREVIOUS DUE)', openingCtrl, type: decimal, hint: 'Opening balance'),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, null), child: Text(Loc.t('Cancel', 'منسوخ کریں'))),
          FilledButton(
            onPressed: () async {
              final name = nameCtrl.text.trim();
              if (name.isEmpty) {
                _toast(Loc.t('Name is required', 'نام ضروری ہے'));
                return;
              }
              final opening = parseMoneyOrWarn(ctx, openingCtrl.text, 'Opening Balance', 'افتتاحی بیلنس');
              if (opening == null) return;
              if (_suppliers.any((x) => x.name.toLowerCase() == name.toLowerCase())) {
                _toast(Loc.t('"$name" already exists', '"$name" پہلے سے موجود ہے'));
                return;
              }
              await PartyRepository.instance.addSupplier(name: name, phone: phoneCtrl.text, openingBalance: opening);
              if (ctx.mounted) Navigator.pop(ctx, name);
            },
            child: Text(Loc.t('Add', 'شامل کریں')),
          ),
        ],
      ),
    );
    nameCtrl.dispose();
    phoneCtrl.dispose();
    openingCtrl.dispose();
    if (added == null || !mounted) return;
    _set(() => _supplierCtrl.text = added);
    _refreshSupplierBalance(added);
    _saveDraftSoon();
  }

  Widget _buildSupplierCard() {
    return _kCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _kLabel(Loc.t('Party / Supplier', 'پارٹی / سپلائر')),
          Row(
            children: [
              Expanded(
                child: LayoutBuilder(builder: (context, fieldBox) => RawAutocomplete<String>(
                  textEditingController: _supplierCtrl,
                  focusNode: _supplierFocus,
                  onSelected: (v) {
                    _refreshSupplierBalance(v);
                    _saveDraftSoon();
                  },
                  optionsBuilder: (text) {
                    final q = text.text.trim().toLowerCase();
                    final names = _suppliers.map((s) => s.name);
                    // Khali field par poori list khud na khule (screen kholte / focus aate hi list aa jati thi);
                    // ek harf likhte hi milte julte naam.
                    if (q.isEmpty) return const Iterable<String>.empty();
                    return names.where((n) => n.toLowerCase().contains(q));
                  },
                  fieldViewBuilder: (context, controller, focusNode, onSubmit) => TextField(
                    controller: controller,
                    focusNode: focusNode,
                    textInputAction: TextInputAction.next,
                    style: TextStyle(fontSize: 16, color: ThemeManager.palette.textDark),
                    onChanged: (v) {
                      _refreshSupplierBalance(v);
                      _saveDraftSoon();
                    },
                    onSubmitted: (_) {
                      // Sirf ek hi naam match kare to wahi chun lo (keyboard se); warna likha hua naam rehne do.
                      final q = controller.text.trim().toLowerCase();
                      final hits = q.isEmpty ? const <Supplier>[] : _suppliers.where((x) => x.name.toLowerCase().contains(q)).toList();
                      if (hits.length == 1 && hits.first.name.toLowerCase() != q) {
                        controller.text = hits.first.name;
                        controller.selection = TextSelection.collapsed(offset: controller.text.length);
                        _refreshSupplierBalance(hits.first.name);
                        _saveDraftSoon();
                      }
                      _invoiceFocus.requestFocus();
                    },
                    decoration: InputDecoration(
                      hintText: Loc.t('Party Name (Supplier) *', 'پارٹی کا نام (سپلائر) *'),
                      hintStyle: TextStyle(color: ThemeManager.palette.textMuted),
                      border: InputBorder.none,
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(vertical: 10),
                    ),
                  ),
                  optionsViewBuilder: (context, onSelected, options) =>
                      autocompleteOptionsView<String>(context, onSelected, options, (o) => o, maxWidth: fieldBox.maxWidth),
                )),
              ),
              _kCircle('+', _kGreen, 36, _promptAddSupplier, tooltip: Loc.t('Add Supplier', 'سپلائر شامل کریں')),
            ],
          ),
          const SizedBox(height: 10),
          _kLabel(Loc.t('Supplier Invoice/Bill No. (optional)', 'سپلائر انوائس/بل نمبر (اختیاری)')),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            decoration: BoxDecoration(
              color: ThemeManager.palette.fieldFill,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: ThemeManager.palette.border, width: 1.2),
            ),
            child: _kField(
              controller: _invoiceCtrl,
              focus: _invoiceFocus,
              hint: Loc.t('e.g. printed on their bill', 'مثلاً ان کے بل پر چھپا نمبر'),
              number: false,
              onChanged: (_) => _saveDraftSoon(),
              onSubmitted: () => _itemFocus.requestFocus(),
            ),
          ),
        ],
      ),
    );
  }

  /// Teesra rate box: tablet par Retail/Wholesale ke saath ek hi line mein, phone par neeche.
  Widget _shopkeeperField() => _kInner(
        label: Loc.t('Shopkeeper Rate', 'دکاندار ریٹ'),
        child: _kField(
          controller: _shopkeeperCtrl,
          focus: _shopkeeperFocus,
          hint: Loc.t('Optional', 'اختیاری'),
          action: TextInputAction.done,
          onChanged: (v) {
            _onShopkeeperChanged(v);
            _saveEntrySoon();
          },
          onSubmitted: _addLine,
        ),
      );

  /// Shopkeeper rate sab se kam margin wala rate hota hai: Wholesale / Retail se zyada likha jaye to halki warning.
  Widget _shopkeeperWarning() {
    final shop = _mainShopkeeper;
    if (_shopkeeperCtrl.text.trim().isEmpty || shop <= 0) return const SizedBox.shrink();
    final higher = (_mainWholesale > 0 && shop > _mainWholesale) || (_mainRetail > 0 && shop > _mainRetail);
    final belowCost = _mainRate > 0 && shop <= _mainRate;
    if (!higher && !belowCost) return const SizedBox.shrink();
    final text = belowCost
        ? Loc.t('⚠ Shopkeeper rate ≤ purchase rate (loss)', '⚠ دکاندار ریٹ خریداری ریٹ کے برابر یا کم ہے (نقصان)')
        : Loc.t('⚠ Shopkeeper rate is higher than Wholesale/Retail', '⚠ دکاندار ریٹ ہول سیل/ریٹیل سے زیادہ ہے');
    return Padding(
      padding: const EdgeInsets.only(top: 6, left: 4),
      child: Text(text,
          style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold, color: ThemeManager.palette.orange)),
    );
  }

  Widget _marginLabel(PurchaseMargin m) {
    if (m.level == MarginLevel.none) return const SizedBox.shrink();
    Color color;
    String text;
    if (m.level == MarginLevel.loss) {
      color = ThemeManager.palette.red;
      text = Loc.t(
        '⚠ Loss! Purchase rate ≥ current Sale Rate (Rs ${m.salePrice.toStringAsFixed(2)})',
        '⚠ نقصان! خریداری ریٹ موجودہ سیل ریٹ (روپے ${m.salePrice.toStringAsFixed(2)}) کے برابر یا زیادہ ہے',
      );
    } else if (m.level == MarginLevel.low) {
      color = ThemeManager.palette.orange;
      text = Loc.t(
        '⚠ Low margin: Rs ${m.margin.toStringAsFixed(2)} (${m.marginPct.toStringAsFixed(1)}%) vs Sale Rate Rs ${m.salePrice.toStringAsFixed(2)}',
        '⚠ کم منافع: روپے ${m.margin.toStringAsFixed(2)} (${m.marginPct.toStringAsFixed(1)}%) بمقابلہ سیل ریٹ روپے ${m.salePrice.toStringAsFixed(2)}',
      );
    } else {
      color = ThemeManager.palette.teal;
      text = Loc.t(
        'Margin: Rs ${m.margin.toStringAsFixed(2)} (${m.marginPct.toStringAsFixed(1)}%) vs Sale Rate Rs ${m.salePrice.toStringAsFixed(2)}',
        'منافع: روپے ${m.margin.toStringAsFixed(2)} (${m.marginPct.toStringAsFixed(1)}%) بمقابلہ سیل ریٹ روپے ${m.salePrice.toStringAsFixed(2)}',
      );
    }
    return Padding(
      padding: const EdgeInsets.only(top: 6, left: 4),
      child: Text(text, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold, color: color)),
    );
  }

  Widget _buildItemEntryCard() {
    final picked = _pickedProduct;
    final unitOptions = picked != null ? picked.unitLadder().map((t) => t.unit).toList() : <String>['pcs'];
    final unitValue = unitOptions.contains(_selectedUnit) ? _selectedUnit : unitOptions.first;
    final margin = purchaseMargin(salePriceMain: picked?.salePrice ?? 0.0, purchaseRateMain: _mainRate);
    final qty = double.tryParse(_qtyCtrl.text.trim()) ?? 0.0;
    final rate = double.tryParse(_rateCtrl.text.trim()) ?? 0.0;
    final editing = _editingIndex != null;
    final lineTotal = qty * rate;
    final lineTotalText = lineTotal == lineTotal.roundToDouble() ? lineTotal.toStringAsFixed(0) : lineTotal.toStringAsFixed(2);

    // NOTE: Row(crossAxisAlignment: stretch) unbounded height (scroll) mein crash karta tha — isi liye
    // pehle tablet par yeh poora card blank aata tha. Ab sab Rows `start` alignment par hain.
    return _kCard(
      radius: 20,
      padding: const EdgeInsets.fromLTRB(24, 22, 24, 22),
      bottom: 12,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: EmojiLabel(
              editing ? '✏️  ${Loc.t('Edit Line', 'لائن میں ترمیم')}' : '➕  ${Loc.t('Add Item', 'آئٹم شامل کریں')}',
              alignment: MainAxisAlignment.start,
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: _kBlueText),
            ),
          ),
          _kInner(
            label: Loc.t('Item Name', 'آئٹم کا نام'),
            child: Row(
              children: [
                Expanded(
                  child: LayoutBuilder(builder: (context, fieldBox) => RawAutocomplete<Product>(
                    textEditingController: _itemCtrl,
                    focusNode: _itemFocus,
                    displayStringForOption: (p) => p.name,
                    optionsBuilder: (text) {
                      if (text.text.trim().isEmpty) return const Iterable<Product>.empty();
                      return _products.where((p) => p.matchesQuery(text.text));
                    },
                    onSelected: _onProductTapped,
                    fieldViewBuilder: (context, controller, focusNode, onSubmit) => ValueListenableBuilder<TextEditingValue>(
                      valueListenable: controller,
                      builder: (context, value, _) => TextField(
                        controller: controller,
                        focusNode: focusNode,
                        textDirection: _nameDirection(value.text),
                        textAlign: _nameDirection(value.text) == TextDirection.rtl ? TextAlign.right : TextAlign.left,
                        textInputAction: TextInputAction.next,
                        style: TextStyle(fontSize: 16, color: ThemeManager.palette.textDark),
                        // Default "next" focus ko agle button (rate history / +) par le jata tha; focus khud set hota hai.
                        onEditingComplete: () {},
                        onSubmitted: (_) {
                          // Ek hi match ho (ya naam poora mile) to wahi chun kar Qty par jao; khali ho to Paid par.
                          final t = _itemCtrl.text.trim();
                          if (t.isEmpty) {
                            _focus(_paidFocus);
                            return;
                          }
                          // USB / Bluetooth scanner ka code (sticker ID ya Search Tag wala asal barcode).
                          final exact = _productByName(t) ?? findProductByScan(_products, t);
                          final hits = _products.where((x) => x.matchesQuery(t)).toList();
                          final chosen = exact ?? (hits.length == 1 ? hits.first : null);
                          if (chosen != null) {
                            _onProductPicked(chosen); // khud Qty par focus de deta hai
                          } else if (hits.isNotEmpty) {
                            _focus(_itemFocus); // kai match: list se chunna hai
                          } else {
                            _focus(_qtyFocus);
                          }
                        },
                        onChanged: (v) {
                          _saveEntrySoon();
                          // Doosra naam likhne par pichla chuna hua product chhod do.
                          final pp = _pickedProduct;
                          if (pp != null && pp.name != v) {
                            _set(() {
                              _pickedProduct = null;
                              _selectedUnit = '';
                              _lastPurchaseMainRate = 0.0;
                            });
                          }
                        },
                        decoration: InputDecoration(
                          hintText: Loc.t('Type to search…', 'تلاش کے لیے لکھیں…'),
                          hintStyle: TextStyle(color: ThemeManager.palette.textMuted),
                          border: InputBorder.none,
                          isDense: true,
                          contentPadding: const EdgeInsets.symmetric(vertical: 4),
                          suffixIcon: VoiceInput.withScan(
                              BarcodeScan.button(context, _onScanned),
                              VoiceInput.button(context, _onVoice,
                                  urdu: () => mostlyUrduNames(_products.map((x) => x.name)))),
                        ),
                      ),
                    ),
                    optionsViewBuilder: (context, onSelected, options) =>
                        autocompleteOptionsView<Product>(context, onSelected, options, (o) => o.name, maxWidth: fieldBox.maxWidth),
                  )),
                ),
                // 📊 = supplier rate comparison (admin/manager), + = naya product.
                if (Session.isAdminOrManager)
                  _kCircle('📊', _kBlue, 32, _showSupplierComparison, tooltip: Loc.t('Compare suppliers', 'سپلائر موازنہ')),
                _kCircle('+', _kGreen, 32, () => _promptAddProduct(_itemCtrl.text.trim()), tooltip: Loc.t('New product', 'نیا پروڈکٹ')),
              ],
            ),
          ),
          if (picked != null)
            Padding(
              padding: const EdgeInsets.only(top: 8, left: 4),
              child: Text(
                'In stock: ${picked.formatStockBreakdown()}'
                '${_lastPurchaseMainRate > 0 ? '   •   Last purchase: Rs ${picked.fromPrimaryUnitRate(_lastPurchaseMainRate, unitValue).toStringAsFixed(2)} / $unitValue' : ''}',
                style: TextStyle(fontSize: 12.5, color: ThemeManager.palette.textMuted),
              ),
            ),
          const SizedBox(height: 10),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: _kInner(
                  label: Loc.t('Quantity', 'مقدار'),
                  child: _kField(
                    controller: _qtyCtrl,
                    focus: _qtyFocus,
                    hint: '0',
                    onChanged: (_) {
                      _set(() {});
                      _saveEntrySoon();
                    },
                    onSubmitted: () => _advanceFrom(_qtyFocus),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _kInner(
                  label: Loc.t('Unit', 'یونٹ'),
                  child: DropdownButtonHideUnderline(
                    child: DropdownButton<String>(
                      value: unitValue,
                      isExpanded: true,
                      isDense: true,
                      style: TextStyle(fontSize: 16, color: ThemeManager.palette.textDark),
                      items: unitOptions.map((u) => DropdownMenuItem(value: u, child: Text(u))).toList(),
                      onChanged: (v) {
                        if (v != null) _onUnitChanged(v);
                        // Unit chunne ke baad keyboard wapas: Qty khali ho to Qty, warna Rate.
                        _focus(_qtyCtrl.text.trim().isEmpty ? _qtyFocus : _rateFocus);
                      },
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: _kInner(
                  label: picked == null ? Loc.t('Rate (per unit)', 'ریٹ (فی یونٹ)') : 'Rate (per $unitValue)',
                  child: _kField(
                    controller: _rateCtrl,
                    focus: _rateFocus,
                    hint: Loc.t('Price / Unit', 'قیمت / یونٹ'),
                    onChanged: (v) {
                      _onRateChanged(v);
                      _saveEntrySoon();
                    },
                    onSubmitted: () => _advanceFrom(_rateFocus),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _kInner(
                  label: Loc.t('Total Lot Price', 'کل لاٹ قیمت'),
                  child: _kField(
                    controller: _lotCtrl,
                    focus: _lotFocus,
                    hint: 'e.g. 5000 for 2 Ctn',
                    onChanged: _onLotChanged,
                    onSubmitted: () => _advanceFrom(_lotFocus),
                  ),
                ),
              ),
            ],
          ),
          _marginLabel(margin),
          const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: _kInner(
                  label: Loc.t('Retail Rate', 'ریٹیل ریٹ'),
                  child: _kField(
                    controller: _retailCtrl,
                    focus: _retailFocus,
                    hint: Loc.t('Sale Price', 'سیل قیمت'),
                    onChanged: (v) {
                      _onRetailChanged(v);
                      _saveEntrySoon();
                    },
                    onSubmitted: () => _advanceFrom(_retailFocus),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _kInner(
                  label: Loc.t('Wholesale Rate', 'ہول سیل ریٹ'),
                  child: _kField(
                    controller: _wholesaleCtrl,
                    focus: _wholesaleFocus,
                    hint: Loc.t('Wholesale Price', 'ہول سیل قیمت'),
                    onChanged: (v) {
                      _onWholesaleChanged(v);
                      _saveEntrySoon();
                    },
                    onSubmitted: () => _advanceFrom(_wholesaleFocus),
                  ),
                ),
              ),
              if (MediaQuery.of(context).size.width >= 600) ...[
                const SizedBox(width: 12),
                Expanded(child: _shopkeeperField()),
              ],
            ],
          ),
          if (MediaQuery.of(context).size.width < 600)
            Padding(padding: const EdgeInsets.only(top: 12), child: _shopkeeperField()),
          _shopkeeperWarning(),
          Padding(
            padding: const EdgeInsets.fromLTRB(6, 14, 0, 10),
            child: Text(
              'Total Amount: Rs $lineTotalText',
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: _kBlueText),
            ),
          ),
          Row(
            children: [
              if (editing) ...[
                Expanded(
                  child: OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                    ),
                    onPressed: _cancelLineEdit,
                    child: Text(Loc.t('Cancel', 'منسوخ کریں')),
                  ),
                ),
                const SizedBox(width: 10),
              ],
              Expanded(
                flex: 2,
                child: _kButton(
                  editing ? Loc.t('UPDATE ITEM', 'آئٹم اپ ڈیٹ کریں') : Loc.t('ADD ITEM', 'آئٹم شامل کریں'),
                  _kGreen,
                  _addLine,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildLinesList() {
    if (_lines.isEmpty) return const SizedBox.shrink();
    return PremiumCard(
      accentTop: ThemeManager.palette.navy,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionLabel(emoji: '🧾', label: 'Bill Items', accent: ThemeManager.palette.navyInk),
          ..._lines.asMap().entries.map((entry) {
            final i = entry.key;
            final line = entry.value;
            final isEditing = _editingIndex == i;
            return InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: () => _editLine(i),
              child: Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: isEditing ? ThemeManager.palette.savedHighlightBg : ThemeManager.palette.fieldFill,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: isEditing ? ThemeManager.palette.teal : ThemeManager.palette.border),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(line.itemName, style: TextStyle(fontWeight: FontWeight.bold, color: ThemeManager.palette.textDark)),
                          Text(
                            '${qtyText(line.qty)} ${line.unit}  ×  ${line.rate.toStringAsFixed(2)}',
                            style: TextStyle(fontSize: 11.5, color: ThemeManager.palette.textMuted),
                          ),
                        ],
                      ),
                    ),
                    Text(line.amount.round().toString(), style: TextStyle(fontWeight: FontWeight.bold, color: ThemeManager.palette.teal)),
                    IconButton(
                      icon: Icon(Icons.close, size: 18, color: ThemeManager.palette.red),
                      onPressed: () => _removeLine(i),
                    ),
                  ],
                ),
              ),
            );
          }),
        ],
      ),
    );
  }

  Widget _buildTotalsCard() {
    final total = _grandTotal;
    final paid = _effectivePaid;
    final due = (total - paid) < 0 ? 0.0 : (total - paid);
    final split = _splitPayments.isNotEmpty;
    final dueColor = total <= 0.009 ? _kBlueText : (due > 0.009 ? ThemeManager.palette.red : _kGreenText);

    Widget summaryCard(String label, String value, Color valueColor, double valueSize) => Container(
          margin: const EdgeInsets.only(bottom: 14),
          padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 18),
          decoration: BoxDecoration(
            color: ThemeManager.palette.cardWhite,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: ThemeManager.palette.border),
            boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.05), blurRadius: 6, offset: const Offset(0, 2))],
          ),
          child: Row(children: [
            Expanded(
              child: Text(label.toUpperCase(),
                  style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold, letterSpacing: 0.6, color: ThemeManager.palette.textMuted)),
            ),
            Text(value, style: TextStyle(fontSize: valueSize, fontWeight: FontWeight.bold, color: valueColor)),
          ]),
        );

    // Kotlin: "Total Amount" card -> Paid / Payment Method card -> "Due Amount" card.
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        summaryCard(Loc.t('Total Amount', 'کل رقم'), 'Rs ${_fmtMoney(total)}', _kBlueText, 21),
        _kCard(
          padding: const EdgeInsets.fromLTRB(22, 18, 22, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(child: _kLabel(Loc.t('Paid Amount', 'ادا شدہ رقم'), size: 12)),
                  Text('Rs ', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: _kBlueText)),
                  SizedBox(
                    width: 120,
                    child: TextField(
                      controller: _paidCtrl,
                      focusNode: _paidFocus,
                      enabled: !split,
                      textAlign: TextAlign.end,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      textInputAction: TextInputAction.done,
                      style: TextStyle(fontSize: 19, fontWeight: FontWeight.bold, color: _kBlueText),
                      onSubmitted: (_) {
                        FocusScope.of(context).unfocus();
                        if (!_saving) _save();
                      },
                      onChanged: (_) {
                        _set(() {});
                        _saveDraftSoon();
                      },
                      decoration: InputDecoration(
                        hintText: '0',
                        hintStyle: TextStyle(color: ThemeManager.palette.textMuted, fontWeight: FontWeight.normal),
                        isDense: true,
                        border: InputBorder.none,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              if (!split) ...[
                _kLabel(Loc.t('Payment Method', 'ادائیگی کا طریقہ'), size: 11),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                  decoration: BoxDecoration(
                    color: ThemeManager.palette.fieldFill,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: ThemeManager.palette.border, width: 1.2),
                  ),
                  child: DropdownButtonHideUnderline(
                    child: DropdownButton<String>(
                      value: _paymentMethod == 'Bank' ? 'Bank' : 'Cash',
                      isExpanded: true,
                      style: TextStyle(fontSize: 16, color: ThemeManager.palette.textDark),
                      items: [
                        DropdownMenuItem(value: 'Cash', child: Text(Loc.t('Cash', 'نقد'))),
                        DropdownMenuItem(value: 'Bank', child: Text(Loc.t('Bank', 'بینک'))),
                      ],
                      onChanged: (v) {
                        if (v != null) _set(() => _paymentMethod = v);
                      },
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerLeft,
                  child: InkWell(
                    onTap: _openSplitPaymentDialog,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Text(
                        Loc.t('+ Split Payment (multiple methods)', '+ ادائیگی تقسیم کریں (ایک سے زیادہ طریقے)'),
                        style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: _kBlueText),
                      ),
                    ),
                  ),
                ),
              ] else
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '${Loc.t('Split', 'تقسیم')}: ${splitBreakdown(_splitPayments)}',
                        style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold, color: _kBlueText),
                      ),
                    ),
                    TextButton(onPressed: _openSplitPaymentDialog, child: Text(Loc.t('Edit', 'ترمیم'))),
                    IconButton(
                      tooltip: Loc.t('Remove split', 'تقسیم ہٹائیں'),
                      icon: Icon(Icons.close, size: 18, color: ThemeManager.palette.red),
                      onPressed: _clearSplitPayments,
                    ),
                  ],
                ),
              // Bill se zyada diya => purane khate mein (save par poochha jata hai).
              if (!_isEdit && total > 0 && paid - total > 0.009)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                      Loc.t('Rs ${_fmtMoney(paid - total)} extra — can go to old balance',
                          'Rs ${_fmtMoney(paid - total)} زیادہ — پرانے کھاتے میں جمع ہو سکتے ہیں'),
                      style: TextStyle(color: _kGreenText, fontSize: 12.5, fontWeight: FontWeight.bold)),
                ),
              // Kotlin paidWarningText: Paid khali + total > 0.
              if (total > 0 && !split && _paidCtrl.text.trim().isEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text('⚠ Paid khali hai - Ye Udhaar me jayega',
                      style: TextStyle(color: ThemeManager.palette.red, fontSize: 11.5, fontWeight: FontWeight.bold)),
                ),
            ],
          ),
        ),
        summaryCard(Loc.t('Due Amount', 'باقی رقم'), 'Rs ${_fmtMoney(due)}', dueColor, 18),
      ],
    );
  }

  Widget _buildSaveBar() {
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
      color: ThemeManager.palette.bg,
      child: SafeArea(
        top: false,
        child: Row(
          children: [
            if (_isEdit && Session.isAdmin) ...[
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: ThemeManager.palette.red,
                  side: BorderSide(color: ThemeManager.palette.red),
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                ),
                onPressed: _saving ? null : _deletePurchase,
                icon: const Icon(Icons.delete_outline),
                label: Text(Loc.t('Delete', 'ڈیلیٹ')),
              ),
              const SizedBox(width: 12),
            ],
            Expanded(
              child: _kButton(
                _saving
                    ? 'SAVING…'
                    : (_isEdit ? Loc.t('UPDATE PURCHASE', 'خریداری اپ ڈیٹ کریں') : Loc.t('SAVE PURCHASE', 'خریداری محفوظ کریں')),
                _kBlue,
                _saving ? () {} : _save,
                vPad: 18,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
