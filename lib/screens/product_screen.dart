import 'package:flutter/material.dart';
import 'package:intl/intl.dart' show DateFormat;

import '../db/category_unit_repository.dart';
import '../db/product_repository.dart';
import '../models/category_unit.dart' as models;
import '../models/product.dart';
import '../utils/input_validation.dart';
import '../utils/ladder_rate_plan.dart';
import '../utils/expiry.dart';
import '../utils/loc.dart';
import '../utils/rate_list_export.dart';
import '../widgets/premium_header.dart';
import '../widgets/premium_widgets.dart';
import '../widgets/unit_dialog.dart';
import '../theme/theme_manager.dart';
import '../services/session.dart';
import '../widgets/role_guard.dart';
import '../services/barcode_scan.dart';
import '../services/voice_input.dart';
import '../utils/barcode_match.dart';
import '../widgets/app_ui.dart';
part 'product_card.dart';
part 'product_screen_ui.dart';

class ProductScreen extends StatefulWidget {
  /// Items screen se edit: is barcode ka product form mein khul jata hai
  /// (Kotlin ProductActivity.EXTRA_EDIT_BARCODE).
  final String? editBarcode;
  const ProductScreen({super.key, this.editBarcode});

  @override
  State<ProductScreen> createState() => _ProductScreenState();
}

class _ProductScreenState extends State<ProductScreen> {
  /// Part files (extension) se setState.
  void _set(VoidCallback fn) => setState(fn);

  final _nameCtrl = TextEditingController();
  final _categoryCtrl = TextEditingController();
  final _tagCtrl = TextEditingController();
  final _costCtrl = TextEditingController();
  final _wholesaleCtrl = TextEditingController();
  final _shopkeeperCtrl = TextEditingController();
  final _bulkPriceCtrl = TextEditingController();
  final _bulkQtyCtrl = TextEditingController();
  final _wBulkPriceCtrl = TextEditingController();
  final _wBulkQtyCtrl = TextEditingController();
  final _saleCtrl = TextEditingController();
  final _stockCtrl = TextEditingController();
  final _reorderCtrl = TextEditingController();
  /// products.expiry (`yyyy-MM-dd`, khali = nahi). Pehle form save par ye field mit jati thi (Product() mein nahi thi).
  String _expiry = '';
  final _searchCtrl = TextEditingController();

  String _primaryUnit = 'pcs';
  String _secondaryUnit = 'None';
  double _secondaryQty = 0.0;
  String _tertiaryUnit = 'None';
  double _tertiaryQty = 0.0;
  // Manual default-unit choices (-1 = Auto), set from the unit dialog.
  int _defaultUnitIndex = -1;
  int _quickSaleDefaultUnitIndex = -1;
  String _openingStockUnit = 'pcs';

  Product? _editing;
  String _search = '';
  bool _showList = false;
  String? _justSavedBarcode;

