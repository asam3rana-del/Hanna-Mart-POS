part of 'sale_screen.dart';

// _SaleScreenState ka hissa — sale_screen.dart se alag kiya (sirf jagah badli, code wahi; setState => _set).
extension _SaleUi on _SaleScreenState {
  Widget _softCard({required Widget child, EdgeInsets? padding, double radius = 14, EdgeInsets? margin}) => Container(
        margin: margin ?? const EdgeInsets.only(bottom: 14),
        padding: padding,
        decoration: BoxDecoration(
          color: ThemeManager.palette.cardWhite,
          borderRadius: BorderRadius.circular(radius),
          border: Border.all(color: ThemeManager.palette.border),
          boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.06), blurRadius: 3, offset: const Offset(0, 1))],
        ),
        child: child,
      );

  /// Kotlin header: title + subtitle left; white "Quick Sale" / "History" pills and a round ⋮ menu right.
  Widget _buildSaleHeader() {
    // Ultra premium: Purchase jaisi patti (navy + sunehra kinara + sheeshe wale sunehre button).
    Widget chip(String label, VoidCallback onTap) => AppBrand.headerChip(label, onTap);
    final returned = _originalSale?.status == 'returned';
    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.fromLTRB(18, 16, 12, 16),
      decoration: AppBrand.header(),
      child: Row(
        children: [
          const DesktopBackButton(), // PC: wapas (phone par system back)
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(_isEdit ? Loc.t('Edit Sale', 'سیل میں ترمیم') : Loc.t('New Sale', 'نئی سیل'),
                    style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.bold)),
                const SizedBox(height: 4),
                Text(
                    _isEdit
                        ? 'Invoice ${widget.editInvoice}'
                        : (DesktopPrefs.wide(MediaQuery.of(context).size.width)
                            ? '${_firmName.toUpperCase()}  ·  RETAIL · WHOLESALE BILLING'
                            : 'RETAIL · WHOLESALE BILLING'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: AppBrand.headerSub, fontSize: 10.5, fontWeight: FontWeight.bold, letterSpacing: 0.8)),
              ],
            ),
          ),
          // Tang phone / bara text / Urdu: buttons jagah se bahar na niklein (smoke test ne 8px overflow pakra) —
          // zaroorat ho to thore chhote ho jate hain.
          Flexible(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerRight,
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                if (!_isEdit) ...[chip(Loc.t('Quick Sale', 'فوری سیل'), _openQuickSale), const SizedBox(width: 8)],
                chip(Loc.t('History', 'ہسٹری'),
                    () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const SaleHistoryScreen()))),
              ]),
            ),
          ),
          const SizedBox(width: 6),
          PopupMenuButton<String>(
            tooltip: '',
            color: Colors.white,
            icon: Container(
              width: 34,
              height: 34,
              decoration: const BoxDecoration(color: Color(0x22FFFFFF), shape: BoxShape.circle),
              child: const Icon(Icons.more_vert, color: Colors.white, size: 20),
            ),
            onSelected: (v) {
              switch (v) {
                case 'print':
                case 'share':
                  _printCurrent();
                case 'return':
                  if (!_saving) _returnSale();
                case 'delete':
                  if (!_saving) _deleteSale();
              }
            },
            itemBuilder: (_) => [
              PopupMenuItem(value: 'print', child: Text(Loc.t('Print', 'پرنٹ'))),
              PopupMenuItem(value: 'share', child: Text(Loc.t('Share', 'شیئر کریں'))),
              if (_isEdit && !returned) PopupMenuItem(value: 'return', child: Text(Loc.t('Return', 'واپس'))),
              if (_isEdit) PopupMenuItem(value: 'delete', child: Text(Loc.t('Delete', 'حذف'))),
            ],
          ),
        ],
      ),
    );
  }

  Widget _holdRecallCard(String label, IconData icon, VoidCallback onTap, {required bool left}) => Expanded(
        child: Padding(
          padding: EdgeInsets.only(left: left ? 0 : 6, right: left ? 6 : 0),
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: onTap,
            child: _softCard(
              margin: EdgeInsets.zero,
              padding: const EdgeInsets.symmetric(vertical: 20),
              child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                Icon(icon, size: 20, color: AppBrand.ink),
                const SizedBox(width: 8),
                Text(label, style: TextStyle(color: AppBrand.ink, fontSize: 14, fontWeight: FontWeight.bold)),
              ]),
            ),
          ),
        ),
      );

  /// Estimate / Order kabhi kabhi chahiye — is liye chhota gol button (Hold / Recall jitna bara nahi). Menu:
  /// estimate, order + advance, estimates ki list, dene baqi orders (_estimateAction).
  Widget _estimateMini() {
    final pal = ThemeManager.palette;
    return Tooltip(
      message: Loc.t('Estimate / Order + advance', 'تخمینہ / آرڈر + ایڈوانس'),
      child: Semantics(
        button: true,
        label: Loc.t('Estimate', 'تخمینہ'),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: _estimateAction,
          child: Container(
            width: 46,
            height: 46,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: pal.cardWhite,
              border: Border.all(color: pal.border),
            ),
            child: Icon(Icons.request_quote_outlined, size: 21, color: pal.textMuted),
          ),
        ),
      ),
    );
  }

  Widget _buildActionRow() {
    final wideScreen = MediaQuery.of(context).size.width >= 700;
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (wideScreen) _shortcutHint(),
          if (!_isEdit)
            Row(children: [
              _holdRecallCard(Loc.t('Hold', 'روکیں'), Icons.pause_circle_outline_rounded, _holdBill, left: true),
              _holdRecallCard(Loc.t('Recall', 'واپس لائیں'), Icons.history_rounded, _openRecall, left: false),
              const SizedBox(width: 8),
              _estimateMini(),
            ]),
        ],
      ),
    );
  }

  Widget _shortcutHint() => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Text(
          'F2 Item · F3 Customer · F4 Discount · F6 Paid · F7 Retail/Wholesale · F8 Rs · F9/Ctrl+S Save · Ctrl+H Hold · Ctrl+R Recall · Ctrl+Q Quick · Esc Clear',
          style: TextStyle(fontSize: 11.5, color: ThemeManager.palette.textMuted),
        ),
      );

  /// PC: date + Hold / Recall ek hi patli line mein (mobile ke bare Hold/Recall dabbon ki jagah).
  Widget _buildDesktopToolRow() {
    final pal = ThemeManager.palette;
    Widget btn(IconData icon, String label, VoidCallback onTap) => Padding(
          padding: const EdgeInsetsDirectional.only(start: 8, bottom: 14),
          child: OutlinedButton.icon(
            onPressed: onTap,
            icon: Icon(icon, size: 18, color: AppBrand.ink),
            label: Text(label, style: TextStyle(color: AppBrand.ink, fontWeight: FontWeight.bold)),
            style: OutlinedButton.styleFrom(
              backgroundColor: pal.cardWhite,
              side: BorderSide(color: pal.border),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            ),
          ),
        );
    return Row(children: [
      _datePill(),
      const Spacer(),
      if (!_isEdit) ...[
        btn(Icons.pause_circle_outline, Loc.t('Hold', 'روکیں'), _holdBill),
        btn(Icons.restore, Loc.t('Recall', 'واپس لائیں'), _openRecall),
        Padding(padding: const EdgeInsetsDirectional.only(start: 8, bottom: 14), child: _estimateMini()),
      ],
    ]);
  }

  Widget _buildFirmCard() => _softCard(
        radius: 18,
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
        child: Column(children: [
          Text(Loc.t('Firm Name', 'فرم کا نام').toUpperCase(),
              style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.bold, letterSpacing: 0.5, color: ThemeManager.palette.textMuted)),
          const SizedBox(height: 2),
          Text(_firmName, style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: ThemeManager.palette.textDark)),
        ]),
      );

  Widget _buildTopRow() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Align(alignment: Alignment.centerLeft, child: _datePill()),
      ],
    );
  }

  Widget _datePill() {
    final pal = ThemeManager.palette;
    return InkWell(
      borderRadius: BorderRadius.circular(30),
      onTap: _pickDate,
      child: _softCard(
        radius: 30,
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(Icons.calendar_today_outlined, size: 20, color: pal.textDark),
          const SizedBox(width: 8),
          Text(DateFormat('dd/MM/yyyy').format(_saleDate),
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: pal.textDark)),
          Text('  ›', style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: AppBrand.ink)),
        ]),
      ),
    );
  }

  Widget _buildSaleTypeCard() {
    final pal = ThemeManager.palette;
    return _softCard(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(Loc.t('Sale Type', 'سیل کی قسم').toUpperCase(),
              style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold, letterSpacing: 0.5, color: pal.textMuted)),
          DropdownButtonHideUnderline(
            child: DropdownButton<int>(
              key: _saleTypeKey,
              isExpanded: true,
              value: _isShopkeeper ? 2 : (_isWholesale ? 1 : 0),
              style: TextStyle(fontSize: 19, color: pal.textDark),
              items: [
                DropdownMenuItem(value: 0, child: Text(Loc.t('Retail', 'ریٹیل'))),
                DropdownMenuItem(value: 1, child: Text(Loc.t('Wholesale', 'ہول سیل'))),
                DropdownMenuItem(value: 2, child: Text(Loc.t('Shopkeeper', 'دکاندار'))),
              ],
              onChanged: (v) {
                if (v == null) return;
                _onSaleTypeChanged(v);
                // Kotlin: sale type chunte hi Item Name par cursor + keyboard — aur Add Item card (Add to Bill
                // samet) upar scroll ho kar poora nazar aaye.
                _focus(_itemFocus);
                _revealItemEntry();
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _fieldBox({required Widget child}) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        decoration: BoxDecoration(color: ThemeManager.palette.fieldFill, borderRadius: BorderRadius.circular(16), border: Border.all(color: ThemeManager.palette.border)),
        child: child,
      );

  /// Customer card ko GlobalKey — customer likhte waqt card screen ke upar aa jaye (neeche Sale Type +
  /// Add Item nazar aayen).
  Widget _buildCustomerCard() => KeyedSubtree(key: _customerCardKey, child: _buildCustomerCardBody());

  Widget _buildCustomerCardBody() {
    return _softCard(
      radius: 18,
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(Loc.t('Customer', 'کسٹمر').toUpperCase(),
                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold, letterSpacing: 0.5, color: ThemeManager.palette.textMuted)),
          ),
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: _fieldBox(
                  child: LayoutBuilder(builder: (context, fieldBox) => RawAutocomplete<String>(
                    textEditingController: _customerCtrl,
                    focusNode: _customerFocus,
                    onSelected: (_) {
                      _suggestCustomerRate();
                      _afterCustomerChosen();
                    },
                    optionsBuilder: (text) {
                      final q = text.text.trim().toLowerCase();
                      final names = _customers.map((c) => c.name);
                      if (q.isEmpty) return names;
                      return names.where((n) => n.toLowerCase().contains(q));
                    },
                    fieldViewBuilder: (context, controller, focusNode, onSubmit) => TextField(
                      controller: controller,
                      focusNode: focusNode,
                      // Customer badla => pichle customer ke "kis ke liye" naam hata do (chunne par naye aate hain).
                      onChanged: (_) => _set(() => _forWhomNames = const []),
                      onEditingComplete: () {},
                      onSubmitted: (_) {
                        // Khali = walk-in (pehla customer na chunein); warna highlighted chunein.
                        if (_customerCtrl.text.trim().isNotEmpty) onSubmit();
                        _afterCustomerChosen();
                      },
                      decoration: InputDecoration(hintText: Loc.t('Customer Name (Walk-in)', 'کسٹمر کا نام (واک ان)'), border: InputBorder.none, isDense: true),
                    ),
                    optionsViewBuilder: (context, onSelected, options) =>
                        autocompleteOptionsView<String>(context, onSelected, options, (o) => o, maxWidth: fieldBox.maxWidth),
                  )),
                ),
              ),
              const SizedBox(width: 8),
              IconButton.filled(
                tooltip: Loc.t('New customer', 'نیا کسٹمر'),
                style: IconButton.styleFrom(backgroundColor: AppBrand.secondary, foregroundColor: Colors.white),
                icon: const Icon(Icons.add),
                onPressed: _promptAddCustomer,
              ),
            ],
          ),
          _buildCustomerDue(),
          _buildForWhom(),
        ],
      ),
    );
  }

  /// Customer ka baqaya + "Payment lein" button (sirf jab uska baqaya baqi ho).
  Widget _buildCustomerDue() {
    final r = _currentCustomerRow();
    if (r == null || r.closing <= 0.009) return const SizedBox.shrink();
    final pal = ThemeManager.palette;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Row(children: [
        Expanded(
          child: Text(
            '${Loc.t('Balance', 'بقایا')}: Rs ${formatRound(r.closing)}',
            style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: pal.flatCoralFg),
          ),
        ),
        TextButton.icon(
          onPressed: () => _receivePaymentFromCustomer(r),
          icon: const Icon(Icons.south_west, size: 16),
          label: Text(Loc.t('Receive Payment', 'ادائیگی لیں')),
        ),
      ]),
    );
  }

  /// Chuna hua customer (naam se).
  Customer? get _selectedCustomer {
    final n = _customerCtrl.text.trim().toLowerCase();
    if (n.isEmpty) return null;
    for (final c in _customers) {
      if (c.name.trim().toLowerCase() == n) return c;
    }
    return null;
  }

  /// Naya naam likh kar customer ki list mein mehfooz karo aur chun lo.
  Future<void> _addForWhomName(Customer c) async {
    final ctrl = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(Loc.t('New name for ${c.name}', '${c.name} کے لیے نیا نام')),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          textCapitalization: TextCapitalization.words,
          decoration: InputDecoration(hintText: Loc.t('e.g. Ahmed wedding', 'جیسے احمد شادی')),
          onSubmitted: (v) => Navigator.pop(ctx, v.trim()),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(Loc.t('Cancel', 'منسوخ'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, ctrl.text.trim()), child: Text(Loc.t('Add', 'شامل کریں'))),
        ],
      ),
    );
    if (name == null || name.isEmpty || !mounted || c.id == null) return;
    try {
      await PartyRepository.instance.setCustomerSubAccounts(c.id!, addSubAccount((_selectedCustomer ?? c).subAccounts, name));
    } catch (e) {
      _toast('$e');
    }
    if (!mounted) return;
    _set(() => _forWhomCtrl.text = name.replaceAll(RegExp(r'\s+'), ' '));
  }

  /// "Kis ke liye": SIRF un customers par jin ka naam-war khata chalu hai (cook / caterer — customer edit mein
  /// switch). Mehfooz naam chips mein; "+ Naya naam" se list mein judta hai. Aam customer par kuch nahi dikhta.
  Widget _buildForWhom() {
    final c = _selectedCustomer;
    final on = c != null && subAccountsOn(c.subAccounts);
    final current = _forWhomCtrl.text.trim();
    if (!on && current.isEmpty) return const SizedBox.shrink();
    final pal = ThemeManager.palette;
    final names = mergeNames(c == null ? const [] : subAccountNames(c.subAccounts), _forWhomNames);
    final cur = current.toLowerCase();
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(Loc.t('For whom?', 'کس کے لیے؟'),
            style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold, color: pal.textMuted)),
        const SizedBox(height: 6),
        Wrap(spacing: 6, runSpacing: 6, children: [
          ChoiceChip(
            label: Text(Loc.t('Self', 'خود')),
            selected: current.isEmpty,
            onSelected: (_) => _set(_forWhomCtrl.clear),
          ),
          if (current.isNotEmpty && !names.any((n) => n.toLowerCase() == cur))
            ChoiceChip(label: Text(current), selected: true, onSelected: (_) {}),
          for (final n in names)
            ChoiceChip(
              label: Text(n),
              selected: n.toLowerCase() == cur,
              selectedColor: pal.navyInk.withValues(alpha: 0.15),
              onSelected: (_) => _set(() => _forWhomCtrl.text = n),
            ),
          if (on)
            ActionChip(
              avatar: const Icon(Icons.add, size: 18),
              label: Text(Loc.t('New name', 'نیا نام')),
              onPressed: () => _addForWhomName(c),
            ),
        ]),
      ]),
    );
  }

  /// "1 Carton = 12 Dozen • 1 Dozen = 12 Pcs" line under the unit picker.
  String _conversionInfo(Product p) {
    final choices = saleUnitChoices(p);
    final parts = <String>[];
    if (choices.length > 1 && p.secondaryUnitQty > 0) {
      parts.add('1 ${p.unit} = ${formatQty(p.secondaryUnitQty)} ${p.secondaryUnit}');
    }
    if (choices.length > 2 && p.tertiaryUnitQty > 0) {
      parts.add('1 ${p.secondaryUnit} = ${formatQty(p.tertiaryUnitQty)} ${p.tertiaryUnit}');
    }
    return parts.join('   •   ');
  }

  Widget _buildMarginWarning() {
    final p = _pickedProduct;
    if (p == null) return const SizedBox.shrink();
    final unit = _selectedUnit.isEmpty ? p.unit : _selectedUnit;
    final price = double.tryParse(_priceCtrl.text.trim()) ?? 0.0;
    final m = marginFor(p, price, unit, lastBuyCost: _lastBuyCost);
    if (m.level == MarginLevel.none) return const SizedBox.shrink();

    // Cost figures are admin/manager only; a cashier still gets the loss
    // warning (same protection) but never sees the cost or margin numbers.
    final showFigures = Session.isAdminOrManager;
    late final String text;
    late final Color color;
    switch (m.level) {
      case MarginLevel.loss:
        color = ThemeManager.palette.red;
        text = showFigures
            ? Loc.t('⚠ Loss! Sale rate ≤ Cost (Rs ${m.costInUnit.toStringAsFixed(2)})',
                '⚠ نقصان! سیل ریٹ لاگت (روپے ${m.costInUnit.toStringAsFixed(2)}) کے برابر یا کم ہے')
            : Loc.t('⚠ Loss! Rate is too low', '⚠ نقصان! ریٹ بہت کم ہے');
        break;
      case MarginLevel.low:
        color = ThemeManager.palette.amber;
        text = showFigures
            ? Loc.t('⚠ Low margin: Rs ${m.margin.toStringAsFixed(2)} (${m.marginPct.toStringAsFixed(1)}%) vs Cost Rs ${m.costInUnit.toStringAsFixed(2)}',
                '⚠ کم منافع: روپے ${m.margin.toStringAsFixed(2)} (${m.marginPct.toStringAsFixed(1)}%) بمقابلہ لاگت روپے ${m.costInUnit.toStringAsFixed(2)}')
            : Loc.t('⚠ Low margin', '⚠ کم منافع');
        break;
      default:
        if (!showFigures) return const SizedBox.shrink();
        color = ThemeManager.palette.teal;
        text = Loc.t('Margin: Rs ${m.margin.toStringAsFixed(2)} (${m.marginPct.toStringAsFixed(1)}%) vs Cost Rs ${m.costInUnit.toStringAsFixed(2)}',
            'منافع: روپے ${m.margin.toStringAsFixed(2)} (${m.marginPct.toStringAsFixed(1)}%) بمقابلہ لاگت روپے ${m.costInUnit.toStringAsFixed(2)}');
    }
    return Padding(
      padding: const EdgeInsets.only(top: 8, left: 4),
      child: Text(text, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold, color: color)),
    );
  }

  /// "Total Amount: Rs 500" — in Rs mode also the qty that amount buys.
  String _itemTotalText(double qty, double price, String unit) {
    if (_qtyIsAmountMode) {
      final amount = double.tryParse(_qtyCtrl.text.trim()) ?? 0.0;
      final derived = qtyFromAmount(amount, price);
      if (derived != null) {
        return '≈ ${formatQty(derived)} $unit   •   Total Amount: Rs ${amount.round()}';
      }
      return 'Total Amount: Rs 0';
    }
    return 'Total Amount: Rs ${(qty * price).round()}';
  }

  /// Urdu/Arabic harf ho to RTL (text right par), warna app ki zabaan ke mutabiq.
  TextDirection _nameDirection(String text) {
    final rtl = RegExp(r'[\u0590-\u08FF\uFB1D-\uFDFF\uFE70-\uFEFF]');
    final latin = RegExp(r'[A-Za-z]');
    for (final r in text.runes) {
      final ch = String.fromCharCode(r);
      if (rtl.hasMatch(ch)) return TextDirection.rtl;
      if (latin.hasMatch(ch)) return TextDirection.ltr;
    }
    return Loc.isUrdu ? TextDirection.rtl : TextDirection.ltr;
  }

  /// Add Item card ko GlobalKey deta hai taake keyboard khulne par use poora (rate + Add to Bill samet) dikhaya ja sake.
  Widget _buildItemEntryCard() => KeyedSubtree(key: _itemEntryKey, child: _buildItemEntryCardBody());

  Widget _buildItemEntryCardBody() {
    final picked = _pickedProduct;
    final unitOptions = picked != null ? saleUnitChoices(picked) : <String>['pcs'];
    final unitValue = unitOptions.contains(_selectedUnit) ? _selectedUnit : unitOptions.first;
    final qty = double.tryParse(_qtyCtrl.text.trim()) ?? 0.0;
    final price = double.tryParse(_priceCtrl.text.trim()) ?? 0.0;

    return PremiumCard(
      accentTop: AppBrand.primary,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionLabel(
            emoji: '➕',
            label: 'Add Item',
            accent: AppBrand.ink,
            // Barcode se seedha bill mein: har scan = 1 qty add, camera agle item ke liye khula rehta hai.
            trailing: BarcodeScan.supported
                ? FilledButton.tonalIcon(
                    onPressed: _scanAndAdd,
                    icon: const Icon(Icons.qr_code_scanner, size: 18),
                    label: Text(Loc.t('Scan', 'اسکین')),
                    style: FilledButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                    ),
                  )
                : null,
          ),
          _fieldBox(
            child: LayoutBuilder(builder: (context, fieldBox) => RawAutocomplete<Product>(
              textEditingController: _itemCtrl,
              focusNode: _itemFocus,
              displayStringForOption: (p) => p.name,
              optionsBuilder: (text) {
                if (text.text.trim().isEmpty) return const Iterable<Product>.empty();
                return _products.where((p) => p.matchesQuery(text.text));
              },
              onSelected: _onProductPicked,
              fieldViewBuilder: (context, controller, focusNode, onSubmit) => ValueListenableBuilder<TextEditingValue>(
                valueListenable: controller,
                builder: (context, value, _) => TextField(
                controller: controller,
                focusNode: focusNode,
                textDirection: _nameDirection(value.text),
                textAlign: _nameDirection(value.text) == TextDirection.rtl ? TextAlign.right : TextAlign.left,
                onChanged: (v) {
                  // Typing a different name drops the previous pick.
                  final pp = _pickedProduct;
                  if (pp != null && pp.name != v) {
                    _set(() {
                      _pickedProduct = null;
                      _selectedUnit = '';
                      _lastMainPrice = 0.0;
                      _customerRateName = null;
                      _customerRateSkipNote = null;
      _customerRateSkipNote = null;
                    });
                  }
                },
                onEditingComplete: () {},
                onSubmitted: (_) {
                  final t = _itemCtrl.text.trim();
                  if (t.isEmpty) {
                    // Khali Enter: items ho chuke -> Discount/Paid.
                    _focus(_lines.isNotEmpty ? _discountFocus : _itemFocus);
                    return;
                  }
                  if (_pickedProduct != null && _pickedProduct!.name == t) {
                    _focus(_qtyFocus);
                    return;
                  }
                  // USB / Bluetooth scanner ne code likha (sticker ka ID ya Search Tag wala asal barcode).
                  final scanned = findProductByScan(_products, t);
                  if (scanned != null || _isScaleCode(t)) {
                    _onScanned(t);
                    return;
                  }
                  onSubmit(); // highlighted product chun lo (onSelected qty pe focus dega)
                  if (_pickedProduct == null) _focus(_itemFocus); // match nahi mila
                },
                decoration: InputDecoration(
                    hintText: 'Search a product to sell  (F2)',
                    border: InputBorder.none,
                    isDense: true,
                    suffixIcon: VoiceInput.withScan(
                        BarcodeScan.button(context, _onScanned),
                        VoiceInput.button(context, _onVoice, urdu: () => mostlyUrduNames(_products.map((x) => x.name))))),
                ),
              ),
              optionsViewBuilder: (context, onSelected, options) =>
                  autocompleteOptionsView<Product>(context, onSelected, options, (o) => o.name, maxWidth: fieldBox.maxWidth),
            )),
          ),
          if (picked != null)
            Padding(
              padding: const EdgeInsets.only(top: 8, left: 4),
              child: Text(
                'In stock: ${picked.formatStockBreakdown()}',
                style: TextStyle(fontSize: 11.5, color: ThemeManager.palette.textMuted),
              ),
            ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: PremiumLabeledField(
                  emoji: _qtyIsAmountMode ? '₨' : '🔢',
                  label: _qtyIsAmountMode ? Loc.t('Amount (Rs)', 'رقم (روپے)') : 'Quantity',
                  accent: AppBrand.ink,
                  controller: _qtyCtrl,
                  hint: _qtyIsAmountMode ? Loc.t('Amount in Rs', 'روپے میں رقم') : '0',
                  focusNode: _qtyFocus,
                  keepFocusOnSubmit: true,
                  onSubmitted: _onQtySubmitted,
                  onChanged: (_) => _set(_applyBulkRate),
                ),
              ),
              const SizedBox(width: 8),
              // "Rs" pill: type the rupee amount, qty is worked out from the rate.
              GestureDetector(
                onTap: _toggleAmountMode,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  decoration: BoxDecoration(
                    color: _qtyIsAmountMode ? AppBrand.primary : ThemeManager.palette.cardWhite,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: _qtyIsAmountMode ? AppBrand.primary : ThemeManager.palette.border),
                  ),
                  child: Text(
                    'Rs',
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      color: _qtyIsAmountMode ? AppBrand.onPrimary : ThemeManager.palette.textMuted,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                decoration: BoxDecoration(color: ThemeManager.palette.fieldFill, borderRadius: BorderRadius.circular(16), border: Border.all(color: ThemeManager.palette.border)),
                child: DropdownButton<String>(
                  value: unitValue,
                  underline: const SizedBox.shrink(),
                  items: unitOptions.map((u) => DropdownMenuItem(value: u, child: Text(u))).toList(),
                  onChanged: picked == null
                      ? null
                      : (v) {
                          if (v == null) return;
                          _set(() {
                            _selectedUnit = v;
                            _refillAutoPrice();
                          });
                        },
                ),
              ),
            ],
          ),
          if (picked != null && _conversionInfo(picked).isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8, left: 4),
              child: Text(_conversionInfo(picked), style: TextStyle(fontSize: 11.5, color: ThemeManager.palette.textMuted)),
            ),
          const SizedBox(height: 12),
          PremiumLabeledField(
            emoji: '💵',
            label: 'Unit Price (auto-filled, editable)',
            accent: AppBrand.ink,
            controller: _priceCtrl,
            focusNode: _priceFocus,
            keepFocusOnSubmit: true,
            onChanged: _onPriceChanged,
            // Enter = Add to Bill. Na ho paya to wahin focus rahe.
            onSubmitted: _submitItemEntry,
          ),
          if (_customerRateName != null)
            Padding(
              padding: const EdgeInsets.only(top: 8, left: 4),
              child: Text(
                Loc.t(
                  "$_customerRateName's usual rate applied: Rs ${price.toStringAsFixed(2)} / $unitValue",
                  '$_customerRateName کا معمول کا ریٹ لگا دیا گیا: روپے ${price.toStringAsFixed(2)} / $unitValue',
                ),
                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold, color: ThemeManager.palette.blue),
              ),
            ),
          if (_customerRateSkipNote != null)
            Padding(
              padding: const EdgeInsets.only(top: 8, left: 4),
              child: Text(
                _customerRateSkipNote!,
                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold, color: ThemeManager.palette.flatAmberFg),
              ),
            ),
          _buildMarginWarning(),
          Padding(
            padding: const EdgeInsets.only(top: 10, left: 4),
            child: Text(_itemTotalText(qty, price, unitValue),
                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold, color: ThemeManager.palette.textDark)),
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: GradientButton(
              label: _editingIndex != null ? Loc.t('UPDATE ITEM', 'آئٹم اپ ڈیٹ کریں') : 'Add to Bill',
              emoji: _editingIndex != null ? '✔' : '✚',
              start: _editingIndex != null ? AppBrand.primary : AppBrand.secondary,
              end: _editingIndex != null ? AppBrand.primaryDeep : AppBrand.secondaryDeep,
              padding: const EdgeInsets.symmetric(vertical: 14),
              onTap: _addLine,
            ),
          ),
          if (_editingIndex != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: TextButton(
                onPressed: _cancelLineEdit,
                child: Text(Loc.t('Cancel edit', 'ترمیم منسوخ کریں'), style: TextStyle(color: ThemeManager.palette.red)),
              ),
            ),
        ],
      ),
    );
  }

  /// Compact trigger (Kotlin `billedItemsTrigger`): the full list lives in a popup
  /// so the entry fields and totals stay on screen while items are added.
  Widget _buildLinesList({bool inline = false}) {
    if (inline) return _buildInlineLines();
    if (_lines.isEmpty) return const SizedBox.shrink();
    return PremiumCard(
      accentTop: AppBrand.primary,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: _openBilledItemsDialog,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(
            children: [
              Icon(Icons.receipt_long_outlined, size: 21, color: AppBrand.ink),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '${Loc.t('Billed Items', 'بل کردہ آئٹمز')}  (${_lines.length})  ·  Rs ${_subtotal.toStringAsFixed(0)}',
                  style: TextStyle(fontWeight: FontWeight.bold, color: ThemeManager.palette.navyInk),
                ),
              ),
              Icon(Icons.keyboard_arrow_down, color: ThemeManager.palette.navyInk),
            ],
          ),
        ),
      ),
    );
  }

  /// Tablet right pane: billed items always visible (Purchase ki tarah), apni scroll ke saath.
  Widget _buildInlineLines() {
    if (_lines.isEmpty) {
      return Padding(
        padding: const EdgeInsets.only(top: 40),
        child: Center(
          child: Text(Loc.t('No items added yet', 'ابھی تک کوئی آئٹم شامل نہیں'),
              style: TextStyle(color: ThemeManager.palette.textMuted)),
        ),
      );
    }
    return PremiumCard(
      accentTop: AppBrand.primary,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionLabel(
              emoji: '🧾',
              label: '${Loc.t('Billed Items', 'بل کردہ آئٹمز')} (${_lines.length})',
              accent: AppBrand.ink),
          for (var i = 0; i < _lines.length; i++)
            _billedLineTile(i, _lines[i], onEdit: () => _editLine(i), onDelete: () => _removeLine(i)),
        ],
      ),
    );
  }

  /// Kotlin `openBilledItemsDialog()`: closing it just returns to where the
  /// cashier was (no focus jump to Paid).
  Future<void> _openBilledItemsDialog() async {
    if (_lines.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(Loc.t('No items added yet', 'ابھی تک کوئی آئٹم شامل نہیں'))),
      );
      return;
    }
    await showDialog<void>(
      context: context,
      builder: (dialogCtx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          if (_lines.isEmpty) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (Navigator.of(dialogCtx).canPop()) Navigator.of(dialogCtx).pop();
            });
          }
          return AlertDialog(
            title: Text(Loc.t('Billed Items', 'بل کردہ آئٹمز')),
            contentPadding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            content: SizedBox(
              width: double.maxFinite,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (var i = 0; i < _lines.length; i++)
                      _billedLineTile(
                        i,
                        _lines[i],
                        onEdit: () {
                          Navigator.of(dialogCtx).pop();
                          _editLine(i); // refills the entry fields + scrolls up
                        },
                        onDelete: () {
                          _removeLine(i);
                          setDialogState(() {});
                        },
                      ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogCtx).pop(),
                child: Text(Loc.t('Close', 'بند کریں')),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _billedLineTile(int i, SaleLine line, {required VoidCallback onEdit, required VoidCallback onDelete}) {
    final beingEdited = _editingIndex == i;
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: beingEdited ? AppBrand.primary.withValues(alpha: 0.12) : ThemeManager.palette.fieldFill,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: beingEdited ? AppBrand.primary : ThemeManager.palette.border),
      ),
      child: Row(
        children: [
          Expanded(
            child: InkWell(
              onTap: onEdit,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(line.itemName, style: TextStyle(fontWeight: FontWeight.bold, color: ThemeManager.palette.textDark)),
                  Text('${formatQty(line.qty)} ${line.unit}  ×  ${formatAmount(line.unitPrice)}',
                      style: TextStyle(fontSize: 11.5, color: ThemeManager.palette.textMuted)),
                ],
              ),
            ),
          ),
          Text(formatRound(line.amount), style: TextStyle(fontWeight: FontWeight.bold, color: ThemeManager.palette.textDark)),
          IconButton(icon: Icon(Icons.edit, size: 18, color: AppBrand.ink), tooltip: 'Edit', onPressed: onEdit),
          IconButton(icon: Icon(Icons.close, size: 18, color: ThemeManager.palette.red), onPressed: onDelete),
        ],
      ),
    );
  }

  Widget _buildTotalsCard() {
    final totals = _totals;
    return PremiumCard(
      accentTop: AppBrand.primary,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionLabel(emoji: '💰', label: 'Billing', accent: AppBrand.ink),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(Loc.t('Subtotal', 'سب ٹوٹل'), style: TextStyle(color: ThemeManager.palette.textMuted)),
              Text(formatRound(totals.subtotal), style: TextStyle(fontWeight: FontWeight.bold, color: ThemeManager.palette.textDark)),
            ],
          ),
          ..._martTotalsRows(), // Mart: offers + loyalty points
          const SizedBox(height: 12),
          PremiumLabeledField(emoji: '➖', label: 'Discount', accent: AppBrand.ink, controller: _discountCtrl, focusNode: _discountFocus, onSubmitted: () => _focus(_paidFocus), onChanged: (_) => _set(() {})),
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(Loc.t('Total', 'ٹوٹل'), style: TextStyle(fontWeight: FontWeight.bold, color: ThemeManager.palette.textDark)),
              Text(totals.total.toStringAsFixed(0), style: TextStyle(fontWeight: FontWeight.bold, fontSize: 19, color: AppBrand.ink)),
            ],
          ),
          const SizedBox(height: 12),
          PremiumLabeledField(emoji: '💵', label: 'Paid Amount', accent: AppBrand.ink, controller: _paidCtrl, focusNode: _paidFocus, enabled: _splitPayments.isEmpty, onSubmitted: () { if (!_saving) _save(); }, onChanged: (_) => _set(() {})),
          const SizedBox(height: 8),
          if (_splitPayments.isEmpty)
            Row(
              children: [
                Expanded(
                  child: _fieldBox(
                    child: DropdownButton<String>(
                      isExpanded: true,
                      underline: const SizedBox.shrink(),
                      value: _paymentMethod,
                      items: [
                        DropdownMenuItem(value: 'Cash', child: Text(Loc.t('Cash', 'کیش'))),
                        DropdownMenuItem(value: 'Bank', child: Text(Loc.t('Bank', 'بینک'))),
                      ],
                      onChanged: (v) => _set(() => _paymentMethod = v ?? 'Cash'),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                // Lamba label (Urdu bhi) tang jagah par 2 line mein — pehle Row se bahar nikal jata tha
                // (smoke test: 415dp par 171px, tablet par bhi 28px overflow).
                Flexible(
                  child: TextButton(
                    onPressed: _openSplitPaymentDialog,
                    child: Text(
                      Loc.t('+ Split Payment (multiple methods)', '+ ادائیگی تقسیم کریں (ایک سے زیادہ طریقے)'),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                    ),
                  ),
                ),
              ],
            )
          else
            InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: () async {
                final remove = await showDialog<bool>(
                  context: context,
                  builder: (ctx) => AlertDialog(
                    title: Text(Loc.t('Remove Split Payment?', 'تقسیم شدہ ادائیگی ہٹائیں؟')),
                    actions: [
                      TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(Loc.t('Edit', 'ترمیم کریں'))),
                      FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(Loc.t('Remove', 'ہٹائیں'))),
                    ],
                  ),
                );
                if (remove == true) {
                  _clearSplitPayments();
                } else if (remove == false) {
                  await _openSplitPaymentDialog();
                }
              },
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
                child: Text(
                  '${Loc.t('Split', 'تقسیم')}: ${splitBreakdown(_splitPayments)}   ✕',
                  style: TextStyle(fontWeight: FontWeight.bold, color: ThemeManager.palette.navyInk, fontSize: 12.5),
                ),
              ),
            ),
          // Kotlin refreshDue(): Paid khali + total > 0 => "Paid khali hai - Rs X Udhaar jayega".
          if ((double.tryParse(_paidCtrl.text.trim()) ?? 0.0) <= 0.009 && _splitPayments.isEmpty && totals.total > 0)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text('⚠ Paid khali hai - Rs ${formatRound(totals.due)} Udhaar jayega',
                  style: TextStyle(color: ThemeManager.palette.red, fontSize: 11.5, fontWeight: FontWeight.bold)),
            ),
          // Bill se zyada diya: customer => purane khate mein (save par poochha jata hai); walk-in => wapas (change).
          if (!_isEdit)
            Builder(builder: (_) {
              final given = effectivePaidInput(_splitPayments, double.tryParse(_paidCtrl.text.trim()) ?? 0.0);
              final extra = given - totals.total;
              if (extra <= 0.009 || totals.total <= 0) return const SizedBox.shrink();
              final cust = _customerCtrl.text.trim().isNotEmpty;
              return Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  cust
                      ? Loc.t('Rs ${formatRound(extra)} extra — can go to old balance', 'Rs ${formatRound(extra)} زیادہ — پرانے کھاتے میں جمع ہو سکتے ہیں')
                      : Loc.t('Give change: Rs ${formatRound(extra)}', 'واپس دیں: Rs ${formatRound(extra)}'),
                  style: TextStyle(color: ThemeManager.palette.teal, fontSize: 12.5, fontWeight: FontWeight.bold),
                ),
              );
            }),
          if (totals.due > 0.009) _buildDueDateRow(),
          const SizedBox(height: 12),
          // Kotlin "DUE AMOUNT" card: hamesha dikhta hai; baqi ho to laal, warna hara.
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 16),
            decoration: BoxDecoration(
              color: ThemeManager.palette.fieldFill,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: ThemeManager.palette.border),
            ),
            child: Row(children: [
              Expanded(
                child: Text(Loc.t('Due Amount', 'باقی رقم').toUpperCase(),
                    style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold, letterSpacing: 0.5, color: ThemeManager.palette.textMuted)),
              ),
              Text('Rs ${formatRound(totals.due)}',
                  style: TextStyle(
                      fontSize: 19,
                      fontWeight: FontWeight.bold,
                      color: totals.due > 0.009 ? ThemeManager.palette.red : ThemeManager.palette.teal)),
            ]),
          ),
          if (totals.due > 0.009)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(Loc.t('Customer required for due amount', 'باقی رقم کے لیے کسٹمر ضروری ہے'),
                  style: TextStyle(color: ThemeManager.palette.red, fontSize: 12.5, fontWeight: FontWeight.bold)),
            ),
        ],
      ),
    );
  }

  Widget _buildSaveBar() {
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
      decoration: BoxDecoration(color: ThemeManager.palette.cardWhite, boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.08), blurRadius: 10, offset: const Offset(0, -3))]),
      child: SafeArea(
        top: false,
        child: SizedBox(
          width: double.infinity,
          child: GradientButton(
            label: _saving ? 'SAVING…' : (_isEdit ? Loc.t('UPDATE SALE', 'سیل اپ ڈیٹ کریں') : 'SAVE SALE'),
            emoji: '💾',
            start: AppBrand.primary,
            end: AppBrand.primaryDeep,
            radius: 16,
            padding: const EdgeInsets.symmetric(vertical: 18),
            onTap: _saving ? () {} : _save,
          ),
        ),
      ),
    );
  }
}
