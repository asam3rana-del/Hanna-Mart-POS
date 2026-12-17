import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart' hide TextDirection;
import 'package:shared_preferences/shared_preferences.dart';

import '../db/category_unit_repository.dart';
import '../db/party_repository.dart';
import '../db/product_repository.dart';
import '../db/purchase_history_repository.dart' show PurchaseHistoryRepository;
import '../db/purchase_repository.dart';
import '../db/party_transaction_repository.dart' show InsufficientStockException;
import '../db/rate_comparison_repository.dart' show RateComparisonRepository, SupplierRateRow;
import '../db/supplier_repository.dart';
import '../db/user_repository.dart';
import '../models/category_unit.dart' as models;
import '../models/party.dart';
import '../models/product.dart';
import '../services/purchase_hold_recall.dart';
import '../desktop/desktop_back_button.dart';
import '../desktop/desktop_prefs.dart';
import '../services/session.dart';
import '../utils/bill_doc.dart';
import 'bill_preview_screen.dart';
import '../utils/input_validation.dart';
import '../utils/loc.dart';
import '../utils/purchase_calc.dart';
import '../utils/split_payment.dart';
import '../widgets/autocomplete_options.dart';
import 'purchase_history_screen.dart';
import '../widgets/premium_widgets.dart';
import '../widgets/unit_dialog.dart';
import '../theme/theme_manager.dart';
import '../widgets/contact_pick_button.dart';
import '../services/barcode_scan.dart';
import '../services/voice_input.dart';
import '../utils/voice_parse.dart';
import '../utils/command_parse.dart' show CmdItem;
import '../utils/barcode_match.dart';
import '../widgets/app_ui.dart';
import '../app_info.dart';
import '../widgets/tip_banner.dart';

part 'purchase_screen_dialogs.dart';
part 'purchase_screen_ui.dart';
part 'purchase_screen_ai.dart';

/// Mirrors PurchaseActivity.kt.
///
/// [editBillNo] null = naya purchase; nonnull = saved bill edit (History card tap / Party screens).
///
/// Done: naya purchase + saved purchase edit (sirf badli hui lines ka stock/cost touch), supplier ka apna
/// invoice no. + duplicate-invoice alert + same supplier/amount/date warning, item par qty+unit+rate
/// (pichli khareedi ka rate auto-fill), Retail/Wholesale rate purchase ke waqt set, margin/loss warning,
/// inline line edit, naya product mid-purchase, Split Payment (Cash + Bank), draft autosave,
/// supplier ka live balance, bill preview.
/// Edit mode mein DELETE button (poora bill: stock + cost + supplier balance + payments wapas, admin only) aur
/// item chun kar "Compare suppliers" popup (har supplier ka last / lowest / highest rate, admin + manager).
/// Bill Scan (OCR) + Bill Preview/Print (Phase 12) done.
class PurchaseScreen extends StatefulWidget {
  final String? editBillNo;

  /// Party screen ke "Add Purchase" se: supplier ka naam pehle se bhara hua (sirf nayi purchase par).
  final String? initialSupplier;

  /// Hanna AI ki tayyar purchase (asli "Add" raaste se judti hai; save admin khud kare).
  final List<CmdItem>? aiItems;

  const PurchaseScreen({super.key, this.editBillNo, this.initialSupplier, this.aiItems});

  @override
  State<PurchaseScreen> createState() => _PurchaseScreenState();
}

// Kotlin-style UI ke rang (top-level taa ke part files ki extensions bhi dekh sakein).
// Ultra premium brand (widgets/app_ui.dart AppBrand) — Sale / Khata jaisa: asal button SONA, doosra NAVY.
Color get _kBlue => AppBrand.primary;
Color get _kGreen => AppBrand.secondary;

// Card par LIKHAI ke liye (theme se — dark mein bhi parhi jaye). Upar wale do sirf bhare dabbe / button (safed likhai).
Color get _kBlueText => AppBrand.ink;
Color get _kGreenText => AppTone.good.fg;

class _PurchaseScreenState extends State<PurchaseScreen> with WidgetsBindingObserver {
  /// Part files (extensions) ke liye: `setState` @protected hai, extension seedha nahi bula sakta.
  void _set(VoidCallback fn) => setState(fn);

  final _repo = PurchaseRepository.instance;

  final _supplierCtrl = TextEditingController();
  final _supplierFocus = FocusNode();
  final _invoiceCtrl = TextEditingController();
  final _invoiceFocus = FocusNode();
  final _itemCtrl = TextEditingController();
  final _itemFocus = FocusNode();
  final _qtyCtrl = TextEditingController();
  final _qtyFocus = FocusNode();
  final _rateCtrl = TextEditingController();
  final _rateFocus = FocusNode();
  // Total Lot Price (Kotlin totalLotPrice): qty × rate; lot likhne par rate = lot / qty.
  final _lotCtrl = TextEditingController();
  final _lotFocus = FocusNode();
  bool _suppressLotSync = false;
  final _retailFocus = FocusNode();
  final _wholesaleFocus = FocusNode();
  final _shopkeeperFocus = FocusNode();
  final _paidFocus = FocusNode();
  final _retailCtrl = TextEditingController();
  final _wholesaleCtrl = TextEditingController();
  final _shopkeeperCtrl = TextEditingController();
  final _paidCtrl = TextEditingController();

  DateTime _purchaseDate = DateTime.now();
  Product? _pickedProduct;
  String _selectedUnit = '';

  // Product ki main (primary) unit basis par rates — unit badalne par field ka text inhi se dobara banta hai.
  double _mainRate = 0.0;
  double _mainRetail = 0.0;
  double _mainWholesale = 0.0;
  double _mainShopkeeper = 0.0;
  double _lastPurchaseMainRate = 0.0;

  final List<PurchaseLine> _lines = [];
  int? _editingIndex;