  @override
  void initState() {
    super.initState();
    final b = widget.editBarcode;
    if (b != null) {
      ProductRepository.instance.find(b).then((p) {
        if (p != null && mounted) _loadForEdit(p);
      });
    }
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _categoryCtrl.dispose();
    _tagCtrl.dispose();
    _costCtrl.dispose();
    _wholesaleCtrl.dispose();
    _shopkeeperCtrl.dispose();
    _bulkPriceCtrl.dispose();
    _bulkQtyCtrl.dispose();
    _wBulkPriceCtrl.dispose();
    _wBulkQtyCtrl.dispose();
    _saleCtrl.dispose();
    _stockCtrl.dispose();
    _reorderCtrl.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  // ---- Unit ladder helpers (mirrors draftProduct()/openingStockToSmallest()) ----

  Product _draftProduct({double stockValue = 0.0}) => Product(
        barcode: '',
        name: '',
        stock: stockValue,
        unit: _primaryUnit,
        secondaryUnit: _secondaryUnit == 'None' ? '' : _secondaryUnit,
        secondaryUnitQty: _secondaryQty,
        tertiaryUnit: _tertiaryUnit == 'None' ? '' : _tertiaryUnit,
        tertiaryUnitQty: _tertiaryQty,
      );

  double _openingStockToSmallest(double qty, String unit) {
    if (qty <= 0) return 0.0;
    return _draftProduct().toSmallestUnits(qty, unit);
  }

  List<String> _currentUnitOptions() {
    final result = <String>[_primaryUnit];
    if (_secondaryUnit != 'None' && _secondaryUnit.isNotEmpty && !result.contains(_secondaryUnit)) {
      result.add(_secondaryUnit);
    }
    if (_tertiaryUnit != 'None' && _tertiaryUnit.isNotEmpty && !result.contains(_tertiaryUnit)) {
      result.add(_tertiaryUnit);
    }
    return result;
  }

  String get _stockPreview {
    // Edit mode: stock field mein SMALLEST unit ki mehfooz ginti hoti hai — use dobara "naya qty"
    // samajh kar convert nahi karna (7000 gram ko 7000 Kg bana deta tha). Kotlin
    // updateOpeningStockPreview() jaisa: sirf asal maujooda stock dikhao.
    final existing = _editing;
    if (existing != null) {
      return Loc.t('Current stock: ${existing.formatStockBreakdown()}',
          'موجودہ اسٹاک: ${existing.formatStockBreakdown()}');
    }
    final q = double.tryParse(_stockCtrl.text.trim()) ?? 0.0;
    if (q <= 0) return '';
    final smallest = _openingStockToSmallest(q, _openingStockUnit);
    final draft = _draftProduct(stockValue: smallest);
    return Loc.t(
      'Stored stock: ${_trimNum(smallest)} ${draft.smallestUnitName()}  •  Display: ${draft.formatStockBreakdown()}',
      'محفوظ اسٹاک: ${_trimNum(smallest)} ${draft.smallestUnitName()}  •  ڈسپلے: ${draft.formatStockBreakdown()}',
    );
  }

  // ---- Actions ----

  Future<void> _openUnitDialog() async {
    final units = await UnitRepository.instance.listAll();
    if (!mounted) return;
    final result = await showUnitDialog(
      context,
      knownUnits: units.map((u) => u.name).toList(),
      initialPrimary: _primaryUnit,
      initialSecondary: _secondaryUnit,
      initialSecondaryQty: _secondaryQty,
      initialTertiary: _tertiaryUnit,
      initialTertiaryQty: _tertiaryQty,
      initialDefaultUnitIndex: _defaultUnitIndex,
      initialQuickSaleDefaultUnitIndex: _quickSaleDefaultUnitIndex,
    );
    if (result == null) return;

    for (final u in [result.primaryUnit, result.secondaryUnit, result.tertiaryUnit]) {
      if (u != 'None' && u.trim().isNotEmpty) {
        final exists = units.any((e) => e.name.toLowerCase() == u.toLowerCase());
        if (!exists) await UnitRepository.instance.insert(models.UnitType(u));
      }
    }

    setState(() {
      _primaryUnit = result.primaryUnit;
      _secondaryUnit = result.secondaryUnit;
      _secondaryQty = result.secondaryQty;
      _tertiaryUnit = result.tertiaryUnit;
      _tertiaryQty = result.tertiaryQty;
      _defaultUnitIndex = result.defaultUnitIndex;
      _quickSaleDefaultUnitIndex = result.quickSaleDefaultUnitIndex;
      if (_openingStockUnit.isEmpty || _openingStockUnit == _primaryUnit) {
        _openingStockUnit = _primaryUnit;
      }
      if (!_currentUnitOptions().contains(_openingStockUnit)) {
        _openingStockUnit = _primaryUnit;
      }
    });
  }

  void _loadForEdit(Product p) {
    setState(() {
      _editing = p;
      _nameCtrl.text = p.name;
      _categoryCtrl.text = p.category;
      _tagCtrl.text = p.searchTag;
      _primaryUnit = p.unit.isEmpty ? 'pcs' : p.unit;
      _secondaryUnit = p.secondaryUnit.isEmpty ? 'None' : p.secondaryUnit;
      _secondaryQty = p.secondaryUnitQty;
      _tertiaryUnit = p.tertiaryUnit.isEmpty ? 'None' : p.tertiaryUnit;
      _tertiaryQty = p.tertiaryUnitQty;
      _defaultUnitIndex = p.defaultUnitIndex;
      _quickSaleDefaultUnitIndex = p.quickSaleDefaultUnitIndex;
      _openingStockUnit = _primaryUnit;
      _costCtrl.text = p.cost > 0 ? p.cost.toString() : '';
      _wholesaleCtrl.text = p.wholesalePrice > 0 ? p.wholesalePrice.toString() : '';
      _shopkeeperCtrl.text = p.shopkeeperPrice > 0 ? p.shopkeeperPrice.toString() : '';
      _bulkPriceCtrl.text = p.bulkPrice > 0 ? p.bulkPrice.toString() : '';
      _bulkQtyCtrl.text = p.bulkMinQty > 0 ? _trimNum(p.bulkMinQty) : '';
      _wBulkPriceCtrl.text = p.wholesaleBulkPrice > 0 ? p.wholesaleBulkPrice.toString() : '';
      _wBulkQtyCtrl.text = p.wholesaleBulkMinQty > 0 ? _trimNum(p.wholesaleBulkMinQty) : '';
      _saleCtrl.text = p.salePrice > 0 ? p.salePrice.toString() : '';
      _reorderCtrl.text = p.reorderLevel > 0 ? _trimNum(p.reorderLevel) : '';
      _expiry = p.expiry;
      _stockCtrl.text = _trimNum(p.stock);
    });
  }

  /// Expiry date: tap = calendar, ✕ = hatao. Report: Reports → Expiry Report.
  Widget _expiryField() {
    final p = ThemeManager.palette;
    final d = parseExpiry(_expiry);
    final label = d == null
        ? (_expiry.trim().isEmpty ? Loc.t('Not set (optional)', 'نہیں لگی (اختیاری)') : _expiry.trim())
        : DateFormat('dd MMM yyyy').format(d);
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: () async {
        final now = DateTime.now();
        final picked = await showDatePicker(
          context: context,
          initialDate: d ?? DateTime(now.year, now.month + 3, now.day),
          firstDate: DateTime(2000),
          lastDate: DateTime(2100),
          helpText: Loc.t('Expiry date', 'ایکسپائری تاریخ'),
        );
        if (picked != null && mounted) setState(() => _expiry = formatExpiryForStorage(picked));
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: p.fieldFill,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: p.border),
        ),
        child: Row(children: [
          const Text('📅', style: TextStyle(fontSize: 16)),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(Loc.t('Expiry date', 'ایکسپائری تاریخ'), style: TextStyle(fontSize: 11.5, color: p.textMuted)),
              Text(label, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: p.textDark)),
            ]),
          ),
          if (_expiry.trim().isNotEmpty)
            IconButton(
              tooltip: Loc.t('Remove', 'ہٹائیں'),
              icon: Icon(Icons.close, color: p.textMuted),
              onPressed: () => setState(() => _expiry = ''),
            ),
        ]),
      ),
    );
  }

  void _clearForm() {
    setState(() {
      _nameCtrl.clear();
      _categoryCtrl.clear();
      _tagCtrl.clear();
      _costCtrl.clear();
      _wholesaleCtrl.clear();
      _shopkeeperCtrl.clear();
      _bulkPriceCtrl.clear();
      _bulkQtyCtrl.clear();
      _wBulkPriceCtrl.clear();
      _wBulkQtyCtrl.clear();
      _saleCtrl.clear();
      _stockCtrl.clear();
      _reorderCtrl.clear();
      _expiry = '';
      _primaryUnit = 'pcs';
      _secondaryUnit = 'None';
      _secondaryQty = 0.0;
      _tertiaryUnit = 'None';
      _tertiaryQty = 0.0;
      _defaultUnitIndex = -1;
      _quickSaleDefaultUnitIndex = -1;
      _openingStockUnit = 'pcs';
      _editing = null;
    });
  }

  Future<void> _save({bool confirmedDuplicate = false}) async {
    final name = _nameCtrl.text.trim();
    if (name.isEmpty) {
      _toast(Loc.t('Product Name is required', 'پروڈکٹ کا نام ضروری ہے'));
      return;
    }

    // Kotlin "Possible Duplicate Item": same naam (case-insensitive) ka doosra product ho to confirm.
    if (!confirmedDuplicate) {
      final all = await ProductRepository.instance.listAll();
      if (!mounted) return;
      Product? dupe;
      for (final p in all) {
        if (p.name.toLowerCase() == name.toLowerCase() && p.barcode != _editing?.barcode) {
          dupe = p;
          break;
        }
      }
      if (dupe != null) {
        final d = dupe;
        final ok = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: Text(Loc.t('Possible Duplicate Item', 'ممکنہ ڈپلیکیٹ آئٹم')),
            content: Text(Loc.t(
              'An item named "${d.name}" already exists (stock: ${_trimNum(d.stock)} ${d.unit}).\n\n'
                  'Saving this as a new item will make two products with the same name, which can cause the wrong one to be picked during Sale/Purchase.\n\n'
                  'Save this one anyway?',
              '"${d.name}" نام کا آئٹم پہلے سے موجود ہے (اسٹاک: ${_trimNum(d.stock)} ${d.unit})۔\n\n'
                  'اسے نئے آئٹم کے طور پر محفوظ کرنے سے ایک ہی نام کے دو پروڈکٹس بن جائیں گے، جس سے Sale/Purchase کے دوران غلط آئٹم منتخب ہو سکتا ہے۔\n\n'
                  'پھر بھی محفوظ کریں؟',
            )),
            actions: [
              TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: Text(Loc.t('Cancel', 'منسوخ کریں'))),
              TextButton(onPressed: () => Navigator.of(ctx).pop(true), child: Text(Loc.t('Save Anyway', 'پھر بھی محفوظ کریں'))),
            ],
          ),
        );
        if (ok != true) return;
        if (!mounted) return;
      }
    }

    if (_primaryUnit.trim().isEmpty) {
      _toast(Loc.t('Select a unit', 'یونٹ منتخب کریں'));
      return;
    }
    if (_secondaryUnit != 'None' && (_secondaryUnit == _primaryUnit || _secondaryQty <= 0)) {
      _toast(Loc.t('Secondary unit/conversion is invalid', 'ثانوی یونٹ یا conversion غلط ہے'));
      return;
    }
    if (_tertiaryUnit != 'None' &&
        (_secondaryUnit == 'None' || _tertiaryUnit == _secondaryUnit || _tertiaryQty <= 0)) {
      _toast(Loc.t('Tertiary unit/conversion is invalid', 'تیسرے یونٹ یا conversion غلط ہے'));
      return;
    }

    final existing = _editing;
    final barcode = existing?.barcode ?? 'P${DateTime.now().millisecondsSinceEpoch}';
    final category = _categoryCtrl.text.trim().isEmpty ? 'General' : _categoryCtrl.text.trim();

    double resolvedStock;
    double resolvedOpeningStock;
    if (existing != null) {
      // Unit ladder badli ho to purana stock naye smallest unit mein rescale (Kotlin unit-ladder rescale FIX).
      final r = rescaleStockForLadderChange(existing, _draftProduct());
      resolvedStock = r.stock;
      resolvedOpeningStock = r.openingStock;
    } else {
      final openingQty = parseMoneyOrWarn(context, _stockCtrl.text, 'Opening Stock', 'ابتدائی اسٹاک');
      if (openingQty == null) return;
      resolvedStock = _openingStockToSmallest(openingQty, _openingStockUnit);
      resolvedOpeningStock = resolvedStock;
    }

    if (existing == null) {
      final probe = _draftProduct(stockValue: resolvedStock);
      if (!probe.isValidSmallestQty(resolvedStock)) {
        _toast(Loc.t(
          'Opening stock does not convert to a whole ${probe.smallestUnitName()}',
          'ابتدائی اسٹاک ${probe.smallestUnitName()} کی مکمل تعداد میں تبدیل نہیں ہوتا',
        ));
        return;
      }
    }

    // Khali = 0, lekin ghalat text (jaise "12abc") save rok kar batata hai — chupke 0 nahi banta.
    final costVal = parseMoneyOrWarn(context, _costCtrl.text, 'Cost Price', 'لاگت قیمت');
    if (costVal == null) return;
    final saleVal = parseMoneyOrWarn(context, _saleCtrl.text, 'Sale Price', 'فروخت قیمت');
    if (saleVal == null) return;
    final wholesaleVal = parseMoneyOrWarn(context, _wholesaleCtrl.text, 'Wholesale Price', 'ہول سیل قیمت');
    if (wholesaleVal == null) return;
    final shopkeeperVal = parseMoneyOrWarn(context, _shopkeeperCtrl.text, 'Shopkeeper Price', 'دکاندار قیمت');
    if (shopkeeperVal == null) return;
    final bulkPriceVal = parseMoneyOrWarn(context, _bulkPriceCtrl.text, 'Bulk Rate', 'بلک قیمت');
    if (bulkPriceVal == null) return;
    final bulkQtyVal = parseMoneyOrWarn(context, _bulkQtyCtrl.text, 'Bulk Min Qty', 'بلک کم از کم مقدار');
    if (bulkQtyVal == null) return;
    final wBulkPriceVal = parseMoneyOrWarn(context, _wBulkPriceCtrl.text, 'Wholesale Bulk Rate', 'تھوک بلک قیمت');
    if (wBulkPriceVal == null) return;
    final wBulkQtyVal = parseMoneyOrWarn(context, _wBulkQtyCtrl.text, 'Wholesale Bulk Min Qty', 'تھوک بلک کم از کم مقدار');
    if (wBulkQtyVal == null) return;

    var product = Product(
      barcode: barcode,
      name: name,
      category: category,
      searchTag: _tagCtrl.text.trim(),
      cost: costVal,
      salePrice: saleVal,
      wholesalePrice: wholesaleVal,
      shopkeeperPrice: shopkeeperVal,
      bulkPrice: bulkPriceVal,
      bulkMinQty: bulkQtyVal,
      wholesaleBulkPrice: wBulkPriceVal,
      wholesaleBulkMinQty: wBulkQtyVal,
      stock: resolvedStock,
      openingStock: resolvedOpeningStock,
      unit: _primaryUnit,
      secondaryUnit: _secondaryUnit == 'None' ? '' : _secondaryUnit,
      secondaryUnitQty: _secondaryUnit == 'None' ? 0.0 : _secondaryQty,
      tertiaryUnit: _tertiaryUnit == 'None' ? '' : _tertiaryUnit,
      tertiaryUnitQty: _tertiaryUnit == 'None' ? 0.0 : _tertiaryQty,
      reorderLevel: (double.tryParse(_reorderCtrl.text.trim()) ?? 0.0).clamp(0.0, double.infinity),
      expiry: _expiry.trim(),
      updatedAt: DateTime.now().millisecondsSinceEpoch,
      dirty: true,
      // Manual default-unit choices (unit dialog). Loaded from the product on
      // edit, so saving never silently resets them.
      defaultUnitIndex: _defaultUnitIndex,
      quickSaleDefaultUnitIndex: _quickSaleDefaultUnitIndex,
    );

    // Unit ladder badli ho (jaise ctn hata kar outer/dabbi) to cost aur rates naye primary unit par aani chahiyen,
    // warna profit bigadta hai. User ko purani/nayi qeemat dikha kar poochte hain.
    if (existing != null) {
      final plan = LadderRatePlan.build(existing, product);
      if (plan != null) {
        final choice = await _confirmLadderRates(plan, existing, product);
        if (choice == null || !mounted) return;
        if (choice) product = plan.apply(product);
      }
    }

    // Sale rate cost se kam ho to profit minus aayega: sirf tab poochte hain jab cost/rate is save mein badli ho.
    final ratesTouched = existing == null ||
        product.cost != existing.cost ||
        product.salePrice != existing.salePrice ||
        product.wholesalePrice != existing.wholesalePrice ||
        product.shopkeeperPrice != existing.shopkeeperPrice;
    if (ratesTouched && product.cost > 0) {
      final low = <String>[
        if (product.salePrice > 0 && product.salePrice < product.cost) Loc.t('Retail', 'ریٹیل'),
        if (product.wholesalePrice > 0 && product.wholesalePrice < product.cost) Loc.t('Wholesale', 'ہول سیل'),
        if (product.shopkeeperPrice > 0 && product.shopkeeperPrice < product.cost) Loc.t('Shopkeeper', 'دکاندار'),
      ];
      if (low.isNotEmpty) {
        final ok = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: Text(Loc.t('Rate cost se kam hai', 'ریٹ لاگت سے کم ہے')),
            content: Text(Loc.t(
              '${low.join(', ')} rate Purchase rate (${_trimNum(product.cost)}) se kam hai, is se har sale par loss hoga.\n\n'
                  'Unit ya rates check karen. Phir bhi save karen?',
              '${low.join('، ')} ریٹ خریداری ریٹ (${_trimNum(product.cost)}) سے کم ہے، اس سے ہر سیل پر نقصان ہوگا۔\n\n'
                  'یونٹ یا ریٹس چیک کریں۔ پھر بھی محفوظ کریں؟',
            )),
            actions: [
              TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: Text(Loc.t('Go Back', 'واپس جائیں'))),
              FilledButton(onPressed: () => Navigator.of(ctx).pop(true), child: Text(Loc.t('Save Anyway', 'پھر بھی محفوظ کریں'))),
            ],
          ),
        );
        if (ok != true || !mounted) return;
      }
    }

    try {
      final categories = await CategoryRepository.instance.listAll();
      // CategoryRepository.insert ab sync queue mein bhi likhta hai (Kotlin enqueueCategory).
      if (category != 'General' && !categories.any((c) => c.name.toLowerCase() == category.toLowerCase())) {
        await CategoryRepository.instance.insert(models.Category(category));
      }

      await ProductRepository.instance.upsert(product, isNew: existing == null);
      // Sync: ProductRepository.upsert khud sync_queue mein likhta hai (Kotlin enqueue + opening stock delta).

      if (!mounted) return;
      _toast(existing != null
          ? Loc.t('Product updated', 'پروڈکٹ اپ ڈیٹ ہو گئی')
          : Loc.t('Product saved', 'پروڈکٹ محفوظ ہو گئی'));
      _justSavedBarcode = barcode;
      _clearForm();
    } catch (e) {
      if (!mounted) return;
      _toast('Could not save product: $e');
    }
  }

  /// Unit ladder badalne par rates ka dialog. true = naye unit ke hisaab se rescale, false = jaisa likha waisa
  /// (cost phir bhi purane qaide se rescale hoti hai), null = wapas jao.
  Future<bool?> _confirmLadderRates(LadderRatePlan plan, Product existing, Product draft) {
    String n(double v) => _trimNum(v);
    // Stock wahi rehta hai, sirf naye unit mein likha jata hai (purana -> naya breakdown).
    final r = rescaleStockForLadderChange(existing, draft);
    final stockBefore = existing.formatStockBreakdown();
    final stockAfter = draft.copyWith(stock: r.stock).formatStockBreakdown();
    final Widget content;
    if (!plan.convertible) {
      content = Text(Loc.t(
        'Sab se chhoti unit badal gayi hai, is liye cost aur rates apne aap nahi badal sakte.\n\n'
            'Save se pehle Purchase rate aur sab Sale rates naye primary unit ke hisaab se khud check karen, '
            'warna profit galat aayega.\n\nPurane bills ki cost/profit nahi badlegi.',
        'سب سے چھوٹی یونٹ بدل گئی ہے، اس لیے لاگت اور ریٹس خود بخود نہیں بدل سکتے۔\n\n'
            'محفوظ کرنے سے پہلے خریداری ریٹ اور تمام سیل ریٹس نئی پرائمری یونٹ کے مطابق خود چیک کریں، '
            'ورنہ منافع غلط آئے گا۔',
      ));
    } else {
      content = SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(Loc.t(
              'Primary unit badal gayi hai. Rates naye unit par is tarah aayenge:',
              'پرائمری یونٹ بدل گئی ہے۔ ریٹس نئی یونٹ پر یوں آئیں گے:',
            )),
            const SizedBox(height: 8),
            for (final c in plan.changes)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Text(
                  '${Loc.t(c.labelEn, c.labelUr)}: ${n(c.oldValue)} → ${n(c.newValue)}',
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
            if (stockBefore != stockAfter) ...[
              const SizedBox(height: 6),
              Text(
                '${Loc.t('Stock', 'اسٹاک')}: $stockBefore → $stockAfter',
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ],
            const SizedBox(height: 8),
            Text(Loc.t(
              'Purane bills ki cost/profit nahi badlegi. Jo rate aap ne is form mein khud badli hai wo nahi chhedi gayi.',
              'پرانے بلوں کی لاگت/منافع نہیں بدلے گا۔ جو ریٹ آپ نے اس فارم میں خود بدلا ہے اسے نہیں چھیڑا گیا۔',
            )),
          ],
        ),
      );
    }
    return showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(Loc.t('Unit badli — rates update karen?', 'یونٹ بدلی — ریٹس اپ ڈیٹ کریں؟')),
        content: content,
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(null), child: Text(Loc.t('Go Back', 'واپس جائیں'))),
          if (plan.convertible)
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: Text(Loc.t('Sirf cost badlo', 'صرف لاگت بدلیں')),
            ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(plan.convertible),
            child: Text(plan.convertible ? Loc.t('Rescale karen', 'ریٹس بدلیں') : Loc.t('Samajh gaya, save karen', 'سمجھ گیا، محفوظ کریں')),
          ),
        ],
      ),
    );
  }

  Future<void> _confirmDelete(Product product) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(Loc.t('Delete Product', 'پروڈکٹ حذف کریں')),
        content: Text(Loc.t(
          'Delete "${product.name}"? This cannot be undone.',
          '"${product.name}" کو حذف کریں؟ یہ واپس نہیں ہو سکتا۔',
        )),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: Text(Loc.t('Cancel', 'منسوخ کریں'))),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(Loc.t('Delete', 'حذف کریں'), style: TextStyle(color: ThemeManager.palette.red)),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    try {
      await ProductRepository.instance.delete(product);
      // Sync: ProductRepository.delete khud "delete" (tombstone) queue karta hai.
      if (!mounted) return;
      if (_editing?.barcode == product.barcode) _clearForm();
      _toast(Loc.t('Product deleted', 'پروڈکٹ حذف ہو گئی'));
    } catch (e) {
      if (!mounted) return;
      _toast('Could not delete product: $e');
    }
  }

  /// Kotlin exportRateListCsv(): sab products ki Rate List CSV -> Downloads copy + spreadsheet app mein open.
  Future<void> _exportRateList() async {
    try {
      final all = await ProductRepository.instance.listAll();
      if (all.isEmpty) {
        if (mounted) _toast(Loc.t('No products to export', 'کوئی پروڈکٹ موجود نہیں'));
        return;
      }
      await exportRateList(all);
    } catch (e) {
      if (mounted) _toast(Loc.t('Export failed', 'ایکسپورٹ ناکام'));
    }
  }

  void _toast(String message) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message), duration: const Duration(seconds: 2)));
  }

  String _trimNum(double v) => v == v.truncateToDouble() ? v.toInt().toString() : v.toString();

  List<Product> _filter(List<Product> all) {
    final q = _search.trim().toLowerCase();
    if (q.isEmpty) return all;
    return all.where((p) => p.matchesQuery(q) || p.category.toLowerCase().contains(q)).toList();
  }

  @override
  Widget build(BuildContext context) {
    // Kotlin ProductActivity jaisa: screen ke andar bhi role check (callers ke RoleGuard par bharosa nahi).
    if (!Session.isAdmin) return const RoleGuard(allowed: {'admin'}, child: SizedBox());
    return Scaffold(
      backgroundColor: ThemeManager.palette.bg,
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 20, 16, 20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    PremiumHeader(
                      title: Loc.t('Add / Edit Product', 'پروڈکٹ شامل / تبدیل کریں'),
                      subtitle: Loc.t('Inventory Management', 'انوینٹری مینجمنٹ'),
                      iconActions: [
                        PremiumHeaderIcon(
                          icon: Icons.description_outlined,
                          tooltip: Loc.t('Export Rate List', 'ریٹ لسٹ ایکسپورٹ کریں'),
                          onTap: _exportRateList,
                        ),
                      ],
                      actionLabel: Loc.t('View List', 'فہرست دیکھیں'),
                      actionEmoji: '📋',
                      onActionTap: () => setState(() => _showList = true),
                    ),
                    _buildTitleRow(),
                    const SizedBox(height: 10),
                    _buildNameCard(),
                    _buildCategoryCard(),
                    _buildPricingCard(),
                    const SizedBox(height: 4),
                    if (_showList) _buildProductsSection(),
                  ],
                ),
              ),
            ),
            _buildSaveBar(),
          ],
        ),
      ),
    );
  }

}

