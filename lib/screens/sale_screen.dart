import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';
import 'package:intl/intl.dart' hide TextDirection;

import '../db/bill_cost_repair_repository.dart' show isSuspiciousLineCost;
import '../db/cost_check_repository.dart';
import '../db/customer_repository.dart';
import '../db/party_repository.dart' show PartyRepository;
import '../db/for_whom_repository.dart';
import '../db/party_dashboard_repository.dart';
import '../db/product_repository.dart';
import '../db/item_rate_repository.dart';
import '../db/sale_repository.dart';
import '../db/estimate_repository.dart';
import '../db/customer_order_repository.dart';
import '../models/customer_order.dart';
import 'customer_orders_screen.dart';
import 'estimates_screen.dart';
import '../utils/estimate_slip.dart';
import '../utils/slip_pdf_data.dart' show slipMoney;
import '../services/whatsapp_sender.dart' show loadShopHeader;
import '../widgets/slip_share.dart' show shareSlip;
import '../utils/slip_text.dart';
import '../utils/bill_text.dart';
import '../db/user_repository.dart';
import 'sale_history_screen.dart';
import 'payments_screen.dart' show showPaymentDialog;
import '../models/party.dart';
import '../models/product.dart';
import '../models/sale.dart';
import '../models/sub_accounts.dart';
import '../services/sale_draft.dart';
import '../services/sale_hold_recall.dart';
import '../services/credit_override_policy.dart';
import '../services/credit_risk.dart' show CreditRisk, loadCreditRiskByName;
import '../desktop/desktop_back_button.dart';
import '../desktop/desktop_prefs.dart';
import '../services/error_log.dart';
import '../services/session.dart';
import '../utils/bill_doc.dart';
import 'bill_preview_screen.dart';
import '../utils/discount_calculator.dart';
import '../utils/due_days.dart';
import '../utils/input_validation.dart';
import '../utils/loc.dart';
import '../utils/sale_cart.dart';
import '../utils/split_payment.dart';
import '../utils/stock_touch_policy.dart';
import '../utils/stock_policy.dart';
import '../utils/rate_mode.dart';
import '../utils/command_parse.dart' show CmdItem;
import '../widgets/app_ui.dart';
import '../widgets/autocomplete_options.dart';
import '../widgets/held_bills_dialog.dart';
import '../widgets/premium_widgets.dart';
import '../widgets/role_guard.dart';
import 'sale_quick_sale.dart';
import '../theme/theme_manager.dart';
import '../db/unit_cost.dart';
import '../widgets/contact_pick_button.dart';
import '../services/barcode_scan.dart';
import '../services/voice_input.dart';
import '../utils/voice_parse.dart';
import '../utils/barcode_match.dart';
import '../app_info.dart';
import '../widgets/tip_banner.dart';
import '../mart/loyalty.dart';
import '../mart/mart_config.dart';
import '../mart/mart_repository.dart';
import '../mart/offers.dart';
import '../mart/scale_barcode.dart';

part 'sale_screen_dialogs.dart';
part 'sale_screen_ui.dart';
part 'sale_screen_cart.dart';
part 'sale_screen_estimate.dart';
part 'sale_screen_ai.dart';
part 'sale_screen_mart.dart';

class SaleScreen extends StatefulWidget {
  /// null = new sale. An invoice number re-opens that SAVED bill for
  /// edit / return / delete — admin only (Session role is checked again in
  /// SaleRepository, this is just the UI side).
  final String? editInvoice;

  /// Dashboard "Quick Sale" tile (Kotlin EXTRA_OPEN_QUICK_SALE): screen khulte hi Quick Sale dialog.
  /// Sirf naye sale par (edit mode mein ignore).
  final bool openQuickSale;

  /// Party screen ke "Add Sale" se: customer ka naam pehle se bhara hua (sirf naye sale par).
  final String? initialCustomer;

  /// Hanna AI ka tayyar bill: yeh items asli "Add to Bill" raaste se judte hain (save dukandar khud kare).
  final List<CmdItem>? aiItems;
  final RateMode? aiRateMode;

  const SaleScreen(
      {super.key, this.editInvoice, this.openQuickSale = false, this.initialCustomer, this.aiItems, this.aiRateMode});

  @override
  State<SaleScreen> createState() => _SaleScreenState();
}

class _SaleScreenState extends State<SaleScreen> with WidgetsBindingObserver {
  /// Part files (extensions) ke liye: `setState` @protected hai, extension seedha nahi bula sakta.
  void _set(VoidCallback fn) => setState(fn);

  final _customerCtrl = TextEditingController();
  // "Kis ke liye": customer kisi aur ke naam par le ja raha hai (jaise cook — "Ahmed Shadi").
  final _forWhomCtrl = TextEditingController();
  List<String> _forWhomNames = const [];
  List<PartyRow> _partyRows = const []; // customers ka live baqaya ("Payment lein" button ke liye)
  final _customerFocus = FocusNode();
  final _itemCtrl = TextEditingController();
  final _itemFocus = FocusNode();
  final _qtyCtrl = TextEditingController();
  final _qtyFocus = FocusNode();
  final _priceFocus = FocusNode();
  final _discountFocus = FocusNode();
  final _paidFocus = FocusNode();
  final _priceCtrl = TextEditingController();
  final _discountCtrl = TextEditingController();
  final _paidCtrl = TextEditingController();
  /// Udhaar bill par payment ki date (din ki shuruaat, millis). 0 = set nahi.
  int _dueDateMillis = 0;
  int _shopDueDays = kFallbackDueDays; // dukaan ki default udhaar muddat (Settings), customer ki apni na ho tab