  List<PayEntry> _splitPayments = [];
  String _paymentMethod = 'Cash';

  List<Product> _products = const [];
  List<Supplier> _suppliers = const [];
  StreamSubscription<List<Product>>? _productSub;
  StreamSubscription<List<Supplier>>? _supplierSub;

  double? _supplierBalance;
  Timer? _draftTimer;

  bool _saving = false;
  // Synchronous re-entry guard (see sale_screen.dart): _saving turns true only after several awaits.
  bool _saveEntered = false;
  bool _loading = false;

  /// Bill save ho chuka => draft / adhoora-item dobara DISK par na likho. Pehle dispose() (DONE par screen band hote
  /// waqt) aur app lifecycle (Print / WhatsApp se app inactive) save ho chuke bill ki lines ko "unsaved draft" bana
  /// kar wapas likh dete thay, aur agli baar Purchase kholne par wohi purani purchase unsaved dikhti thi.
  bool _draftSuppressed = false;

  bool get _isEdit => widget.editBillNo != null;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _loadFirmName();
    _qtyCtrl.addListener(_syncLotFromRate);
    _rateCtrl.addListener(_syncLotFromRate);
    // Kotlin jaisa: field par focus aate hi purani value select ho, taake naya number seedha likha jaye.
    _selectAllOnFocus(_qtyFocus, _qtyCtrl);
    _selectAllOnFocus(_rateFocus, _rateCtrl);
    _selectAllOnFocus(_lotFocus, _lotCtrl);
    _selectAllOnFocus(_retailFocus, _retailCtrl);
    _selectAllOnFocus(_wholesaleFocus, _wholesaleCtrl);
    _selectAllOnFocus(_shopkeeperFocus, _shopkeeperCtrl);
    _selectAllOnFocus(_paidFocus, _paidCtrl);
    ProductRepository.instance.listAll().then((v) {
      if (mounted) setState(() => _products = v);
    });
    _productSub = ProductRepository.instance.watchAll().listen((v) {
      if (mounted) setState(() => _products = v);
    });
    SupplierRepository.instance.listAll().then((v) {
      if (mounted) setState(() => _suppliers = v);
    });
    _supplierSub = SupplierRepository.instance.watchAll().listen((v) {
      if (mounted) setState(() => _suppliers = v);
    });
    if (_isEdit) {
      _loading = true;
      _loadForEdit();
    } else {
      _restoreDraft().then((_) => _restoreEntry()).then((_) {
        if (mounted && (widget.aiItems?.isNotEmpty ?? false)) {
          _applyAiItems();
          return;
        }
        final sName = widget.initialSupplier;
        if (!mounted || sName == null || sName.trim().isEmpty) return;
        setState(() => _supplierCtrl.text = sName.trim());
      });
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // App background mein jaye to bill ka adha kaam na jaye (Kotlin onPause -> saveDraft).
    if (state == AppLifecycleState.paused || state == AppLifecycleState.inactive) {
      _saveDraftNow();
      _saveEntryNow();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _draftTimer?.cancel();
    _entryTimer?.cancel();
    _saveEntryNow();
    _saveDraftNow(); // controllers dispose hone se PEHLE (text abhi parha jata hai)
    _productSub?.cancel();
    _supplierSub?.cancel();
    _supplierCtrl.dispose();
    _supplierFocus.dispose();
    _invoiceCtrl.dispose();
    _invoiceFocus.dispose();
    _rateFocus.dispose();
    _lotFocus.dispose();
    _lotCtrl.dispose();
    _retailFocus.dispose();
    _wholesaleFocus.dispose();
    _shopkeeperFocus.dispose();
    _paidFocus.dispose();
    _itemCtrl.dispose();
    _itemFocus.dispose();
    _qtyCtrl.dispose();
    _qtyFocus.dispose();
    _rateCtrl.dispose();
    _retailCtrl.dispose();
    _wholesaleCtrl.dispose();
    _shopkeeperCtrl.dispose();
    _paidCtrl.dispose();
    super.dispose();
  }

  // ------------------------------------------------------------------ getters

  double get _subtotal => _lines.fold(0.0, (sum, l) => sum + l.amount);
  double get _grandTotal => roundBillTotal(_subtotal);

  /// Poora rupee ho to bina decimal, warna 2 decimal (line amounts ke liye; bill total ab poore rupee par round hota hai).
  String _fmtMoney(double v) => v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(2);

  String get _effectiveUnit => _selectedUnit.isNotEmpty ? _selectedUnit : (_pickedProduct?.unit ?? 'pcs');

  double get _effectivePaid => effectivePaidInput(_splitPayments, double.tryParse(_paidCtrl.text.trim()) ?? 0.0);

  void _toast(String message) => AppToast.show(context, message);

  // -------------------------------------------------------------------- draft

  PurchaseDraft _currentDraft() => PurchaseDraft(
        supplier: _supplierCtrl.text,
        supplierInvoiceNo: _invoiceCtrl.text,
        paidText: _paidCtrl.text,
        dateMillis: 0, // purani date par naya bill na bane (Sale draft jaisa)
        lines: List<PurchaseLine>.of(_lines),
      );

  void _saveDraftSoon() {
    if (_isEdit || _draftSuppressed) return;
    _draftTimer?.cancel();
    _draftTimer = Timer(const Duration(milliseconds: 500), _saveDraftNow);
  }

  void _saveDraftNow() {
    if (_isEdit || _draftSuppressed) return;
    PurchaseDraftStore.save(_currentDraft());
  }

  Future<void> _restoreDraft() async {
    final d = await PurchaseDraftStore.load();
    if (d == null || !mounted) return;
    setState(() {
      _supplierCtrl.text = d.supplier;
      _invoiceCtrl.text = d.supplierInvoiceNo;
      _paidCtrl.text = d.paidText;
      _lines
        ..clear()
        ..addAll(d.lines);
    });
    _refreshSupplierBalance(d.supplier);
    if (d.lines.isNotEmpty) _toast(Loc.t('Unsaved purchase draft restored', 'محفوظ نہ ہوئی خریداری کا مسودہ بحال ہو گیا'));
  }

  // ------------------------------------------- adhoora item (back dabane par bhi bacha rahe)

  static const _entryKey = 'purchase_entry_draft_json';
  Timer? _entryTimer;

  void _saveEntrySoon() {
    if (_isEdit || _draftSuppressed) return;
    _entryTimer?.cancel();
    _entryTimer = Timer(const Duration(milliseconds: 400), _saveEntryNow);
  }

  void _saveEntryNow() {
    if (_isEdit || _draftSuppressed) return;
    final data = jsonEncode({
      'item': _itemCtrl.text,
      'qty': _qtyCtrl.text,
      'rate': _rateCtrl.text,
      'retail': _retailCtrl.text,
      'wholesale': _wholesaleCtrl.text,
      'shopkeeper': _shopkeeperCtrl.text,
      'unit': _selectedUnit,
    });
    final empty = _itemCtrl.text.trim().isEmpty && _qtyCtrl.text.trim().isEmpty && _rateCtrl.text.trim().isEmpty;
    SharedPreferences.getInstance().then((p) => empty ? p.remove(_entryKey) : p.setString(_entryKey, data));
  }

  Future<void> _restoreEntry() async {
    final p = await SharedPreferences.getInstance();
    final raw = p.getString(_entryKey);
    if (raw == null || !mounted) return;
    try {
      final m = jsonDecode(raw) as Map<String, dynamic>;
      final name = (m['item'] as String?) ?? '';
      if (name.trim().isEmpty && ((m['qty'] as String?) ?? '').isEmpty) return;
      // Products load hone ka intezar (max ~2s), taake item wapas pehchana ja sake.
      for (var i = 0; i < 20 && _products.isEmpty && mounted; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
      if (!mounted) return;
      final product = _productByName(name);
      setState(() {
        _itemCtrl.text = name;
        if (product != null) {
          _pickedProduct = product;
          final u = (m['unit'] as String?) ?? '';
          _selectedUnit = u.isNotEmpty ? u : product.unit;
        }
        _qtyCtrl.text = (m['qty'] as String?) ?? '';
        _rateCtrl.text = (m['rate'] as String?) ?? '';
        _retailCtrl.text = (m['retail'] as String?) ?? '';
        _wholesaleCtrl.text = (m['wholesale'] as String?) ?? '';
        _shopkeeperCtrl.text = (m['shopkeeper'] as String?) ?? '';
        _mainRate = _toMain(double.tryParse(_rateCtrl.text.trim()) ?? 0.0);
        _mainRetail = _toMain(double.tryParse(_retailCtrl.text.trim()) ?? 0.0);
        _mainWholesale = _toMain(double.tryParse(_wholesaleCtrl.text.trim()) ?? 0.0);
        _mainShopkeeper = _toMain(double.tryParse(_shopkeeperCtrl.text.trim()) ?? 0.0);
      });
    } catch (_) {}
  }

  Future<void> _clearEntryDraft() async {
    _entryTimer?.cancel();
    final p = await SharedPreferences.getInstance();
    await p.remove(_entryKey);
  }

  // -------------------------------------------------------------- edit loading

  Future<void> _loadForEdit() async {
    try {
      final edit = await _repo.loadForEdit(widget.editBillNo!);
      if (!mounted) return;
      if (edit == null) {
        _toast('Ye bill nahi mila');
        Navigator.of(context).pop();
        return;
      }
      if (edit.purchase.status == 'returned') {
        _toast('Returned purchase edit nahi ho sakti');
        Navigator.of(context).pop();
        return;
      }
      setState(() {
        _supplierCtrl.text = edit.supplierName;
        _invoiceCtrl.text = edit.purchase.supplierInvoiceNo;
        _purchaseDate = DateTime.fromMillisecondsSinceEpoch(edit.purchase.createdAt);
        _lines
          ..clear()
          ..addAll(edit.lines);
        _paymentMethod = edit.paymentMethod;
        _splitPayments = List<PayEntry>.of(edit.payments);
        if (_splitPayments.isNotEmpty) {
          _paidCtrl.text = plainAmount(effectivePaidInput(_splitPayments, 0.0));
        } else {
          _paidCtrl.text = edit.purchase.paid > 0 ? plainAmount(edit.purchase.paid) : '';
        }
        _loading = false;
      });
      _refreshSupplierBalance(edit.supplierName);
    } catch (e) {
      if (!mounted) return;
      _toast('$e');
      Navigator.of(context).pop();
    }
  }

  // ---------------------------------------------------------- supplier balance

  Future<void> _refreshSupplierBalance(String name) async {
    final q = name.trim().toLowerCase();
    final match = q.isEmpty ? null : _suppliers.where((s) => s.name.toLowerCase() == q).firstOrNull;
    if (match == null || match.id == null) {
      if (mounted && _supplierBalance != null) setState(() => _supplierBalance = null);
      return;
    }
    final bal = await PartyRepository.instance.closingBalance(isCustomer: false, partyId: match.id!);
    if (!mounted) return;
    // Is dauran naam badal chuka ho to purana jawab na dikhayen.
    if (_supplierCtrl.text.trim().toLowerCase() != q) return;
    setState(() => _supplierBalance = bal);
  }

  // ----------------------------------------------------------- item entry logic

  /// Camera se code: product mile to chun lo, na mile to batao.
  void _onScanned(String code) {
    final p = findProductByScan(_products, code);
    if (p == null) {
      _toast(Loc.t('No item with barcode $code — add it in the item\'s Search Tag (Items > edit > Scan).',
          'بارکوڈ $code والا آئٹم نہیں ملا — آئٹم کے سرچ ٹیگ میں ڈالیں (آئٹمز > ایڈٹ > اسکین)۔'));
      return;
    }
    _onProductPicked(p);
  }

  Future<void> _onProductPicked(Product p) async {
    setState(() {
      _pickedProduct = p;
      _itemCtrl.text = p.name;
      _selectedUnit = p.unit;
      _mainRate = 0.0;
      _lastPurchaseMainRate = 0.0;
      _rateCtrl.text = '';
      _mainRetail = p.salePrice;
      _mainWholesale = p.wholesalePrice;
      _mainShopkeeper = p.shopkeeperPrice;
    });
    _fillRetailWholesaleText();
    // Sale screen jaisa: frame ke BAAD focus (synchronous requestFocus overlay band hote hi overwrite ho jata tha).
    _focus(_qtyFocus);

    // Pichli khareedi ka asli rate (running weighted-average cost nahi) — jab tak user ne khud rate na
    // likha ho, wahi auto-fill.
    final barcode = p.barcode;
    final last = await _repo.findLastPurchaseRate(barcode, excludeBillNo: widget.editBillNo);
    if (!mounted || _pickedProduct?.barcode != barcode) return;
    final lastMain = last == null ? 0.0 : p.toPrimaryUnitRate(last.rate, last.unit.isEmpty ? p.unit : last.unit);
    setState(() {
      _lastPurchaseMainRate = lastMain;
      if (_rateCtrl.text.trim().isEmpty) {
        _mainRate = lastMain > 0 ? lastMain : p.cost;
        _fillRateText();
      }
    });
  }

  void _fillRateText() {
    final p = _pickedProduct;
    final shown = (p != null && _mainRate > 0) ? p.fromPrimaryUnitRate(_mainRate, _effectiveUnit) : _mainRate;
    _rateCtrl.text = rateText(shown);
  }

  void _fillRetailWholesaleText() {
    final p = _pickedProduct;
    final unit = _effectiveUnit;
    final retail = (p != null && _mainRetail > 0) ? p.fromPrimaryUnitRate(_mainRetail, unit) : _mainRetail;
    final wholesale = (p != null && _mainWholesale > 0) ? p.fromPrimaryUnitRate(_mainWholesale, unit) : _mainWholesale;
    _retailCtrl.text = rateText(retail);
    _wholesaleCtrl.text = rateText(wholesale);
    final shopkeeper = (p != null && _mainShopkeeper > 0) ? p.fromPrimaryUnitRate(_mainShopkeeper, unit) : _mainShopkeeper;
    _shopkeeperCtrl.text = rateText(shopkeeper);
  }

  double _toMain(double entered) {
    final p = _pickedProduct;
    return p != null ? p.toPrimaryUnitRate(entered, _effectiveUnit) : entered;
  }

  void _onRateChanged(String v) => setState(() => _mainRate = _toMain(double.tryParse(v.trim()) ?? 0.0));
  void _onRetailChanged(String v) => setState(() => _mainRetail = _toMain(double.tryParse(v.trim()) ?? 0.0));
  void _onWholesaleChanged(String v) => setState(() => _mainWholesale = _toMain(double.tryParse(v.trim()) ?? 0.0));
  void _onShopkeeperChanged(String v) => setState(() => _mainShopkeeper = _toMain(double.tryParse(v.trim()) ?? 0.0));

  void _onUnitChanged(String u) {
    setState(() => _selectedUnit = u);
    _fillRateText();
    _fillRetailWholesaleText();
  }

  void _clearItemEntry() {
    _itemCtrl.clear();
    _qtyCtrl.clear();
    _rateCtrl.clear();
    _retailCtrl.clear();
    _wholesaleCtrl.clear();
    _shopkeeperCtrl.clear();
    _pickedProduct = null;
    _selectedUnit = '';
    _mainRate = 0.0;
    _mainRetail = 0.0;
    _mainWholesale = 0.0;
    _mainShopkeeper = 0.0;
    _lastPurchaseMainRate = 0.0;
    _editingIndex = null;
    _saveEntrySoon();
  }

  Product? _productByName(String name) {
    final n = name.trim().toLowerCase();
    return _products.where((p) => p.name.trim().toLowerCase() == n).firstOrNull;
  }

  /// qty ya rate badalne par Total Lot Price = qty × rate (Kotlin rate/qty watcher).
  void _syncLotFromRate() {
    if (_suppressLotSync) return;
    final q = double.tryParse(_qtyCtrl.text.trim()) ?? 0.0;
    final r = double.tryParse(_rateCtrl.text.trim()) ?? 0.0;
    if (q > 0 && r > 0) {
      _lotCtrl.text = _trimNum(q * r);
    } else if (q > 0 && r <= 0 && (double.tryParse(_lotCtrl.text.trim()) ?? 0.0) > 0) {
      // Pehle lot likha tha, ab qty aayi: rate = lot / qty.
      final newRate = (double.tryParse(_lotCtrl.text.trim()) ?? 0.0) / q;
      _suppressLotSync = true;
      _rateCtrl.text = _trimNum(newRate);
      _suppressLotSync = false;
      _mainRate = _toMain(newRate);
    } else if (_rateCtrl.text.trim().isEmpty && _qtyCtrl.text.trim().isEmpty) {
      _lotCtrl.text = '';
    }
  }

  /// Total Lot Price likhne par rate = lot / qty (Kotlin totalLotPrice watcher).
  void _onLotChanged(String v) {
    final lot = double.tryParse(v.trim()) ?? 0.0;
    final q = double.tryParse(_qtyCtrl.text.trim()) ?? 0.0;
    if (q > 0 && lot > 0) {
      final newRate = lot / q;
      _suppressLotSync = true;
      _rateCtrl.text = _trimNum(newRate);
      _suppressLotSync = false;
      setState(() => _mainRate = _toMain(newRate));
    } else {
      setState(() {});
    }
    _saveEntrySoon();
  }

  String _trimNum(double v) {
    final t = v.toStringAsFixed(2);
    return t.contains('.') ? t.replaceFirst(RegExp(r'\.?0+$'), '') : t;
  }

  /// Urdu/Arabic harf ho to RTL (text right par), warna app ki zabaan ke mutabiq.
  TextDirection _nameDirection(String text) {
    final rtl = RegExp(r'[\u0590-\u08FF\uFB1D-\uFDFF\uFE70-\uFEFF]');
    for (final r in text.runes) {
      final ch = String.fromCharCode(r);
      if (rtl.hasMatch(ch)) return TextDirection.rtl;
      if (RegExp(r'[A-Za-z]').hasMatch(ch)) return TextDirection.ltr;
    }
    return Loc.isUrdu ? TextDirection.rtl : TextDirection.ltr;
  }

  void _selectAllOnFocus(FocusNode f, TextEditingController c) {
    f.addListener(() {
      if (!f.hasFocus || c.text.isEmpty) return;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (f.hasFocus) c.selection = TextSelection(baseOffset: 0, extentOffset: c.text.length);
      });
    });
  }

