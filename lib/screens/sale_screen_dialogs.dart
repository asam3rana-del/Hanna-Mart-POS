part of 'sale_screen.dart';

// _SaleScreenState ka hissa — sale_screen.dart se alag kiya (sirf jagah badli, code wahi; setState => _set).
extension _SaleDialogs on _SaleScreenState {
  // ------------------------------------------------------- Return / Delete

  Future<bool> _confirm(String title, String message, String okLabel, {Color? okColor}) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(Loc.t('Cancel', 'منسوخ'))),
          FilledButton(
            style: okColor == null ? null : FilledButton.styleFrom(backgroundColor: okColor),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(okLabel),
          ),
        ],
      ),
    );
    return ok == true;
  }

  /// Sale return ki receipt: customer ko dikhane ke liye ke maal wapas hua aur balance kam hua.
  Future<void> _showReturnReceipt(
    SaleReturnResult res,
    List<({String name, double qty, String unit, double rate, double amount})> lines,
  ) async {
    final repo = UserRepository.instance;
    final text = buildSaleReturnText(
      shopName: (await repo.getSetting('shop_name')) ?? '',
      shopOwner: (await repo.getSetting('shop_owner')) ?? '',
      shopPhone: (await repo.getSetting('shop_phone')) ?? '',
      invoice: res.invoice,
      date: DateTime.now(),
      customer: res.customerName.isEmpty ? _customerCtrl.text.trim() : res.customerName,
      lines: lines,
      returnedTotal: res.returnedTotal,
      balanceBefore: res.customerBalanceBefore,
      balanceAfter: res.customerBalanceAfter,
    );
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(Loc.t('Return receipt', 'واپسی کی رسید')),
        content: SingleChildScrollView(
          child: Container(
            width: double.maxFinite,
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(color: ThemeManager.palette.bg, borderRadius: BorderRadius.circular(8)),
            child: Text(text, style: const TextStyle(fontFamily: 'monospace', fontSize: 12.5)),
          ),
        ),
        actions: [
          TextButton.icon(
            icon: const Icon(Icons.copy, size: 18),
            label: Text(Loc.t('Copy', 'کاپی')),
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: whatsAppMono(text)));
              if (ctx.mounted) Navigator.pop(ctx);
              _toast(Loc.t('Receipt copied', 'رسید کاپی ہو گئی'));
            },
          ),
          FilledButton.icon(
            icon: const Icon(Icons.share, size: 18),
            label: Text(Loc.t('Share', 'شیئر')),
            onPressed: () async {
              Navigator.pop(ctx);
              try {
                await Share.share(whatsAppMono(text));
              } catch (_) {
                await Clipboard.setData(ClipboardData(text: whatsAppMono(text)));
                _toast(Loc.t('Receipt copied', 'رسید کاپی ہو گئی'));
              }
            },
          ),
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(Loc.t('Close', 'بند کریں'))),
        ],
      ),
    );
  }

  Future<void> _returnSale() async {
    final invoice = widget.editInvoice;
    if (invoice == null) return;
    final ok = await _confirm(
      Loc.t('Return Sale', 'سیل واپس کریں'),
      Loc.t(
        'The items go back to stock, the customer balance is reversed and the sale is marked Returned. Continue?',
        'آئٹمز واپس اسٹاک میں جائیں گے، کسٹمر بیلنس واپس ہوگا اور سیل "واپس" نشان زد ہوگی۔ جاری رکھیں؟',
      ),
      Loc.t('Return', 'واپس'),
      okColor: ThemeManager.palette.amber,
    );
    if (!ok || !mounted) return;
    // Receipt ke liye lines (bill pop hone se pehle).
    final returnedLines = [
      for (final l in _lines) (name: l.itemName, qty: l.qty, unit: l.unit, rate: l.unitPrice, amount: l.amount),
    ];
    _set(() => _saving = true);
    try {
      final res = await SaleRepository.instance.returnSale(invoice);
      if (!mounted) return;
      _toast(Loc.t('Sale returned', 'سیل واپس ہو گئی'));
      await _showReturnReceipt(res, returnedLines);
      if (mounted) Navigator.of(context).pop(true);
    } on ArgumentError catch (e) {
      _toast(e.message.toString());
    } catch (e) {
      _toast('Return nahi ho saki: $e');
    } finally {
      if (mounted) _set(() => _saving = false);
    }
  }

  Future<void> _deleteSale() async {
    final invoice = widget.editInvoice;
    if (invoice == null) return;
    final ok = await _confirm(
      Loc.t('Delete Sale', 'سیل حذف کریں'),
      Loc.t(
        'This will remove the bill and reverse its stock and customer balance effect. Continue?',
        'یہ بل حذف کر دے گا اور اس کا اسٹاک اور کسٹمر بیلنس پر اثر واپس کر دے گا۔ جاری رکھیں؟',
      ),
      Loc.t('Delete', 'حذف کریں'),
      okColor: ThemeManager.palette.red,
    );
    if (!ok || !mounted) return;
    _set(() => _saving = true);
    try {
      await SaleRepository.instance.deleteSale(invoice);
      if (!mounted) return;
      _toast(Loc.t('Sale deleted', 'سیل حذف ہو گئی'));
      Navigator.of(context).pop(true);
    } on ArgumentError catch (e) {
      _toast(e.message.toString());
    } catch (e) {
      _toast('Delete nahi ho saki: $e');
    } finally {
      if (mounted) _set(() => _saving = false);
    }
  }

  // ------------------------------------------------------------------ Print

  /// Print / Share entry (overflow menu in Kotlin). Only a SAVED bill has an
  /// invoice number, so a new unsaved sale is asked to be saved first.
  Future<void> _printCurrent() async {
    final invoice = widget.editInvoice;
    if (invoice == null) {
      _toast(Loc.t('Save the sale first', 'پہلے سیل محفوظ کریں'));
      return;
    }
    if (_lines.isEmpty) return;
    final t = _totals;
    await _showBillPreview(
      invoice: invoice,
      date: _saleDate,
      customer: _customerCtrl.text.trim(),
      lines: List<SaleLine>.of(_lines),
      subtotal: t.subtotal,
      discount: t.discount,
      total: t.total,
      paid: t.paid,
      paymentLabel: _paymentLabel(t.paid),
    );
  }

  /// Bill Preview screen (print / WhatsApp / copy) — after a save and from Print.
  Future<void> _showBillPreview({
    required String invoice,
    required DateTime date,
    required String customer,
    required List<SaleLine> lines,
    required double subtotal,
    required double discount,
    required double total,
    required double paid,
    required String paymentLabel,
    bool showNew = false,
  }) async {
    if (!mounted) return;
    await BillPreviewScreen.open(
      context,
      BillDoc(
        isPurchase: false,
        ref: invoice,
        date: date,
        partyName: customer,
        items: [
          for (final l in lines) BillItem(name: l.itemName, qty: l.qty, unit: l.unit, rate: l.unitPrice, amount: l.amount),
        ],
        subtotal: subtotal,
        discount: discount,
        total: total,
        paid: paid,
        paymentMethod: paymentLabel,
      ),
      showNewBill: showNew,
      justSaved: showNew,
    );
  }

  /// Purana baqi late / wada toota: udhaar dene se pehle poochho. true = phir bhi udhaar do.
  Future<bool> _confirmCreditRisk(String name, CreditRisk r) async {
    final lines = <String>[
      if (r.lateAmount > 0.009)
        Loc.t('Rs ${formatQty(r.lateAmount)} is late (oldest by ${r.maxDaysLate} days).',
            'Rs ${formatQty(r.lateAmount)} late hai (sab se purana ${r.maxDaysLate} din).'),
      if (r.promiseBroken) Loc.t('Last payment promise was broken.', 'Pichla payment ka wada toot gaya.'),
    ];
    final mayOverride = await CreditOverridePolicy.currentUserMayOverride();
    if (!mounted) return false;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(Loc.t('Old dues pending — $name', 'Purana baqi — $name')),
        content: Text('${lines.join('\n')}\n\n${mayOverride ? Loc.t('Give more credit anyway?', 'Phir bhi udhaar dein?') : Loc.t('Only admin or manager can give more credit to this customer.', 'Is customer ko mazeed udhaar sirf admin ya manager de sakta hai.')}'),
        actions: mayOverride
            ? [
                TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(Loc.t('Cancel', 'منسوخ'))),
                FilledButton(
                  style: FilledButton.styleFrom(backgroundColor: ThemeManager.palette.red),
                  onPressed: () => Navigator.pop(ctx, true),
                  child: Text(Loc.t('Give credit', 'Udhaar dein')),
                ),
              ]
            : [TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('OK'))],
      ),
    );
    return ok == true;
  }

  /// "Save Anyway?" prompt — a shopkeeper can knowingly let a trusted customer
  /// go over their limit, so this asks instead of hard-blocking.
  Future<bool?> _confirmCreditLimit(SaleCreditLimitException e) async {
    if (!await CreditOverridePolicy.currentUserMayOverride()) {
      if (!mounted) return false;
      return showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(Loc.t('Credit Limit Exceeded', 'کریڈٹ لیمٹ سے تجاوز')),
          content: Text(
            '${e.customerName} ki credit limit Rs.${formatQty(e.creditLimit)} hai. '
            'Ye bill save karne ke baad balance Rs.${formatQty(e.projectedBalance)} ho jayega.\n\n'
            'Is bill ko sirf admin ya manager "Save Anyway" kar sakta hai.',
          ),
          actions: [TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('OK'))],
        ),
      );
    }
    if (!mounted) return false;
    return showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(Loc.t('Credit Limit Exceeded', 'کریڈٹ لیمٹ سے تجاوز')),
        content: Text(
          '${e.customerName} ki credit limit Rs.${formatQty(e.creditLimit)} hai. '
          'Ye bill save karne ke baad balance Rs.${formatQty(e.projectedBalance)} ho jayega.\n\n'
          'Phir bhi save karen?',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(Loc.t('Cancel', 'منسوخ'))),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: ThemeManager.palette.red),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(Loc.t('Save Anyway', 'پھر بھی محفوظ کریں')),
          ),
        ],
      ),
    );
  }

  // ------------------------------------------------------------- Quick Sale

  Future<void> _openQuickSale() async {
    final top = await SaleRepository.instance.topProductNames();
    if (!mounted) return;
    final request = await showQuickSaleDialog(
      context,
      products: _products,
      customers: _customers,
      topNames: top,
    );
    if (request == null || !mounted) return;
    await _submitQuickSale(request);
  }

  Future<void> _submitQuickSale(QuickSaleRequest r, {bool overrideCreditLimit = false}) async {
    try {
      final result = await SaleRepository.instance.saveQuickSale(
        product: r.product,
        qty: r.qty,
        price: r.price,
        unit: r.unit,
        customerName: r.customerName,
        overrideCreditLimit: overrideCreditLimit,
      );
      HapticFeedback.mediumImpact(); // Kotlin QuickSaleSuccess -> vibrateShort()
      _toast(result.isCredit
          ? 'Quick Sale (credit) saved: ${result.invoice}'
          : 'Quick Sale saved: ${result.invoice}');
      final shortNeeded = r.product.toSmallestUnits(r.qty, r.unit);
      if (shortNeeded > r.product.stock) {
        _toast(StockPolicy.shortWarning(r.product.name, r.product.stock, shortNeeded, r.product.smallestUnitName()));
      }
      // Credit quick sale: normal sale ki tarah poori slip (Prev / Net Balance + shukriya) kholo.
      if (result.isCredit && mounted) {
        final amount = (r.qty * r.price).roundToDouble();
        await _showBillPreview(
          invoice: result.invoice,
          date: DateTime.now(),
          customer: r.customerName.trim(),
          lines: [
            SaleLine(
              itemName: r.product.name,
              barcode: r.product.barcode,
              qty: r.qty,
              unit: r.unit,
              unitPrice: r.price,
              cost: 0.0,
              amount: amount,
            ),
          ],
          subtotal: amount,
          discount: 0.0,
          total: amount,
          paid: 0.0,
          paymentLabel: 'Credit',
          showNew: true,
        );
      }
    } on SaleCreditLimitException catch (e) {
      if (!mounted) return;
      if (await _confirmCreditLimit(e) == true && mounted) {
        await _submitQuickSale(r, overrideCreditLimit: true);
      }
    } on SaleStockException catch (e) {
      _toast(e.message);
    } on ArgumentError catch (e) {
      _toast(e.message.toString());
    } catch (e) {
      _toast('Quick Sale save nahi hui: $e');
    }
  }

  // ---------------------------------------------------------- Hold / Recall

  Future<void> _holdBill() async {
    if (_lines.isEmpty) {
      _toast('Add items pehle, phir hold karen');
      return;
    }
    final payload = encodeHold(HeldSaleDraft(
      customerName: _customerCtrl.text.trim(),
      isWholesale: _isWholesale,
        isShopkeeper: _isShopkeeper,
      isCash: _customerCtrl.text.trim().isEmpty,
      discountText: _discountCtrl.text.trim(),
      lines: List.of(_lines),
    ));
    try {
      await SaleRepository.instance.holdBill(payload);
      if (!mounted) return;
      _toast('Bill hold ho gayi');
      _clearAll();
    } catch (e) {
      _toast('Hold nahi ho saki: $e');
    }
  }

  Future<void> _openRecall() async {
    final held = await SaleRepository.instance.heldBills();
    if (!mounted) return;
    final choice = await showHeldBillsDialog(context, held);
    if (choice == null || !mounted) return;

    if (choice.action == HeldBillAction.delete) {
      await SaleRepository.instance.deleteHeldBill(choice.bill);
      _toast('Held bill hata di');
      return;
    }

    // Recall replaces the bill on screen (same as Android) — don't silently
    // throw away items the cashier is in the middle of entering.
    if (_lines.isNotEmpty) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(Loc.t('Recall', 'ریکال')),
          content: Text(Loc.t('Current bill items will be replaced. Recall?', 'موجودہ بل کی آئٹمز بدل جائیں گی۔ ریکال کریں؟')),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(Loc.t('Cancel', 'منسوخ'))),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(Loc.t('Recall', 'ریکال'))),
          ],
        ),
      );
      if (ok != true || !mounted) return;
    }

    final draft = decodeHold(choice.bill.payload);
    _set(() {
      _editingIndex = null;
      _clearItemEntry();
      _customerCtrl.text = draft.customerName;
      _isWholesale = draft.isWholesale;
        _isShopkeeper = draft.isShopkeeper;
      _discountCtrl.text = draft.discountText;
      _paidCtrl.clear();
      _splitPayments = [];
      _lines
        ..clear()
        ..addAll(draft.lines);
    });
    await SaleRepository.instance.deleteHeldBill(choice.bill);
  }

  // ------------------------------------------------- Split payment / extras

  /// Label shown on the bill ("Cash", "Cash + Bank", "Credit").
  // ---- Due date (udhaar bill par payment ki date) ----
  /// Chune hue customer ki default muddat (din), 0 = nahi.
  int _customerDueDays() {
    final name = _customerCtrl.text.trim().toLowerCase();
    if (name.isEmpty) return 0;
    for (final c in _customers) {
      if (c.name.toLowerCase() == name) return c.dueDays;
    }
    return 0;
  }

  Future<void> _loadShopDueDays() async {
    try {
      final raw = await UserRepository.instance.getSetting(kDueDaysSetting);
      if (mounted) _set(() => _shopDueDays = parseShopDueDays(raw));
    } catch (_) {}
  }

  /// Haath se chuni date; na ho aur naya bill ho to customer ki default muddat, wo bhi na ho to dukaan ki
  /// default muddat (bill date + din). Is se udhaar bill kabhi "date nahi" ban kar reminders se bahar nahi rehta.
  int _effectiveDueMillis() {
    if (_dueDateMillis > 0) return _dueDateMillis;
    final days = _isEdit ? 0 : effectiveDueDays(customerDays: _customerDueDays(), shopDays: _shopDueDays);
    if (days <= 0) return 0;
    final base = DateTime(_saleDate.year, _saleDate.month, _saleDate.day);
    return base.add(Duration(days: days)).millisecondsSinceEpoch;
  }

  Future<void> _pickDueDate() async {
    final base = DateTime(_saleDate.year, _saleDate.month, _saleDate.day);
    final initial = _dueDateMillis > 0 ? DateTime.fromMillisecondsSinceEpoch(_dueDateMillis) : base.add(const Duration(days: 7));
    final picked = await showDatePicker(
      context: context,
      initialDate: initial.isBefore(base) ? base : initial,
      firstDate: base,
      lastDate: base.add(const Duration(days: 3650)),
      helpText: 'Payment ki date',
    );
    if (picked != null && mounted) {
      _set(() => _dueDateMillis = DateTime(picked.year, picked.month, picked.day).millisecondsSinceEpoch);
    }
  }

  Widget _buildDueDateRow() {
    final p = ThemeManager.palette;
    final shownMillis = _effectiveDueMillis();
    final has = shownMillis > 0;
    final auto = _dueDateMillis == 0 && has;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Wrap(spacing: 6, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
        Text('📅 ${Loc.t('Due date', 'ادائیگی کی تاریخ')}:',
            style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold, color: p.textMuted)),
        ActionChip(
          label: Text(has
              ? '${DateFormat('dd MMM yyyy').format(DateTime.fromMillisecondsSinceEpoch(shownMillis))}${auto ? ' (auto)' : ''}'
              : Loc.t('Set date', 'تاریخ چنیں')),
          onPressed: _pickDueDate,
        ),
      ]),
    );
  }

  String _paymentLabel(double paid) {
    final l = paymentMethodLabel(paid: paid, payments: _splitPayments, singleMethod: _paymentMethod);
    return l == 'credit' ? 'Credit' : l;
  }

  Future<bool> _confirmSuspectCost(List<SaleLine> suspects) async {
    final showFigures = Session.isAdminOrManager;
    final names = suspects.map((l) => l.itemName).take(5).join(', ');
    final detail = showFigures
        ? suspects
            .take(5)
            .map((l) => '${l.itemName}: cost Rs ${l.cost.toStringAsFixed(0)}, sale Rs ${l.amount.toStringAsFixed(0)}')
            .join('\n')
        : names;
    final choice = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(Loc.t('Cost shak wali hai', 'لاگت مشکوک ہے')),
        content: Text(Loc.t(
          'In items ki cost sale amount se bohat zyada lag rahi hai:\n$detail\n\n'
              'Is se bill ka profit bohat minus aayega. Product ki unit/cost check karen. Phir bhi save karen?'
              '${showFigures ? '\n\n"Cost theek karo" = item ki cost aakhri purchase rate par.' : ''}',
          'ان آئٹمز کی لاگت سیل رقم سے بہت زیادہ لگ رہی ہے:\n$detail\n\n'
              'اس سے بل کا منافع بہت منفی آئے گا۔ پروڈکٹ کی یونٹ/لاگت چیک کریں۔ پھر بھی محفوظ کریں؟'
              '${showFigures ? '\n\n"لاگت درست کریں" = آئٹم کی لاگت آخری خریداری ریٹ پر۔' : ''}',
        )),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, 'back'), child: Text(Loc.t('Go Back', 'واپس جائیں'))),
          if (showFigures)
            TextButton(
              onPressed: () => Navigator.pop(ctx, 'fix'),
              child: Text(Loc.t('Cost theek karo', 'لاگت درست کریں')),
            ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, 'save'),
            child: Text(Loc.t('Save Anyway', 'پھر بھی محفوظ کریں')),
          ),
        ],
      ),
    );
    if (choice == 'save') return true;
    if (choice != 'fix' || !mounted) return false;
    final fixedCount = await _fixSuspectCosts(suspects);
    if (!mounted) return false;
    if (fixedCount == 0) {
      _toast('Aakhri purchase rate nahi mila (ya wo bhi sale se zyada hai) — product ki cost / unit khud check karen');
      return false;
    }
    final still = [for (final l in _lines) if (isSuspiciousLineCost(l.cost, l.amount)) l];
    if (still.isEmpty) {
      _toast('Cost theek ho gayi — bill save ho raha hai');
      return true;
    }
    return _confirmSuspectCost(still);
  }

  /// Shak wali lines ke products ki cost aakhri purchase rate par, aur cart ki lines ki cost dobara.
  /// Kitne products theek hue wapas deta hai.
  Future<int> _fixSuspectCosts(List<SaleLine> suspects) async {
    final repo = CostCheckRepository.instance;
    final fixed = <String, Product>{};
    for (final barcode in {for (final l in suspects) l.barcode}) {
      final p = await ProductRepository.instance.find(barcode);
      if (p == null) continue;
      final rate = await repo.lastPurchaseRate(p);
      if (rate == null) continue;
      // Naye rate par bhi line shak wali rahe to masla cost nahi (unit/rate) — chhor do.
      final perSmallest = costPerSmallestOf(rate, p.smallestUnitFactor());
      final stillBad = suspects.any((l) =>
          l.barcode == barcode && isSuspiciousLineCost(perSmallest * p.toSmallestUnits(l.qty, l.unit), l.amount));
      if (stillBad) continue;
      fixed[barcode] = p.copyWith(cost: rate);
    }
    if (fixed.isEmpty) return 0;
    try {
      await repo.applyCosts({for (final e in fixed.entries) e.key: e.value.cost});
    } catch (e) {
      _toast(e.toString());
      return 0;
    }
    if (!mounted) return fixed.length;
    _set(() {
      for (var i = 0; i < _lines.length; i++) {
        final l = _lines[i];
        final p = fixed[l.barcode];
        if (p == null) continue;
        final cost = costPerSmallestOf(p.cost, p.smallestUnitFactor()) * p.toSmallestUnits(l.qty, l.unit);
        _lines[i] = l.copyWith(cost: cost);
      }
    });
    return fixed.length;
  }

  Future<bool> _confirmDuplicate(Sale dup, double total) async {
    final fmt = DateFormat('dd MMM yyyy, hh:mm a');
    final who = _customerCtrl.text.trim().isEmpty ? 'Walk-in' : _customerCtrl.text.trim();
    final when = fmt.format(DateTime.fromMillisecondsSinceEpoch(dup.createdAt));
    final amount = total.toStringAsFixed(0);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(Loc.t('Possible Duplicate Bill', 'ممکنہ ڈپلیکیٹ بل')),
        content: Text(Loc.t(
          'A sale for $who of Rs $amount was already saved on $when (Invoice #${dup.invoice}).\n\nSave this one anyway?',
          '$who کے لیے Rs $amount کی سیل پہلے ہی $when کو محفوظ ہو چکی ہے (انوائس نمبر ${dup.invoice})۔\n\nکیا پھر بھی محفوظ کریں؟',
        )),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(Loc.t('Cancel', 'منسوخ کریں'))),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(Loc.t('Save Anyway', 'پھر بھی محفوظ کریں')),
          ),
        ],
      ),
    );
    return ok == true;
  }

  void _applySplitPayments(List<PayEntry> entries) {
    _set(() {
      _splitPayments = entries;
      _paidCtrl.text = plainAmount(effectivePaidInput(entries, 0.0));
    });
  }

  void _clearSplitPayments() {
    _set(() => _splitPayments = []);
  }

  /// Rs 300 Cash + Rs 200 Bank on one bill. Mirrors openSplitPaymentDialog().
  Future<void> _openSplitPaymentDialog() async {
    const methods = ['Cash', 'Bank'];
    final rows = <({String method, TextEditingController amount})>[];
    void addRow(String method, double amount) {
      rows.add((method: method, amount: TextEditingController(text: amount > 0 ? plainAmount(amount) : '')));
    }

    // Rows keep their method in a parallel mutable list (records are immutable).
    final rowMethods = <String>[];
    void addRowM(String method, double amount) {
      addRow(method, amount);
      rowMethods.add(method);
    }

    if (_splitPayments.isNotEmpty) {
      for (final p in _splitPayments) {
        addRowM(p.method, p.amount);
      }
    } else {
      // Two blank rows nudge the cashier toward actually splitting.
      addRowM('Cash', 0);
      addRowM('Bank', 0);
    }
    final billTotal = _totals.total;
    final hadSplit = _splitPayments.isNotEmpty;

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
                  Loc.t('Bill Total: Rs ${formatRound(billTotal)}', 'بل کل: Rs ${formatRound(billTotal)}'),
                  style: TextStyle(fontSize: 12.5, color: ThemeManager.palette.textMuted),
                ),
                const SizedBox(height: 8),
                for (var i = 0; i < rows.length; i++)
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
                            controller: rows[i].amount,
                            textAlign: TextAlign.end,
                            keyboardType: const TextInputType.numberWithOptions(decimal: true),
                            decoration: const InputDecoration(hintText: '0', isDense: true),
                          ),
                        ),
                        IconButton(
                          tooltip: Loc.t('Remove', 'ہٹائیں'),
                          icon: Icon(Icons.close, color: ThemeManager.palette.red, size: 20),
                          onPressed: () => setD(() {
                            rows[i].amount.dispose();
                            rows.removeAt(i);
                            rowMethods.removeAt(i);
                          }),
                        ),
                      ],
                    ),
                  ),
                TextButton(
                  onPressed: () => setD(() => addRowM('Cash', 0)),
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
                for (var i = 0; i < rows.length; i++) {
                  final amt = parseMoneyOrWarn(ctx, rows[i].amount.text, 'Payment Amount', 'ادائیگی کی رقم');
                  if (amt == null) return; // invalid text: warned, keep dialog open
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
    for (final r in rows) {
      r.amount.dispose();
    }
    if (result == null || !mounted) return;
    if (result.isEmpty) {
      _clearSplitPayments();
    } else {
      _applySplitPayments(result);
    }
  }

  /// Full "New Customer" form (Name*, Phone, Credit Limit, Opening Balance)
  /// so a customer added mid-sale isn't missing the details normally filled
  /// in from the Customers screen. Mirrors promptAddCustomer().
  Future<void> _promptAddCustomer() async {
    final nameCtrl = TextEditingController(text: _customerCtrl.text.trim());
    final phoneCtrl = TextEditingController();
    final limitCtrl = TextEditingController();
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
        title: Text(Loc.t('New Customer', 'نیا کسٹمر')),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              field('NAME *', nameCtrl, hint: 'Customer name'),
              field('PHONE (OPTIONAL)', phoneCtrl, type: TextInputType.phone, hint: 'Phone'),
              field('CREDIT LIMIT (OPTIONAL)', limitCtrl, type: decimal, hint: 'Credit limit'),
              field('OPENING BALANCE (RS, IF ANY PREVIOUS DUE)', openingCtrl, type: decimal, hint: 'Opening balance'),
            ],
          ),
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
              final limit = parseMoneyOrWarn(ctx, limitCtrl.text, 'Credit Limit', 'کریڈٹ حد');
              if (limit == null) return;
              final opening = parseMoneyOrWarn(ctx, openingCtrl.text, 'Opening Balance', 'افتتاحی بیلنس');
              if (opening == null) return;
              final exists = _customers.any((c) => c.name.toLowerCase() == name.toLowerCase());
              if (exists) {
                _toast(Loc.t('"$name" already exists', '"$name" پہلے سے موجود ہے'));
                return;
              }
              await CustomerRepository.instance.insert(Customer(
                name: name,
                phone: phoneCtrl.text.trim(),
                creditLimit: limit,
                openingBalance: opening,
                updatedAt: DateTime.now().millisecondsSinceEpoch,
              ));
              if (ctx.mounted) Navigator.pop(ctx, name);
            },
            child: Text(Loc.t('Add', 'شامل کریں')),
          ),
        ],
      ),
    );
    nameCtrl.dispose();
    phoneCtrl.dispose();
    limitCtrl.dispose();
    openingCtrl.dispose();
    if (added == null || !mounted) return;
    _set(() => _customerCtrl.text = added);
    _toast(Loc.t('Customer added: $added', 'کسٹمر شامل ہو گیا: $added'));
  }
}