  DateTime _saleDate = DateTime.now();
  bool _isWholesale = false;
  bool _isShopkeeper = false;
  RateMode get _rateMode => _isShopkeeper ? RateMode.shopkeeper : (_isWholesale ? RateMode.wholesale : RateMode.retail);
  Product? _pickedProduct;
  String _selectedUnit = '';

  /// Rate per PRIMARY unit of what the cashier last typed — switching the
  /// unit re-converts their own rate. Reset when a product is picked or the
  /// sale type changes. Mirrors `lastMainPrice` in SaleActivity.kt.
  double _lastMainPrice = 0.0;

  final List<SaleLine> _lines = [];

  // Hanna Mart: chalte offers aur is bill par istemal hone wale loyalty points.
  List<MartOffer> _martOffers = const [];
  LoyaltyBalance? _loyaltyBal;
  int? _loyaltyCustId;
  int _loyaltyPoints = 0;

  /// Estimate se laya gaya bill — sale save hote hi woh estimate mit jata hai (Esc / clear par nahi).
  String? _fromEstimateId;

  /// Order (advance wala) se laya gaya bill — sale save hote hi order "delivered" (invoice ke saath).
  String? _fromOrderId;
  bool _saving = false;
  // Synchronous re-entry guard: _saving only turns true AFTER the duplicate-check query, so a quick
  // double tap / F9 + click could start two saves. Set before the first await.
  bool _saveEntered = false;
  // Bill se zyada paisa (customer): true = purane khate mein jama, false = wapas diya (change). null = poocha nahi.
  bool? _extraToAccount;
  final _scrollCtrl = ScrollController();

  /// "Rs" mode: the Quantity box holds a rupee amount and the quantity is
  /// worked out from the rate (SaleActivity.qtyIsAmountMode).
  bool _qtyIsAmountMode = false;

  /// Index of the billed line being corrected in place, or null when adding.
  int? _editingIndex;

  /// Chune hue item ki aakhri purchase cost (primary unit) — Loss warning isi se.
  double? _lastBuyCost;

  /// Set when the price box was filled with THIS customer's usual rate.
  String? _customerRateName;
  // Purana customer rate kyun nahi laga (item ka rate badla / cost se kam) — koi raqam nahi, har role ke liye mehfooz.
  String? _customerRateSkipNote;

  // Draft autosave (new sales only).
  Timer? _draftTimer;
  // True until the saved draft (if any) has been restored — autosaving before
  // that would overwrite it with an empty bill.
  bool _suppressDraft = true;
  bool _draftRestored = false;

  // Saved-sale edit mode.
  bool get _isEdit => widget.editInvoice != null;
  Sale? _originalSale;
  String _paymentMethod = 'Cash';

  /// Split Payment rows (method, amount). Empty = single method, using
  /// [_paymentMethod] + the Paid Amount box. While non-empty the rows are the
  /// source of truth and the Paid box is locked to their sum.
  List<PayEntry> _splitPayments = [];

  /// barcode -> smallest units the ORIGINAL bill already took out of stock.
  /// Added back to "available" while editing so raising a qty isn't rejected.
  final Map<String, double> _originalSmallestByBarcode = {};

  List<Product> _products = const [];
  List<Customer> _customers = const [];
  StreamSubscription<List<Product>>? _productSub;
  StreamSubscription<List<Customer>>? _customerSub;

