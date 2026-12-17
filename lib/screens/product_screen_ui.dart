part of 'product_screen.dart';

// _ProductScreenState ka hissa — product_screen.dart se alag kiya (sirf jagah badli, code wahi; setState => _set).

extension _ProductScreenUi on _ProductScreenState {
  Widget _buildTitleRow() {
    final isEditing = _editing != null;
    return Row(
      children: [
        Expanded(
          child: Row(children: [
            Icon(isEditing ? Icons.edit_outlined : Icons.add_circle_outline_rounded,
                size: 19, color: ThemeManager.palette.teal),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                isEditing
                    ? Loc.t('Editing: ${_editing!.name}', 'ترمیم: ${_editing!.name}')
                    : Loc.t('New Product', 'نیا پروڈکٹ'),
                style: TextStyle(color: ThemeManager.palette.teal, fontSize: 14, fontWeight: FontWeight.bold),
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ]),
        ),
        if (isEditing) ...[
          GradientButton(
            label: Loc.t('Delete', 'حذف کریں'),
            emoji: '🗑️',
            start: ThemeManager.palette.red,
            end: ThemeManager.palette.redDark,
            onTap: () => _confirmDelete(_editing!),
          ),
          const SizedBox(width: 8),
          GestureDetector(
            onTap: _clearForm,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
              decoration: BoxDecoration(color: ThemeManager.palette.textMuted, borderRadius: BorderRadius.circular(30)),
              child: EmojiLabel(Loc.t('✕  Cancel Edit', '✕  ترمیم منسوخ'), style: TextStyle(color: Colors.white, fontSize: 12.5, fontWeight: FontWeight.bold)),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildNameCard() {
    return PremiumCard(
      accentTop: ThemeManager.palette.teal,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionLabel(emoji: '🏷️', label: Loc.t('Product Name', 'پروڈکٹ کا نام'), accent: ThemeManager.palette.teal),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            decoration: BoxDecoration(
              color: ThemeManager.palette.fieldFill,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: ThemeManager.palette.border, width: 1.2),
            ),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _nameCtrl,
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: ThemeManager.palette.textDark),
                    decoration: InputDecoration(
                      hintText: Loc.t('Product Name', 'پروڈکٹ کا نام'),
                      hintStyle: TextStyle(color: ThemeManager.palette.textMuted, fontWeight: FontWeight.normal),
                      border: InputBorder.none,
                      isDense: true,
                    ),
                  ),
                ),
                GradientButton(
                  label: Loc.t('Select Unit', 'یونٹ منتخب کریں'),
                  emoji: '📏',
                  start: AppBrand.primary,
                  end: AppBrand.primaryDeep,
                  onTap: _openUnitDialog,
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _tagCtrl,
            decoration: InputDecoration(
              hintText: Loc.t('English search tag / barcode (optional) — e.g. Aloo Bukhara',
                  'انگریزی سرچ ٹیگ / بارکوڈ (اختیاری) — مثلاً Aloo Bukhara'),
              hintStyle: TextStyle(color: ThemeManager.palette.textMuted, fontSize: 12.5),
              // Company ka barcode scan karke tag mein daal do — Sale / Purchase mein scan se yahi item aaye.
              suffixIcon: BarcodeScan.button(context, (code) => _set(() => _tagCtrl.text = addCodeToTag(_tagCtrl.text, code))),
              filled: true,
              fillColor: ThemeManager.palette.fieldFill,
              isDense: true,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: ThemeManager.palette.border)),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCategoryCard() {
    return PremiumCard(
      accentTop: ThemeManager.palette.purple,
      child: StreamBuilder<List<models.Category>>(
        stream: CategoryRepository.instance.watchAll(),
        builder: (context, snapshot) {
          final categories = snapshot.data ?? const <models.Category>[];
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SectionLabel(emoji: '🗂️', label: Loc.t('Category', 'کیٹیگری'), accent: ThemeManager.palette.purple),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                decoration: BoxDecoration(
                  color: ThemeManager.palette.fieldFill,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: ThemeManager.palette.border, width: 1.2),
                ),
                child: Autocomplete<String>(
                  optionsBuilder: (text) {
                    if (text.text.isEmpty) return categories.map((c) => c.name);
                    return categories.map((c) => c.name).where((n) => n.toLowerCase().contains(text.text.toLowerCase()));
                  },
                  onSelected: (v) => _categoryCtrl.text = v,
                  fieldViewBuilder: (context, controller, focusNode, onSubmit) {
                    controller.text = _categoryCtrl.text;
                    controller.addListener(() => _categoryCtrl.text = controller.text);
                    return TextField(
                      controller: controller,
                      focusNode: focusNode,
                      style: TextStyle(fontSize: 16, color: ThemeManager.palette.textDark),
                      decoration: InputDecoration(
                        hintText: Loc.t('Type or pick a category', 'کیٹیگری لکھیں یا چنیں'),
                        hintStyle: TextStyle(color: ThemeManager.palette.textMuted),
                        border: InputBorder.none,
                        isDense: true,
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(height: 10),
              GestureDetector(
                onTap: () => _promptAddCategory(categories),
                child: Padding(
                  padding: EdgeInsets.all(4),
                  child: EmojiLabel(Loc.t('✚  Add New Category', '✚  نئی کیٹیگری'), alignment: MainAxisAlignment.start, style: TextStyle(color: ThemeManager.palette.teal, fontSize: 12.5, fontWeight: FontWeight.bold)),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _promptAddCategory(List<models.Category> existing) async {
    final ctrl = TextEditingController();
    final value = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(Loc.t('New Category', 'نئی کیٹیگری')),
        content: TextField(controller: ctrl, autofocus: true),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(), child: Text(Loc.t('Cancel', 'منسوخ کریں'))),
          TextButton(onPressed: () => Navigator.of(ctx).pop(ctrl.text.trim()), child: Text(Loc.t('Add', 'شامل کریں'))),
        ],
      ),
    );
    if (value == null || value.isEmpty) return;
    await CategoryRepository.instance.insert(models.Category(value));
    _toast(Loc.t('Category added', 'کیٹیگری شامل ہو گئی'));
  }

  Widget _buildPricingCard() {
    return PremiumCard(
      accentTop: ThemeManager.palette.amber,
      child: StreamBuilder<List<models.UnitType>>(
        stream: UnitRepository.instance.watchAll(),
        builder: (context, snapshot) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SectionLabel(emoji: '💰', label: Loc.t('Pricing', 'قیمتیں'), accent: ThemeManager.palette.amber),
              PremiumLabeledField(emoji: '🛒', label: Loc.t('Purchase Rate', 'خریداری کی قیمت'), accent: ThemeManager.palette.amber, controller: _costCtrl),
              const SizedBox(height: 12),
              PremiumLabeledField(emoji: '📦', label: Loc.t('Wholesale Sale Rate', 'تھوک فروخت کی قیمت'), accent: ThemeManager.palette.blue, controller: _wholesaleCtrl),
              const SizedBox(height: 12),
              PremiumLabeledField(emoji: '🤝', label: Loc.t('Shopkeeper Rate (lowest margin, optional)', 'دکاندار قیمت (کم ترین مارجن، اختیاری)'), accent: ThemeManager.palette.blue, controller: _shopkeeperCtrl),
              const SizedBox(height: 12),
              PremiumLabeledField(emoji: '🏪', label: Loc.t('Retail Sale Rate', 'پرچون فروخت کی قیمت'), accent: ThemeManager.palette.teal, controller: _saleCtrl),
              const SizedBox(height: 12),
              PremiumLabeledField(emoji: '🧺', label: Loc.t('Bulk Rate (retail, optional)', 'بلک قیمت (پرچون، اختیاری)'), accent: ThemeManager.palette.blue, controller: _bulkPriceCtrl),
              const SizedBox(height: 12),
              PremiumLabeledField(emoji: '📏', label: Loc.t('Bulk Min Qty (main unit)', 'بلک کم از کم مقدار (مین یونٹ)'), accent: ThemeManager.palette.blue, controller: _bulkQtyCtrl),
              const SizedBox(height: 12),
              PremiumLabeledField(emoji: '📦', label: Loc.t('Wholesale Bulk Rate (optional)', 'تھوک بلک قیمت (اختیاری)'), accent: ThemeManager.palette.blue, controller: _wBulkPriceCtrl),
              const SizedBox(height: 12),
              PremiumLabeledField(emoji: '📏', label: Loc.t('Wholesale Bulk Min Qty (main unit)', 'تھوک بلک کم از کم مقدار (مین یونٹ)'), accent: ThemeManager.palette.blue, controller: _wBulkQtyCtrl),
              const SizedBox(height: 12),
              _buildOpeningStockRow(),
              if (_stockPreview.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 8, left: 6),
                  child: Text(_stockPreview, style: TextStyle(color: ThemeManager.palette.teal, fontSize: 11.5, fontWeight: FontWeight.bold)),
                ),
              if (_editing != null)
                Padding(
                  padding: EdgeInsets.only(top: 8, left: 6),
                  child: Text(
                    Loc.t('Stock is locked while editing — change it via Purchase/Sale instead.', 'ترمیم کے دوران اسٹاک لاک ہے — اسٹاک تبدیل کرنے کے لیے Purchase/Sale استعمال کریں۔'),
                    style: TextStyle(color: ThemeManager.palette.amber, fontSize: 11.5),
                  ),
                ),
              const SizedBox(height: 12),
              PremiumLabeledField(
                emoji: '⚠️',
                label: Loc.t('Reorder Level (smallest unit)', 'ری آرڈر لیول (سب سے چھوٹی یونٹ)'),
                accent: ThemeManager.palette.red,
                controller: _reorderCtrl,
              ),
              Padding(
                padding: EdgeInsets.only(top: 6, left: 6),
                child: Text(
                  Loc.t('Alert when stock falls to/below this many smallest units (e.g. pcs). Leave 0 for no alert.', 'جب اسٹاک اس تعداد (سب سے چھوٹی یونٹ) تک یا کم ہو جائے تو الرٹ کریں۔ الرٹ نہ چاہیے تو 0 رہنے دیں۔'),
                  style: TextStyle(color: ThemeManager.palette.textMuted, fontSize: 11.5),
                ),
              ),
              const SizedBox(height: 12),
              _expiryField(),
            ],
          );
        },
      ),
    );
  }

  Widget _buildOpeningStockRow() {
    final options = _currentUnitOptions();
    final dropdownValue = options.contains(_openingStockUnit) ? _openingStockUnit : options.first;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
      decoration: BoxDecoration(
        color: ThemeManager.palette.fieldFill,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: ThemeManager.palette.border, width: 1.2),
      ),
      child: Row(
        children: [
          BadgeIcon(emoji: '🔢', color: ThemeManager.palette.navyInk),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(Loc.t('OPENING STOCK', 'ابتدائی اسٹاک'), style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.bold, color: ThemeManager.palette.navyInk, letterSpacing: 0.3)),
                TextField(
                  controller: _stockCtrl,
                  enabled: _editing == null,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  onChanged: (_) => _set(() {}),
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: ThemeManager.palette.textDark),
                  decoration: InputDecoration(hintText: '0', hintStyle: TextStyle(color: ThemeManager.palette.textMuted), border: InputBorder.none, isDense: true, contentPadding: EdgeInsets.zero),
                ),
              ],
            ),
          ),
          DropdownButton<String>(
            value: dropdownValue,
            underline: const SizedBox.shrink(),
            items: options.map((o) => DropdownMenuItem(value: o, child: Text(o))).toList(),
            onChanged: _editing != null
                ? null
                : (v) {
                    if (v != null) _set(() => _openingStockUnit = v);
                  },
          ),
        ],
      ),
    );
  }

  Widget _buildProductsSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 4),
        SectionLabel(emoji: '🗃️', label: Loc.t('Products', 'پروڈکٹس'), accent: ThemeManager.palette.navyInk),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 4),
          margin: const EdgeInsets.only(bottom: 14),
          decoration: BoxDecoration(
            color: ThemeManager.palette.cardWhite,
            borderRadius: BorderRadius.circular(30),
            border: Border.all(color: ThemeManager.palette.border, width: 1.2),
            boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.04), blurRadius: 4, offset: const Offset(0, 1))],
          ),
          child: Row(
            children: [
              Padding(
                padding: const EdgeInsetsDirectional.only(end: 8),
                child: Icon(Icons.search_rounded, size: 20, color: ThemeManager.palette.textMuted),
              ),
              Expanded(
                child: TextField(
                  controller: _searchCtrl,
                  onChanged: (v) => _set(() => _search = v),
                  decoration: InputDecoration(
                    hintText: Loc.t('Search products by name or category…', 'نام یا کیٹیگری سے پروڈکٹ تلاش کریں…'),
                    hintStyle: TextStyle(color: ThemeManager.palette.textMuted, fontSize: 14),
                    border: InputBorder.none,
                    isDense: true,
                  ),
                ),
              ),
              // Mic: bola hua naam (miqdaar / "kilo" wagera nikal kar) search mein.
              if (_search.isEmpty && VoiceInput.supported)
                VoiceInput.searchMic(context, _searchCtrl, onChanged: (q) => _set(() => _search = q)) ??
                    const SizedBox.shrink(),
              if (_search.isNotEmpty)
                GestureDetector(
                  onTap: () => _set(() {
                    _searchCtrl.clear();
                    _search = '';
                  }),
                  child: Padding(
                    padding: EdgeInsets.all(8),
                    child: Icon(Icons.close_rounded, size: 18, color: ThemeManager.palette.textMuted),
                  ),
                ),
            ],
          ),
        ),
        StreamBuilder<List<Product>>(
          stream: ProductRepository.instance.watchAll(),
          builder: (context, snapshot) {
            final all = snapshot.data ?? const <Product>[];
            final list = _filter(all);
            if (list.isEmpty) {
              return Container(
                padding: const EdgeInsets.symmetric(vertical: 30),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: ThemeManager.palette.cardWhite,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: ThemeManager.palette.border, width: 1.2),
                ),
                child: Column(
                  children: [
                    Icon(Icons.search_off_rounded, size: 34, color: ThemeManager.palette.textMuted),
                    SizedBox(height: 10),
                    Text(Loc.t('No matching products', 'کوئی مماثل پروڈکٹ نہیں ملی'), style: TextStyle(color: ThemeManager.palette.textMuted, fontSize: 12.5)),
                  ],
                ),
              );
            }
            return Column(
              children: list.map((p) => _ProductCard(
                    product: p,
                    isJustSaved: p.barcode == _justSavedBarcode,
                    onEdit: () => _loadForEdit(p),
                    onDelete: () => _confirmDelete(p),
                  )).toList(),
            );
          },
        ),
        const SizedBox(height: 24),
      ],
    );
  }

  Widget _buildSaveBar() {
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
      decoration: BoxDecoration(
        color: ThemeManager.palette.cardWhite,
        boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.08), blurRadius: 10, offset: const Offset(0, -3))],
      ),
      child: SafeArea(
        top: false,
        child: SizedBox(
          width: double.infinity,
          child: GradientButton(
            label: _editing != null
                ? Loc.t('UPDATE PRODUCT', 'پروڈکٹ اپ ڈیٹ کریں')
                : Loc.t('SAVE PRODUCT', 'پروڈکٹ محفوظ کریں'),
            emoji: '💾',
            start: ThemeManager.palette.navy,
            end: ThemeManager.palette.navyLight,
            radius: 16,
            padding: const EdgeInsets.symmetric(vertical: 18),
            onTap: _save,
          ),
        ),
      ),
    );
  }
}