  /// SIRF haath se (tap) chunne ke baad — item list ya Unit dropdown — cursor agli field par aur
  /// keyboard dobara khul jaye. Tap / dropdown menu focus le leta hai aur Android keyboard band kar deta
  /// hai; pehle dobara field par tap karna padta tha. Keyboard se (Enter/Next) wala flow is ko chalata hi
  /// nahi, woh bilkul pehle jaisa tez hai.
  /// Sale screen jaisa saada focus: frame ke BAAD requestFocus. Isi se tap aur Enter dono par Quantity par
  /// numeric keyboard sahi khulta hai (synchronous requestFocus overlay band hote hi overwrite ho jata tha).
  void _focus(FocusNode n) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && n.canRequestFocus) n.requestFocus();
    });
  }

  void _onProductTapped(Product p) => _onProductPicked(p);

  /// Enter/Next dabane par agli KHALI field par jao; jo field pehle se bhari ho (auto-fill rate,
  /// lot, retail, wholesale, shopkeeper) usay skip karo. Sab bhari hon to seedha line add ho jaye.
  void _advanceFrom(FocusNode current) {
    final order = <MapEntry<TextEditingController, FocusNode>>[
      MapEntry(_qtyCtrl, _qtyFocus),
      MapEntry(_rateCtrl, _rateFocus),
      MapEntry(_lotCtrl, _lotFocus),
      MapEntry(_retailCtrl, _retailFocus),
      MapEntry(_wholesaleCtrl, _wholesaleFocus),
      MapEntry(_shopkeeperCtrl, _shopkeeperFocus),
    ];
    final i = order.indexWhere((e) => identical(e.value, current));
    for (var j = i + 1; j < order.length; j++) {
      if (order[j].key.text.trim().isEmpty) {
        order[j].value.requestFocus();
        _ensureVisibleLater(order[j].value);
        return;
      }
    }
    _addLine();
  }

  void _ensureVisibleLater(FocusNode f) {
    Future.delayed(const Duration(milliseconds: 320), () {
      final ctx = f.context;
      if (!mounted || ctx == null || !f.hasFocus) return;
      Scrollable.ensureVisible(ctx, alignment: 0.3, duration: const Duration(milliseconds: 180), curve: Curves.easeOut);
    });
  }

  Future<void> _addLine() async {
    final name = _itemCtrl.text.trim();
    final qty = double.tryParse(_qtyCtrl.text.trim()) ?? 0.0;
    final rate = double.tryParse(_rateCtrl.text.trim()) ?? 0.0;

    if (name.isEmpty) {
      _toast('Enter or pick an item');
      return;
    }
    if (qty <= 0) {
      _toast('Enter a valid quantity');
      return;
    }
    if (rate <= 0) {
      _toast('Enter a valid rate');
      return;
    }

    // Naam poora likha ho par list se na chuna ho to bhi pehchan lo.
    var product = _pickedProduct ?? _productByName(name);
    final editingIndex = _editingIndex;
    final editingBarcodeless = editingIndex != null && editingIndex < _lines.length && _lines[editingIndex].barcode == null;
    if (product == null && !editingBarcodeless) {
      // Kotlin: unknown item -> Add Product dialog (stock/cost sirf asli product par lagta hai).
      await _promptAddProduct(name);
      return;
    }
    if (product != null && _pickedProduct == null) {
      // Naam se mila product: uski primary unit par aa jao (rate wahi jo user ne likha).
      _pickedProduct = product;
      if (_selectedUnit.isEmpty) _selectedUnit = product.unit;
      _mainRate = product.toPrimaryUnitRate(rate, _effectiveUnit);
    }

    final unit = _effectiveUnit;
    final line = PurchaseLine(
      itemName: product?.name ?? name,
      barcode: product?.barcode,
      qty: qty,
      unit: unit,
      rate: rate,
      amount: qty * rate,
      retailRate: _retailCtrl.text.trim().isEmpty ? 0.0 : _mainRetail,
      wholesaleRate: _wholesaleCtrl.text.trim().isEmpty ? 0.0 : _mainWholesale,
      shopkeeperRate: _shopkeeperCtrl.text.trim().isEmpty ? 0.0 : _mainShopkeeper,
    );

    setState(() {
      if (editingIndex != null && editingIndex < _lines.length) {
        _lines[editingIndex] = line;
      } else {
        _lines.add(line);
      }
      _clearItemEntry();
    });
    _saveDraftSoon();
    _itemFocus.requestFocus();
  }

  void _editLine(int i) {
    final l = _lines[i];
    final p = l.barcode == null ? null : _products.where((x) => x.barcode == l.barcode).firstOrNull;
    setState(() {
      _editingIndex = i;
      _pickedProduct = p;
      _itemCtrl.text = l.itemName;
      _selectedUnit = l.unit;
      _qtyCtrl.text = qtyText(l.qty);
      _rateCtrl.text = rateText(l.rate);
      _mainRate = p != null ? p.toPrimaryUnitRate(l.rate, l.unit) : l.rate;
      _mainRetail = l.retailRate;
      _mainWholesale = l.wholesaleRate;
      _mainShopkeeper = l.shopkeeperRate;
      _lastPurchaseMainRate = 0.0;
    });
    _fillRetailWholesaleText();
    _qtyFocus.requestFocus();
    _ensureVisibleLater(_qtyFocus);
  }

  void _cancelLineEdit() => setState(_clearItemEntry);

  void _removeLine(int index) {
    setState(() {
      _lines.removeAt(index);
      final e = _editingIndex;
      if (e != null) {
        if (e == index) {
          _clearItemEntry();
        } else if (e > index) {
          _editingIndex = e - 1;
        }
      }
    });
    _saveDraftSoon();
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _purchaseDate,
      firstDate: DateTime(2020),
      lastDate: DateTime(2100),
    );
    if (picked != null) setState(() => _purchaseDate = picked);
  }

  Future<void> _save() async {
    if (_saveEntered || _saving) return;
    _saveEntered = true;
    try {
      await _saveImpl();
    } finally {
      _saveEntered = false;
    }
  }

  Future<void> _saveImpl() async {
    final party = _supplierCtrl.text.trim();
    if (party.isEmpty) {
      _toast('Supplier name is required');
      return;
    }
    if (_lines.isEmpty) {
      _toast('Add at least one item');
      return;
    }
    if (_editingIndex != null) {
      _toast(Loc.t('Pehle line update ya cancel karen', 'پہلے لائن اپڈیٹ یا منسوخ کریں'));
      return;
    }

    final grandTotal = _grandTotal;
    final paidParsed = parseMoneyOrWarn(context, _paidCtrl.text, 'Paid Amount', 'ادا شدہ رقم');
    if (paidParsed == null) return;
    final paid = effectivePaidInput(_splitPayments, paidParsed);

    if (paid <= 0.009 && grandTotal > 0) {
      final confirmed = await _confirm(
        title: 'Confirm Credit Purchase',
        message: 'You have not entered Paid Amount.\nTotal: Rs ${_fmtMoney(grandTotal)}\n\n'
            'This bill will be saved as CREDIT (Udhaar).\nSupplier balance will increase.\n\nAre you sure?',
        yes: 'Yes, Save as Credit',
        no: 'Enter Payment',
      );
      if (!confirmed || !mounted) return;
    }

    // Jo line kisi product se juri nahi (barcode khali) uska stock add nahi hota — pehle batao.
    final unlinked = _lines.where((l) => l.barcode == null || l.barcode!.isEmpty).map((l) => l.itemName).toList();
    if (unlinked.isNotEmpty) {
      final go = await _confirm(
        title: Loc.t('Item product se juri nahi', 'آئٹم پروڈکٹ سے منسلک نہیں'),
        message: Loc.t(
          'In items ka stock add NAHI hoga:\n${unlinked.join('\n')}\n\nUnhe list se dobara chun kar add karen. Phir bhi save karen?',
          'ان آئٹمز کا اسٹاک شامل نہیں ہوگا:\n${unlinked.join('\n')}\n\nانہیں فہرست سے دوبارہ چنیں۔ پھر بھی محفوظ کریں؟',
        ),
        yes: Loc.t('Save Anyway', 'پھر بھی محفوظ کریں'),
      );
      if (!go || !mounted) return;
    }

    final invoiceNo = _invoiceCtrl.text.trim();

    // 1) Exact duplicate: usi supplier ka usi invoice number.
    if (invoiceNo.isNotEmpty) {
      final dupInv = await _repo.findDuplicateBySupplierInvoice(party, invoiceNo, excludeBillNo: widget.editBillNo);
      if (!mounted) return;
      if (dupInv != null) {
        final go = await _confirm(
          title: Loc.t('Duplicate Invoice Number', 'ڈپلیکیٹ انوائس نمبر'),
          message: Loc.t(
            'Invoice #$invoiceNo from $party is already recorded as Bill #${dupInv.billNo}.\n\nSave this one anyway?',
            '$party کا انوائس نمبر #$invoiceNo پہلے ہی بل نمبر #${dupInv.billNo} کے طور پر محفوظ ہے۔\n\nکیا پھر بھی محفوظ کریں؟',
          ),
          yes: Loc.t('Save Anyway', 'پھر بھی محفوظ کریں'),
        );
        if (!go || !mounted) return;
      }
    }

    // 2) Andaza: same supplier + same total + aas-paas ki date (alag din ka bhi).
    final dup = await _repo.findPossibleDuplicate(
      supplierName: party,
      total: grandTotal,
      dateMillis: _purchaseDate.millisecondsSinceEpoch,
      excludeBillNo: widget.editBillNo,
    );
    if (!mounted) return;
    if (dup != null) {
      final when = DateFormat('dd MMM yyyy').format(DateTime.fromMillisecondsSinceEpoch(dup.createdAt));
      final go = await _confirm(
        title: Loc.t('Possible Duplicate Bill', 'ممکنہ ڈپلیکیٹ بل'),
        message: Loc.t(
          'A purchase from $party for Rs ${_fmtMoney(grandTotal)} was already saved on $when (Bill #${dup.billNo}).\n\nSave this one anyway?',
          '$party کی طرف سے Rs ${_fmtMoney(grandTotal)} کی خریداری پہلے ہی $when کو محفوظ ہو چکی ہے (بل نمبر ${dup.billNo})۔\n\nکیا پھر بھی محفوظ کریں؟',
        ),
        yes: Loc.t('Save Anyway', 'پھر بھی محفوظ کریں'),
      );
      if (!go || !mounted) return;
    }

    // Bill se zyada diya (supplier ka purana bhi chukaya?): khate mein jama ya wapas mila.
    final extra = paid - grandTotal;
    var extraToAccount = false;
    if (!_isEdit && extra > 0.009 && grandTotal > 0) {
      final choice = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(Loc.t('Rs ${_fmtMoney(extra)} extra', 'Rs ${_fmtMoney(extra)} زیادہ')),
          content: Text(Loc.t(
            'You paid $party Rs ${_fmtMoney(paid)}, bill is Rs ${_fmtMoney(grandTotal)}.\nWhat about the extra Rs ${_fmtMoney(extra)}?',
            '$party کو Rs ${_fmtMoney(paid)} دیے، بل Rs ${_fmtMoney(grandTotal)} ہے۔\nزائد Rs ${_fmtMoney(extra)} کا کیا کریں؟',
          )),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: Text(Loc.t('Cancel', 'منسوخ'))),
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(Loc.t('Got change back', 'واپس مل گئے'))),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(Loc.t('Pay old balance', 'پرانے کھاتے میں جمع'))),
          ],
        ),
      );
      if (choice == null || !mounted) return;
      extraToAccount = choice;
    }

    final snapshotLines = List<PurchaseLine>.of(_lines);
    final snapshotDate = _purchaseDate;
    final snapshotMethod = paymentMethodLabel(paid: paid, payments: _splitPayments, singleMethod: _paymentMethod);

    setState(() => _saving = true);
    try {
      final billNo = await _repo.savePurchase(
        supplierName: party,
        lines: _lines,
        amountPaid: paid,
        purchaseDateMillis: _purchaseDate.millisecondsSinceEpoch,
        paymentMethod: _paymentMethod,
        editBillNo: widget.editBillNo,
        supplierInvoiceNo: invoiceNo,
        payments: _splitPayments,
        extraToAccount: extraToAccount && extra > 0.009 ? extra : 0,
        extraMethod: _splitPayments.isNotEmpty ? _splitPayments.last.method : _paymentMethod,
      );
      // Save ho gaya: pending draft timers band, aur jab tak naya bill shuru na ho draft dobara na likho.
      _draftSuppressed = true;
      _draftTimer?.cancel();
      _entryTimer?.cancel();
      await PurchaseDraftStore.clear();
      await _clearEntryDraft();
      // Zaid raqam bill ke saath hi (PurchaseRepository, ek transaction) purane khate mein ja chuki.
      final extraNote = extraToAccount ? ' · Rs ${_fmtMoney(extra)} ${Loc.t('to old balance', 'پرانے کھاتے میں')}' : '';
      if (!mounted) return;
      _toast(_isEdit ? 'Purchase updated: $billNo' : 'Purchase saved: $billNo$extraNote');

      // Bill Preview (print / WhatsApp / share) pehle jaisa: edit ho ya naya bill, dono par dikhao.
      final previewResult = await _showBillPreview(
        showNew: true,
        billNo: billNo,
        supplier: party,
        date: snapshotDate,
        lines: snapshotLines,
        total: grandTotal,
        paid: paid.clamp(0.0, grandTotal).toDouble(),
        method: snapshotMethod == 'credit' ? 'Credit' : snapshotMethod,
      );
      // Preview ke dauran (Print / WhatsApp / share) kuch dobara likha gaya ho to bhi saaf.
      await PurchaseDraftStore.clear();
      await _clearEntryDraft();
      if (!mounted) return;

      if (_isEdit && previewResult == 'new') {
        // Edit ke baad "+ NAYA PURCHASE BILL": isi jagah naya khali purchase screen.
        Navigator.of(context).pushReplacement(MaterialPageRoute(builder: (_) => const PurchaseScreen()));
        return;
      }
      if (_isEdit || previewResult == 'done') {
        // DONE => purchase screen band, seedha dashboard par.
        Navigator.of(context).pop(true);
        return;
      }
      setState(() {
        _lines.clear();
        _clearItemEntry();
        _supplierCtrl.clear();
        _invoiceCtrl.clear();
        _paidCtrl.clear();
        _splitPayments = [];
        _supplierBalance = null;
        _purchaseDate = DateTime.now();
      });
      _draftSuppressed = false; // naya bill shuru: draft dobara chalu
      _supplierFocus.requestFocus(); // naya bill: cursor seedha supplier par
    } catch (e) {
      _toast('Could not save purchase: $e');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  // ------------------------------------------------------------ delete (edit mode)

  /// Kotlin `deletePurchase` (edit screen ka Delete button): confirm -> poora bill hata do. Stock + weighted
  /// cost, supplier ka baaqi, bill ke payments / cash rows sab ek transaction mein wapas (History ke Delete jaisa).
  Future<void> _deletePurchase() async {
    final billNo = widget.editBillNo;
    if (billNo == null || _saving) return;
    if (!Session.isAdmin) {
      _toast(Loc.t('Only Admin can delete a purchase', 'صرف ایڈمن خریداری ڈیلیٹ کر سکتا ہے'));
      return;
    }
    final confirmed = await _confirm(
      title: 'Delete Purchase',
      message: 'Bill $billNo poora delete ho jayega:\n'
          '• khareedi hua stock aur cost wapas\n'
          '• supplier ka baaqi theek\n'
          '• is bill ke payments / cash entries hat jayengi\n\n'
          'Ye wapas nahi ho sakta. Delete karen?',
      yes: 'DELETE',
    );
    if (!confirmed || !mounted) return;
    setState(() => _saving = true);
    try {
      try {
        await PurchaseHistoryRepository.instance.deletePurchase(billNo);
      } on InsufficientStockException catch (e) {
        if (!mounted) return;
        final force = await _confirm(
          title: 'Stock kam hai',
          message: '${e.message}\n\nPhir bhi delete karen? Stock 0 tak kam hoga (minus nahi), cost wahi rahegi. '
              'Baad mein Stock Movement / Adjustment se check kar len.',
          yes: 'DELETE ANYWAY',
        );
        if (!force || !mounted) return;
        await PurchaseHistoryRepository.instance.deletePurchase(billNo, force: true);
      }
      await ProductRepository.instance.refresh();
      await SupplierRepository.instance.refresh();
      if (!mounted) return;
      _toast('Purchase deleted: $billNo');
      Navigator.of(context).pop(true);
    } catch (e) {
      _toast('Could not delete purchase: $e');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  // ------------------------------------------------- supplier rate comparison

  /// Kotlin supplier comparison popup: chuna hua item kis supplier se kitne mein aaya (sasta pehle).
  /// Rates product ki PRIMARY unit par normalized hain; dikhate waqt maujuda chuni hui unit mein.
  Future<void> _showSupplierComparison() async {
    final product = _pickedProduct;
    if (product == null) {
      _toast(Loc.t('Pehle item chunen', 'پہلے آئٹم منتخب کریں'));
      return;
    }
    if (!Session.isAdminOrManager) return;
    List<SupplierRateRow> rows;
    try {
      rows = await RateComparisonRepository.instance.compare(product);
    } catch (e) {
      _toast('Could not load supplier rates: $e');
      return;
    }
    if (!mounted) return;
    final unit = _effectiveUnit;
    final fmt = DateFormat('dd MMM yy');
    String r(double primaryRate) => 'Rs ${product.fromPrimaryUnitRate(primaryRate, unit).toStringAsFixed(2)}';
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('${product.name} — ${Loc.t('Supplier rates', 'سپلائر ریٹ')}'),
        content: SizedBox(
          width: double.maxFinite,
          child: rows.isEmpty
              ? Text(Loc.t('Is item ki abhi koi supplier khareed nahi.', 'اس آئٹم کی ابھی کوئی سپلائر خریداری نہیں۔'))
              : ListView.separated(
                  shrinkWrap: true,
                  itemCount: rows.length,
                  separatorBuilder: (_, __) => const Divider(height: 14),
                  itemBuilder: (_, i) {
                    final row = rows[i];
                    final best = i == 0 && rows.length > 1;
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(children: [
                          Expanded(
                            child: Text(row.supplierName,
                                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                          ),
                          if (best)
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                              decoration: BoxDecoration(
                                  color: ThemeManager.palette.teal.withValues(alpha: 0.15), borderRadius: BorderRadius.circular(10)),
                              child: Text(Loc.t('CHEAPEST', 'سب سے سستا'),
                                  style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: ThemeManager.palette.teal)),
                            ),
                        ]),
                        const SizedBox(height: 2),
                        Text(
                          'Last ${r(row.lastRate)} / $unit  (${fmt.format(DateTime.fromMillisecondsSinceEpoch(row.lastDate))})',
                          style: const TextStyle(fontSize: 12.5),
                        ),
                        Text(
                          'Low ${r(row.minRate)}  •  High ${r(row.maxRate)}  •  ${row.timesPurchased}x',
                          style: TextStyle(fontSize: 12.5, color: ThemeManager.palette.textMuted),
                        ),
                      ],
                    );
                  },
                ),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: Text(Loc.t('Close', 'بند کریں')))],
      ),
    );
  }

  Future<String?> _showBillPreview({
    bool showNew = false,
    required String billNo,
    required String supplier,
    required DateTime date,
    required List<PurchaseLine> lines,
    required double total,
    required double paid,
    required String method,
  }) async {
    if (!mounted) return null;
    return BillPreviewScreen.open(
      context,
      BillDoc(
        isPurchase: true,
        ref: billNo,
        date: date,
        partyName: supplier,
        items: [
          for (final l in lines) BillItem(name: l.itemName, qty: l.qty, unit: l.unit, rate: l.rate, amount: l.amount),
        ],
        subtotal: lines.fold<double>(0, (s, l) => s + l.amount),
        discount: 0.0,
        total: total,
        paid: paid,
        paymentMethod: method,
      ),
      showNewBill: showNew,
      justSaved: true,
    );
  }

  // --------------------------------------------------------------------- build

  /// Kotlin `isTabletWide = screenWidthDp >= 700`.
  static const double _tabletBreakpoint = 700;

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.of(context).size.width >= _tabletBreakpoint;
    return Scaffold(
      backgroundColor: ThemeManager.palette.bg,
      body: SafeArea(
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : (wide ? _buildTwoPane() : _buildSinglePane()),
      ),
    );
  }

  // ===================================================== Kotlin-style UI
  // PurchaseActivity.buildUi() jaisa: neela header (History + ⋮), date chip, FIRM NAME / PARTY BALANCE card,
  // PARTY / SUPPLIER card, Add Item card (hamesha Retail/Wholesale ke saath), Total / Paid / Due / Save.

  // Kotlin loadFirmName(): saved shop_name, warna "IBTISAAM Kiryana Store".
  String _firmName = AppInfo.defaultShopName;

  Future<void> _loadFirmName() async {
    final n = (await UserRepository.instance.getSetting('shop_name'))?.trim() ?? '';
    if (n.isNotEmpty && mounted) setState(() => _firmName = n);
  }

}

extension _FirstOrNull<T> on Iterable<T> {
  T? get firstOrNull => isEmpty ? null : first;
}