  @override
  void initState() {
    super.initState();
    StockPolicy.load();
    _loadShopDueDays();
    WidgetsBinding.instance.addObserver(this);
    // Kotlin jaisa: qty / rate / discount / paid par focus aate hi purani value select.
    _selectAllOnFocus(_qtyFocus, _qtyCtrl);
    _selectAllOnFocus(_priceFocus, _priceCtrl);
    _selectAllOnFocus(_discountFocus, _discountCtrl);
    _selectAllOnFocus(_paidFocus, _paidCtrl);
    for (final f in [_itemFocus, _qtyFocus, _priceFocus]) {
      f.addListener(() {
        if (f.hasFocus) _revealItemEntry();
      });
    }
    _customerFocus.addListener(() {
      // Customer likhna shuru: card upar, taake Add Item bhi nazar aaye.
      if (_customerFocus.hasFocus) _revealCustomerAndItem();
      // Customer picked/typed AFTER the item: re-check their usual rate.
      if (!_customerFocus.hasFocus) _suggestCustomerRate();
      if (!_customerFocus.hasFocus) _refreshLoyalty(); // Mart: gahak ke points
    });
    _load().then((_) {
      final c = widget.initialCustomer;
      if (mounted && !_isEdit && (widget.aiItems?.isNotEmpty ?? false)) {
        _applyAiItems();
        return;
      }
      if (!mounted || _isEdit || c == null || c.trim().isEmpty) return;
      setState(() => _customerCtrl.text = c.trim());
    });
    // Sale shuru hote hi cursor Customer Name par (khali = walk-in; Enter se aage).
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _isEdit || widget.openQuickSale) return;
      if (widget.initialCustomer != null && widget.initialCustomer!.trim().isNotEmpty) {
        _itemFocus.requestFocus();
      } else {
        _customerFocus.requestFocus();
      }
    });
  }

  void _selectAllOnFocus(FocusNode f, TextEditingController c) {
    f.addListener(() {
      if (!f.hasFocus || c.text.isEmpty) return;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (f.hasFocus) c.selection = TextSelection(baseOffset: 0, extentOffset: c.text.length);
      });
    });
  }

  final GlobalKey _saleTypeKey = GlobalKey();
  final GlobalKey _itemEntryKey = GlobalKey();
  final GlobalKey _customerCardKey = GlobalKey();

  /// Customer likhte waqt / chunne ke baad: Customer card screen ke top par — neeche Sale Type aur
  /// Add Item poore nazar aayen (pehle keyboard Add Item ko chhupa deta tha). Keyboard ke baad dobara.
  void _revealCustomerAndItem() {
    for (final ms in const [80, 380]) {
      Future.delayed(Duration(milliseconds: ms), () {
        if (!mounted) return;
        // Is beech user item / qty par chala gaya to wahan ka apna scroll chale.
        if (_itemFocus.hasFocus || _qtyFocus.hasFocus || _priceFocus.hasFocus) return;
        final ctx = _customerCardKey.currentContext;
        if (ctx == null) return;
        final box = ctx.findRenderObject();
        if (box is! RenderBox || !box.hasSize || Scrollable.maybeOf(ctx) == null) return;
        Scrollable.ensureVisible(
          ctx,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
          alignment: 0.0,
          alignmentPolicy: ScrollPositionAlignmentPolicy.explicit,
        );
      });
    }
  }

  /// Item / Qty / Rate par focus aate hi Add Item card khud scroll ho kar poora dikhe (rate bhi nazar aaye
  /// aur edit ho sake), keyboard ke upar. Keyboard aur card ka size badalne mein waqt lagta hai, is liye
  /// do dafa (jaldi, aur keyboard ke baad) koshish hoti hai. Card screen se bada ho (phone) to uska upar wala hissa dikhta hai.
  void _revealItemEntry() {
    // 750ms: tablet par keyboard der se poora khulta hai — us ke baad bhi ek dafa.
    for (final ms in const [80, 380, 750]) {
      Future.delayed(Duration(milliseconds: ms), () {
        if (!mounted) return;
        if (!(_itemFocus.hasFocus || _qtyFocus.hasFocus || _priceFocus.hasFocus)) return;
        final ctx = _itemEntryKey.currentContext;
        if (ctx == null) return;
        final box = ctx.findRenderObject();
        if (box is! RenderBox || !box.hasSize || Scrollable.maybeOf(ctx) == null) return;
        // Card poora (search, qty, rate aur "Add to Bill" button) keyboard ke upar nazar aaye:
        //  * card screen mein sama jaye => card ka top screen ke top par (poora dikhe);
        //  * card bada ho (chhota phone + keyboard) aur qty / rate par hon => NEECHE wala hissa (Add to Bill).
        final viewport = Scrollable.of(ctx).position.viewportDimension;
        final fits = box.size.height <= viewport - 8;
        Scrollable.ensureVisible(
          ctx,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
          // Item search likhte waqt search box kabhi na chhupe (bada card + chhota phone => top).
          alignment: fits || _itemFocus.hasFocus ? 0.0 : 1.0,
          alignmentPolicy: ScrollPositionAlignmentPolicy.explicit,
        );
      });
    }
  }

  /// Kotlin goToSaleTypeFromCustomer(): Customer ke baad Sale Type ka dropdown khud khul jaye,
  /// phir chunne par seedha Item Name par cursor + keyboard.
  void _goToSaleTypeFromCustomer() {
    // (Customer card likhte waqt hi upar aa chuka — yahan scroll nahi, warna khula dropdown apni jagah se hat jata.)
    FocusManager.instance.primaryFocus?.unfocus();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      GestureDetector? tap;
      void search(Element e) {
        if (tap != null) return;
        if (e.widget is GestureDetector) {
          tap = e.widget as GestureDetector;
          return;
        }
        e.visitChildren(search);
      }
      _saleTypeKey.currentContext?.visitChildElements(search);
      if (tap?.onTap != null) {
        tap!.onTap!.call();
      } else {
        _focus(_itemFocus); // dropdown na khul sakay to seedha item par
      }
    });
  }

  /// Focus agle frame mein dete hain taake Enter ka default focus-move aur
  /// rebuild pehle ho jaye, aur hamara focus aakhir mein lage.
  void _focus(FocusNode n) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && n.canRequestFocus) n.requestFocus();
    });
  }

  // Kotlin loadFirmName(): saved shop_name, warna "IBTISAAM Kiryana Store".
  String _firmName = AppInfo.defaultShopName;

  Future<void> _loadFirmName() async {
    final n = (await UserRepository.instance.getSetting('shop_name'))?.trim() ?? '';
    if (n.isNotEmpty && mounted) setState(() => _firmName = n);
  }

  Future<void> _loadPartyRows() async {
    try {
      final rows = await PartyDashboardRepository.instance.loadParties();
      if (mounted) setState(() => _partyRows = rows);
    } catch (_) {
      // baqaya sirf suvidha hai — load na ho to button bas nahi dikhta.
    }
  }

  /// Bill par likha customer agar saved customer ho to uski live row (baqaya shamil).
  PartyRow? _currentCustomerRow() {
    final name = _customerCtrl.text.trim().toLowerCase();
    if (name.isEmpty) return null;
    for (final r in _partyRows) {
      if (r.isCustomer && r.name.trim().toLowerCase() == name) return r;
    }
    return null;
  }

  Future<void> _receivePaymentFromCustomer(PartyRow r) async {
    final ok = await showPaymentDialog(context,
        isCustomer: true, partyId: r.id, partyName: r.name, due: r.closing > 0 ? r.closing : 0);
    if (ok) await _loadPartyRows();
  }

  Future<void> _load() async {
    if (_isEdit && !Session.isAdmin) return; // build() shows the lock screen
    _loadFirmName();
    _loadPartyRows();
    _loadMart();
    final products = await ProductRepository.instance.listAll();
    final customers = await CustomerRepository.instance.listAll();
    if (!mounted) return;
    setState(() {
      _products = products;
      _customers = customers;
    });
    // The repositories' streams only emit on change, so load once (above)
    // and then follow updates.
    _productSub = ProductRepository.instance.watchAll().listen((v) {
      if (mounted) setState(() => _products = v);
    });
    _customerSub = CustomerRepository.instance.watchAll().listen((v) {
      if (mounted) setState(() => _customers = v);
    });
    if (_isEdit) {
      await _loadForEdit();
    } else {
      await _restoreDraft();
      if (widget.openQuickSale) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _openQuickSale();
        });
      }
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // App sent to background / closed mid-bill -> keep the bill.
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive ||
        state == AppLifecycleState.detached) {
      _saveDraftNow();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _draftTimer?.cancel();
    // Leaving the screen (back button etc.) also keeps the bill. Built BEFORE
    // the controllers are disposed; after a successful save they are empty,
    // which just clears the stored draft.
    if (!_isEdit && !_suppressDraft) {
      unawaited(SaleDraftStore.save(_currentDraft()));
    }
    _productSub?.cancel();
    _customerSub?.cancel();
    _scrollCtrl.dispose();
    _customerCtrl.dispose();
    _forWhomCtrl.dispose();
    _customerFocus.dispose();
    _itemCtrl.dispose();
    _itemFocus.dispose();
    _qtyCtrl.dispose();
    _qtyFocus.dispose();
    _priceFocus.dispose();
    _discountFocus.dispose();
    _paidFocus.dispose();
    _priceCtrl.dispose();
    _discountCtrl.dispose();
    _paidCtrl.dispose();
    super.dispose();
  }

  /// Every state change may change the bill, so every one schedules a
  /// (debounced) draft save — the same coverage as the Kotlin text watchers.
  @override
  void setState(VoidCallback fn) {
    super.setState(fn);
    _scheduleDraftSave();
  }

  // ------------------------------------------------------------------ draft

  SaleDraft _currentDraft() => SaleDraft(
        customer: _customerCtrl.text,
        isWholesale: _isWholesale,
        isShopkeeper: _isShopkeeper,
        discount: _discountCtrl.text,
        paid: _paidCtrl.text,
        pendingItemName: _itemCtrl.text,
        pendingQty: _qtyCtrl.text,
        pendingPrice: _priceCtrl.text,
        lines: List.of(_lines),
      );

  void _scheduleDraftSave() {
    if (_isEdit || _suppressDraft) return;
    _draftTimer?.cancel();
    _draftTimer = Timer(const Duration(milliseconds: 600), _saveDraftNow);
  }

  Future<void> _saveDraftNow() async {
    if (_isEdit || _suppressDraft) return;
    _draftTimer?.cancel();
    await SaleDraftStore.save(_currentDraft());
  }

  Future<void> _clearDraft() async {
    _draftTimer?.cancel();
    await SaleDraftStore.clear();
  }

  Future<void> _restoreDraft() async {
    final draft = await SaleDraftStore.load();
    if (!mounted) return; // left the screen first: keep the stored draft as-is
    if (draft == null || _draftRestored) {
      _suppressDraft = false;
      return;
    }
    _draftRestored = true;
    try {
      setState(() {
        _customerCtrl.text = draft.customer;
        _isWholesale = draft.isWholesale;
        _isShopkeeper = draft.isShopkeeper;
        if (draft.discount.isNotEmpty) _discountCtrl.text = draft.discount;
        if (draft.paid.isNotEmpty) _paidCtrl.text = draft.paid;
        // The saved date is intentionally not restored (see SaleDraft) —
        // the bill is dated "now"; the date picker still allows another day.
        _lines
          ..clear()
          ..addAll(draft.lines);
        if (draft.pendingItemName.trim().isNotEmpty) {
          _itemCtrl.text = draft.pendingItemName;
          final match = _findProductByName(draft.pendingItemName);
          if (match != null) {
            _pickedProduct = match;
            _selectedUnit = defaultUnitFor(match);
            _lastMainPrice = 0.0;
          }
        }
        if (draft.pendingQty.isNotEmpty) _qtyCtrl.text = draft.pendingQty;
        if (draft.pendingPrice.isNotEmpty) {
          _priceCtrl.text = draft.pendingPrice;
          final pp = _pickedProduct;
          if (pp != null) {
            final unit = _selectedUnit.isEmpty ? pp.unit : _selectedUnit;
            _lastMainPrice = pp.toPrimaryUnitRate(double.tryParse(draft.pendingPrice.trim()) ?? 0.0, unit);
          }
        }
      });
    } finally {
      _suppressDraft = false;
    }
    if (draft.worthAnnouncing) {
      _toast(Loc.t('Restored your unsaved sale draft', 'آپ کا غیر محفوظ شدہ سیل ڈرافٹ بحال کر دیا گیا'));
    }
  }

  // ------------------------------------------------------- saved-sale edit

  Future<void> _loadForEdit() async {
    try {
      final edit = await SaleRepository.instance.loadForEdit(widget.editInvoice!);
      if (!mounted) return;
      if (edit == null) {
        _toast('Ye bill nahi mila');
        Navigator.of(context).maybePop();
        return;
      }
      final original = <String, double>{};
      for (final si in edit.items) {
        Product? product;
        for (final p in _products) {
          if (p.barcode == si.barcode) {
            product = p;
            break;
          }
        }
        original[si.barcode] = (original[si.barcode] ?? 0) + saleItemSmallestQty(si, product);
      }
      setState(() {
        _originalSale = edit.sale;
        _originalSmallestByBarcode
          ..clear()
          ..addAll(original);
        _saleDate = DateTime.fromMillisecondsSinceEpoch(edit.sale.createdAt);
        _customerCtrl.text = edit.customerName;
        _forWhomCtrl.text = edit.sale.forWhom;
        _isWholesale = edit.sale.saleType == 'wholesale';
        _isShopkeeper = edit.sale.saleType == 'shopkeeper';
        _discountCtrl.text = edit.sale.discount > 0 ? formatAmount(edit.sale.discount) : '';
        _paidCtrl.text = formatAmount(edit.sale.paid);
        _dueDateMillis = edit.sale.dueDate;
        _paymentMethod = edit.sale.paymentMethod.toLowerCase() == 'bank' ? 'Bank' : 'Cash';
        // A bill saved with 2+ methods re-opens in split mode.
        _splitPayments = List<PayEntry>.of(edit.payments);
        if (_splitPayments.isNotEmpty) {
          _paidCtrl.text = plainAmount(effectivePaidInput(_splitPayments, 0.0));
        }
        _lines
          ..clear()
          ..addAll(edit.lines);
      });
    } on ArgumentError catch (e) {
      _toast(e.message.toString());
    } catch (e) {
      _toast('Bill load nahi hui: $e');
    }
  }

  double get _subtotal => _lines.fold(0.0, (sum, l) => sum + l.amount);

  BillTotals get _totals => DiscountCalculator.compute(
        _subtotal,
        _discountInputTotal, // cashier ka Discount + Mart offers + points
        effectivePaidInput(_splitPayments, double.tryParse(_paidCtrl.text.trim()) ?? 0.0),
      );

  // ------------------------------------------------------------------ save

  Future<void> _save({bool overrideCreditLimit = false, bool skipDuplicateCheck = false}) async {
    if (_saveEntered || _saving) return;
    _saveEntered = true;
    try {
      await _saveImpl(overrideCreditLimit: overrideCreditLimit, skipDuplicateCheck: skipDuplicateCheck);
    } finally {
      _saveEntered = false;
    }
  }

  Future<void> _saveImpl({bool overrideCreditLimit = false, bool skipDuplicateCheck = false}) async {
    if (_lines.isEmpty) {
      _toast('Kam az kam ek item add karen');
      return;
    }
    if (_isEdit && _originalSale == null) return; // bill still loading

    final totals = _totals;
    if (totals.due > 0.009 && _customerCtrl.text.trim().isEmpty) {
      _toast('Due amount ke liye Customer zaroori hai');
      return;
    }

    // Double-bill alert. Skipped on the credit-limit retry (the cashier has
    // already confirmed this exact bill once), like Kotlin's override path.
    if (!skipDuplicateCheck) {
      final dup = await SaleRepository.instance.findDuplicateSale(
        customerName: _customerCtrl.text.trim(),
        total: totals.total,
        saleDateMillis: _saleDate.millisecondsSinceEpoch,
        excludeInvoice: widget.editInvoice,
      );
      if (!mounted) return;
      if (dup != null && !await _confirmDuplicate(dup, totals.total)) return;
    }

    // Cost guard: kisi line ki cost uski sale amount se bohat zyada ho to bill ka profit bigad jayega.
    if (!skipDuplicateCheck) {
      final suspects = [for (final l in _lines) if (isSuspiciousLineCost(l.cost, l.amount)) l];
      if (suspects.isNotEmpty && !await _confirmSuspectCost(suspects)) return;
    }

    // Udhaar se pehle: is customer ka purana baqi late hai ya wada toota? (sirf naya udhaar bill; warning,
    // aur "sirf admin/manager" policy ON ho to cashier ke liye rok.)
    if (!skipDuplicateCheck && !_isEdit && totals.due > 0.009) {
      final risk = await loadCreditRiskByName(_customerCtrl.text.trim());
      if (!mounted) return;
      if (risk.risky && !await _confirmCreditRisk(_customerCtrl.text.trim(), risk)) return;
    }

    // Naam-war khata wala customer (cook / caterer): bill bina "kis ke liye" save na ho — poochho.
    if (!skipDuplicateCheck && !_isEdit && _forWhomCtrl.text.trim().isEmpty) {
      final c = _selectedCustomer;
      if (c != null && subAccountsOn(c.subAccounts)) {
        final pick = await _askForWhom(c);
        if (!mounted || pick == null) return;
        _forWhomCtrl.text = pick; // '' = khud ke liye
      }
    }

    // Bill se zyada diya (purana baqi bhi chukaya?): customer ho to poochho — khate mein jama ya wapas (change).
    final rawPaid = effectivePaidInput(_splitPayments, double.tryParse(_paidCtrl.text.trim()) ?? 0.0);
    final extra = rawPaid - totals.total;
    final hasCustomer = _customerCtrl.text.trim().isNotEmpty;
    if (!skipDuplicateCheck) _extraToAccount = null;
    if (!_isEdit && hasCustomer && extra > 0.009 && _extraToAccount == null) {
      final choice = await _askExtra(_customerCtrl.text.trim(), totals.total, rawPaid, extra);
      if (!mounted || choice == null) return;
      _extraToAccount = choice;
    }

    // Snapshot for the bill preview — _clearAll() wipes the screen after save.
    final previewLines = List<SaleLine>.of(_lines);
    final previewCustomer = _customerCtrl.text.trim();
    final previewForWhom = previewCustomer.isEmpty ? '' : _forWhomCtrl.text.trim();
    final previewDate = _saleDate;
    final previewMethod = _paymentLabel(totals.paid);

    setState(() => _saving = true);
    final stockWarnings = <String>[];
    try {
      final invoice = await SaleRepository.instance.saveSale(
        lines: _lines,
        customerName: _customerCtrl.text.trim(),
        discountInput: _discountInputTotal,
        paidInput: double.tryParse(_paidCtrl.text.trim()) ?? 0.0,
        saleType: rateModeName(_rateMode),
        saleDateMillis: _saleDate.millisecondsSinceEpoch,
        paymentMethod: _paymentMethod,
        payments: _splitPayments,
        overrideCreditLimit: overrideCreditLimit,
        editInvoice: widget.editInvoice,
        stockWarnings: stockWarnings,
        // Sirf udhaar bill par date lagti hai; poora paid ho to 0.
        dueDateMillis: totals.due > 0.009 ? _effectiveDueMillis() : 0,
        forWhom: _customerCtrl.text.trim().isEmpty ? '' : _forWhomCtrl.text.trim(),
        extraToAccount: _extraToAccount == true && extra > 0.009 ? extra : 0,
        extraMethod: _splitPayments.isNotEmpty ? _splitPayments.last.method : _paymentMethod,
      );
      if (!mounted) return;
      // Kotlin SaleSaveSuccess: har stock warning alag toast (save phir bhi ho chuka hai).
      for (final w in stockWarnings) {
        _toast(w);
      }
      if (_isEdit) {
        _toast(Loc.t('Sale updated: $invoice', 'سیل اپ ڈیٹ ہو گئی: $invoice'));
        Navigator.of(context).pop(true);
        return;
      }
      await _afterSaveMart(invoice, _selectedCustomer?.id); // Mart: istemal shuda loyalty points
      // Zaid raqam bill ke saath hi (SaleRepository, ek transaction) purane khate mein ja chuki.
      final extraNote = _extraToAccount == true && extra > 0.009
          ? Loc.t(' · Rs ${formatRound(extra)} to old balance', ' · Rs ${formatRound(extra)} پرانے کھاتے میں')
          : '';
      _extraToAccount = null;
      if (!mounted) return;
      // Saved: the draft must go NOW (not after the debounce) or a kill in
      // the next second would bring the already-saved bill back.
      await _clearDraft();
      final doneEstimate = _fromEstimateId;
      if (doneEstimate != null) {
        _fromEstimateId = null;
        try {
          await EstimateRepository.instance.delete(doneEstimate); // estimate ab sale ban chuka
        } catch (e, st) {
          ErrorLog.note('estimate delete after sale', e, st);
        }
      }
      final doneOrder = _fromOrderId;
      if (doneOrder != null) {
        _fromOrderId = null;
        try {
          await CustomerOrderRepository.instance.markDelivered(doneOrder, invoice); // order poora
        } catch (e, st) {
          ErrorLog.note('order delivered after sale', e, st);
        }
      }
      _toast('Sale saved: $invoice$extraNote');
      final shownTotals = totals;
      _clearAll();
      await _showBillPreview(
        invoice: invoice,
        date: previewDate,
        customer: previewForWhom.isEmpty ? previewCustomer : '$previewCustomer (${Loc.t('for', 'برائے')} $previewForWhom)',
        lines: previewLines,
        subtotal: shownTotals.subtotal,
        discount: shownTotals.discount,
        total: shownTotals.total,
        paid: shownTotals.paid,
        paymentLabel: previewMethod,
        showNew: true,
      );
    } on SaleCreditLimitException catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      if (await _confirmCreditLimit(e) == true && mounted) {
        await _saveImpl(overrideCreditLimit: true, skipDuplicateCheck: true);
      }
      return;
    } on SaleStockException catch (e) {
      _toast(e.message);
    } on ArgumentError catch (e) {
      _toast(e.message.toString());
    } catch (e) {
      _toast('Could not save sale: $e');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  /// Naam-war khata wala customer: "kis ke liye?" — naam (ya '' = khud). null = ruk jao (bill save na ho).
  Future<String?> _askForWhom(Customer c) async {
    final names = mergeNames(subAccountNames(c.subAccounts), _forWhomNames);
    final pick = await showDialog<String>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: Text(Loc.t('${c.name}: for whom is this bill?', '${c.name}: یہ بل کس کے لیے ہے؟')),
        children: [
          for (final n in names)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, n),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Text(n, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
              ),
            ),
          SimpleDialogOption(
            onPressed: () => Navigator.pop(ctx, '\u0000new'),
            child: Row(children: [
              const Icon(Icons.add, size: 20),
              const SizedBox(width: 6),
              Text(Loc.t('New name', 'نیا نام'), style: const TextStyle(fontSize: 16)),
            ]),
          ),
          SimpleDialogOption(
            onPressed: () => Navigator.pop(ctx, ''),
            child: Text(Loc.t('For ${c.name} self', '${c.name} خود کے لیے'), style: const TextStyle(fontSize: 16)),
          ),
          SimpleDialogOption(
            onPressed: () => Navigator.pop(ctx),
            child: Text(Loc.t('Cancel', 'منسوخ'), style: TextStyle(color: ThemeManager.palette.red)),
          ),
        ],
      ),
    );
    if (pick != '\u0000new') return pick;
    if (!mounted) return null;
    await _addForWhomName(c);
    final t = _forWhomCtrl.text.trim();
    return t.isEmpty ? null : t;
  }

  /// Bill se zyada diya: true = purane khate (baqaye) mein jama, false = wapas diya (change), null = ruk jao.
  Future<bool?> _askExtra(String customer, double total, double given, double extra) => showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(Loc.t('Rs ${formatRound(extra)} extra', 'Rs ${formatRound(extra)} زیادہ')),
          content: Text(Loc.t(
            '$customer gave Rs ${formatRound(given)}, bill is Rs ${formatRound(total)}.\nWhat about the extra Rs ${formatRound(extra)}?',
            '$customer نے Rs ${formatRound(given)} دیے، بل Rs ${formatRound(total)} ہے۔\nزائد Rs ${formatRound(extra)} کا کیا کریں؟',
          )),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: Text(Loc.t('Cancel', 'منسوخ'))),
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(Loc.t('Gave change back', 'واپس دے دیے'))),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(Loc.t('Add to old balance', 'پرانے کھاتے میں جمع')),
            ),
          ],
        ),
      );

  void _toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message), duration: const Duration(seconds: 2)));
  }

  // ------------------------------------------------------------------- UI

  /// Sale screen ke keyboard shortcuts.
  Map<ShortcutActivator, VoidCallback> get _shortcuts => {
        const SingleActivator(LogicalKeyboardKey.f2): () => _itemFocus.requestFocus(),
        const SingleActivator(LogicalKeyboardKey.f3): () => _customerFocus.requestFocus(),
        const SingleActivator(LogicalKeyboardKey.f4): () => _discountFocus.requestFocus(),
        const SingleActivator(LogicalKeyboardKey.f6): () {
          if (_splitPayments.isEmpty) _paidFocus.requestFocus();
        },
        const SingleActivator(LogicalKeyboardKey.f7): () => _onSaleTypeChanged(_isShopkeeper ? 0 : (_isWholesale ? 2 : 1)),
        const SingleActivator(LogicalKeyboardKey.f8): _toggleAmountMode,
        const SingleActivator(LogicalKeyboardKey.f9): () { if (!_saving) _save(); },
        const SingleActivator(LogicalKeyboardKey.keyS, control: true): () { if (!_saving) _save(); },
        const SingleActivator(LogicalKeyboardKey.keyP, control: true): _printCurrent,
        if (!_isEdit) ...{
          const SingleActivator(LogicalKeyboardKey.keyQ, control: true): _openQuickSale,
          const SingleActivator(LogicalKeyboardKey.keyH, control: true): _holdBill,
          const SingleActivator(LogicalKeyboardKey.keyR, control: true): _openRecall,
        },
        // Esc: line edit cancel, warna item entry saaf (autocomplete khula ho to wo pehle band hota hai).
        const SingleActivator(LogicalKeyboardKey.escape): () {
          if (_editingIndex != null) {
            _cancelLineEdit();
          } else if (_itemCtrl.text.isNotEmpty || _qtyCtrl.text.isNotEmpty || _priceCtrl.text.isNotEmpty) {
            setState(_clearItemEntry);
          }
          _itemFocus.requestFocus();
        },
      };

  Widget _withShortcuts(Widget child) => CallbackShortcuts(
        bindings: _shortcuts,
        child: Focus(autofocus: true, skipTraversal: true, child: child),
      );

  @override
  Widget build(BuildContext context) {
    // Editing a saved bill is admin-only.
    if (_isEdit && !Session.isAdmin) {
      return const RoleGuard(allowed: {'admin'}, child: SizedBox.shrink());
    }
    if (_isEdit && _originalSale == null) {
      return Scaffold(
        backgroundColor: ThemeManager.palette.bg,
        body: Center(child: CircularProgressIndicator()),
      );
    }
    final returned = _originalSale?.status == 'returned';
    // Kotlin `isTabletWide = screenWidthDp >= 700`.
    final wide = MediaQuery.of(context).size.width >= 700;
    // PC (Windows): baayen hissa chhota — Hold/Recall + date ek patli line mein, firm naam header mein,
    // Customer + Sale type saath saath, taa ke Item ka khana bina scroll ke nazar aaye.
    final desk = DesktopPrefs.wide(MediaQuery.of(context).size.width);

    final headerWidgets = desk
        ? <Widget>[
            _buildSaleHeader(),
            if (returned)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Text(
                  Loc.t('This sale is already Returned', 'یہ سیل پہلے ہی واپس ہو چکی ہے'),
                  style: TextStyle(color: ThemeManager.palette.red, fontWeight: FontWeight.bold),
                ),
              ),
            _shortcutHint(),
            _buildDesktopToolRow(),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(flex: 3, child: _buildCustomerCard()),
                const SizedBox(width: 12),
                Expanded(flex: 2, child: _buildSaleTypeCard()),
              ],
            ),
            _buildItemEntryCard(),
          ]
        : <Widget>[
      _buildSaleHeader(),
      TipBanner(
        id: 'sale',
        text: Loc.t(
            'Type or scan the item → quantity → "Add to Bill". For credit, pick the customer and enter less in Paid — '
                'the rest goes to their khata. Finish with the gold "Save".',
            'آئٹم لکھیں یا اسکین کریں ← مقدار ← "Add to Bill"۔ اُدھار کے لیے کسٹمر چنیں اور Paid کم لکھیں — باقی خود کھاتے میں۔ '
                'آخر میں سنہرا "Save"۔'),
      ),
      if (returned)
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Text(
            Loc.t('This sale is already Returned', 'یہ سیل پہلے ہی واپس ہو چکی ہے'),
            style: TextStyle(color: ThemeManager.palette.red, fontWeight: FontWeight.bold),
          ),
        ),
      _buildActionRow(),
      _buildTopRow(),
      _buildFirmCard(),
      _buildCustomerCard(),
      _buildSaleTypeCard(),
      _buildItemEntryCard(),
    ];

    if (!wide) {
      return _withShortcuts(Scaffold(
        backgroundColor: ThemeManager.palette.bg,
        body: SafeArea(
          child: Column(
            children: [
              Expanded(
                child: SingleChildScrollView(
                  controller: _scrollCtrl,
                  padding: const EdgeInsets.fromLTRB(16, 20, 16, 20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [...headerWidgets, _buildLinesList(), _buildTotalsCard()],
                  ),
                ),
              ),
              _buildSaveBar(),
            ],
          ),
        ),
      ));
    }

    // Tablet (>= 700dp): Kotlin twoPane — left = customer/item entry (scroll),
    // right = billed items (apni scroll) + Total/Payment/Save neeche pinned.
    return _withShortcuts(Scaffold(
      backgroundColor: ThemeManager.palette.bg,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                flex: 13,
                child: SingleChildScrollView(
                  controller: _scrollCtrl,
                  padding: const EdgeInsets.fromLTRB(4, 20, 16, 20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: headerWidgets,
                  ),
                ),
              ),
              VerticalDivider(width: 1, thickness: 1, color: ThemeManager.palette.border),
              Expanded(
                flex: 10,
                child: LayoutBuilder(
                  builder: (context, box) => Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(
                        child: SingleChildScrollView(
                          padding: const EdgeInsets.fromLTRB(16, 20, 4, 8),
                          child: _buildLinesList(inline: true),
                        ),
                      ),
                      // Billing card ki ooncha'i hadd mein (keyboard khula ho to bhi): warna wo poori jagah
                      // le kar billed items chupa deta tha. Hadd se zyada ho to card apne andar scroll hota hai.
                      ConstrainedBox(
                        constraints: BoxConstraints(maxHeight: box.maxHeight * 0.38),
                        child: SingleChildScrollView(
                          padding: const EdgeInsets.fromLTRB(16, 0, 4, 0),
                          child: _buildTotalsCard(),
                        ),
                      ),
                      _buildSaveBar(),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    ));
  }

}
