part of 'sale_screen.dart';

// ESTIMATE (Dec 2026): bill sirf banwana — stock / khata / cash par koi asar nahi. Baad mein "Sale banao".
extension _SaleEstimate on _SaleScreenState {
  /// Chhota gol button (Estimate / Order): ek hi menu — bill par items hon to "estimate" / "order + advance",
  /// hamesha "estimates" aur "dene baqi orders" ki list.
  Future<void> _estimateAction() async {
    final openOrders = await CustomerOrderRepository.instance.openCount();
    if (!mounted) return;
    final hasItems = _lines.isNotEmpty;
    final choice = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          if (hasItems) ...[
            ListTile(
              leading: const Icon(Icons.inventory_2_outlined),
              title: Text(Loc.t('Take order + advance', 'آرڈر + ایڈوانس لیں')),
              subtitle: Text(Loc.t('Goods later; advance goes to customer khata', 'سامان بعد میں؛ ایڈوانس گاہک کے کھاتے میں')),
              onTap: () => Navigator.pop(ctx, 'order'),
            ),
            ListTile(
              leading: const Icon(Icons.request_quote_outlined),
              title: Text(Loc.t('Save this bill as estimate', 'یہ بل تخمینہ بنا کر رکھیں')),
              subtitle: Text(Loc.t('Stock and khata will not change', 'اسٹاک اور کھاتہ نہیں بدلے گا')),
              onTap: () => Navigator.pop(ctx, 'save'),
            ),
            const Divider(height: 8),
          ],
          ListTile(
            leading: const Icon(Icons.local_shipping_outlined),
            title: Text(Loc.t('Orders to deliver', 'دینے باقی آرڈرز')),
            trailing: openOrders > 0
                ? Badge(label: Text('$openOrders'), backgroundColor: ThemeManager.palette.accent,
                    textColor: ThemeManager.palette.onAccent)
                : null,
            onTap: () => Navigator.pop(ctx, 'orders'),
          ),
          ListTile(
            leading: const Icon(Icons.list_alt_outlined),
            title: Text(Loc.t('Saved estimates', 'محفوظ تخمینے')),
            onTap: () => Navigator.pop(ctx, 'list'),
          ),
          const SizedBox(height: 8),
        ]),
      ),
    );
    if (!mounted || choice == null) return;
    switch (choice) {
      case 'list':
        return _openEstimates();
      case 'orders':
        return _openOrders();
      case 'order':
        return _newOrder();
      default:
        return _saveEstimate();
    }
  }

  Future<void> _saveEstimate() async {
    final draft = HeldSaleDraft(
      customerName: _customerCtrl.text.trim(),
      isWholesale: _isWholesale,
      isShopkeeper: _isShopkeeper,
      isCash: _customerCtrl.text.trim().isEmpty,
      discountText: _discountCtrl.text.trim(),
      lines: List.of(_lines),
    );
    final Estimate est;
    try {
      est = await EstimateRepository.instance.save(draft);
    } catch (e) {
      _toast(Loc.t('Estimate not saved: $e', 'تخمینہ محفوظ نہیں ہوا: $e'));
      return;
    }
    if (!mounted) return;
    _clearAll(); // Hold jaisa: screen agle gahak ke liye khali; estimate list mein mehfooz
    final share = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        icon: Icon(Icons.check_circle, color: ThemeManager.palette.teal, size: 40),
        title: Text(Loc.t('Estimate saved', 'تخمینہ محفوظ ہو گیا')),
        content: Text('${est.number}\n${slipMoney(est.totals.total)}\n\n'
            '${Loc.t('Send it to the customer?', 'گاہک کو بھیجیں؟')}'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(Loc.t('Done', 'ٹھیک ہے'))),
          FilledButton.icon(
            onPressed: () => Navigator.pop(ctx, true),
            icon: const Icon(Icons.share_outlined, size: 18),
            label: Text(Loc.t('PDF / WhatsApp', 'پی ڈی ایف / واٹس ایپ')),
          ),
        ],
      ),
    );
    if (share != true || !mounted) return;
    final shop = await loadShopHeader();
    if (!mounted) return;
    await shareSlip(context, estimateSlipData(est, shopName: shop.name, shopPhone: shop.phone),
        fallbackText: estimateText(est, shopName: shop.name));
  }

  Future<void> _openEstimates() async {
    final picked = await Navigator.of(context)
        .push<Estimate>(MaterialPageRoute(builder: (_) => const EstimatesScreen(pickForSale: true)));
    if (picked == null || !mounted) return;
    if (_lines.isNotEmpty) {
      final ok = await AppDialogs.confirm(
        context,
        title: Loc.t('Make sale', 'سیل بنائیں'),
        message: Loc.t('Current bill items will be replaced by the estimate.', 'موجودہ بل کی آئٹمز تخمینے سے بدل جائیں گی۔'),
        okLabel: Loc.t('Replace', 'بدلیں'),
      );
      if (!ok || !mounted) return;
    }
    final d = picked.draft;
    _set(() {
      _editingIndex = null;
      _clearItemEntry();
      _customerCtrl.text = d.customerName;
      _isWholesale = d.isWholesale;
      _isShopkeeper = d.isShopkeeper;
      _discountCtrl.text = d.discountText;
      _paidCtrl.clear();
      _splitPayments = [];
      _lines
        ..clear()
        ..addAll(d.lines);
      _fromEstimateId = picked.id; // sale save hote hi ye estimate mit jayega
      _fromOrderId = null;
    });
    _toast(Loc.t('Estimate ${picked.number} loaded — check rates, then save the sale',
        'تخمینہ ${picked.number} آ گیا — ریٹ دیکھ کر سیل محفوظ کریں'));
  }
}

// ORDER + ADVANCE (Dec 2026) — dekhein models/customer_order.dart.
extension _SaleOrder on _SaleScreenState {
  Future<void> _newOrder() async {
    final name = _customerCtrl.text.trim();
    if (name.isEmpty) {
      _toast(Loc.t('Select the customer first (order is kept in their name)', 'پہلے گاہک منتخب کریں (آرڈر اسی کے نام ہوگا)'));
      return;
    }
    final draft = HeldSaleDraft(
      customerName: name,
      isWholesale: _isWholesale,
      isShopkeeper: _isShopkeeper,
      isCash: false,
      discountText: _discountCtrl.text.trim(),
      lines: List.of(_lines),
    );
    final total = DiscountCalculator.compute(
            draft.lines.fold(0.0, (s, l) => s + l.amount), double.tryParse(draft.discountText) ?? 0.0, 0)
        .total;
    final form = await showDialog<_OrderForm>(context: context, builder: (_) => _OrderDialog(customer: name, total: total));
    if (form == null || !mounted) return;
    final CustomerOrder order;
    try {
      order = await CustomerOrderRepository.instance.create(
        draft: draft,
        phone: form.phone,
        advance: form.advance,
        advanceMethod: form.method,
        deliveryDate: form.deliveryDate,
        note: form.note,
      );
    } catch (e) {
      _toast(Loc.t('Order not saved: $e', 'آرڈر محفوظ نہیں ہوا: $e'));
      return;
    }
    if (!mounted) return;
    _clearAll();
    final share = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        icon: Icon(Icons.check_circle, color: ThemeManager.palette.teal, size: 40),
        title: Text(Loc.t('Order saved', 'آرڈر محفوظ ہو گیا')),
        content: Text('${order.number} · ${order.customerName}\n'
            '${Loc.t('Total', 'کل')}: ${slipMoney(order.total)}\n'
            '${Loc.t('Advance', 'ایڈوانس')}: ${slipMoney(order.advance)}\n'
            '${Loc.t('Remaining', 'باقی')}: ${slipMoney(order.remaining)}'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(Loc.t('Done', 'ٹھیک ہے'))),
          FilledButton.icon(
            onPressed: () => Navigator.pop(ctx, true),
            icon: const Icon(Icons.share_outlined, size: 18),
            label: Text(Loc.t('Receipt', 'رسید')),
          ),
        ],
      ),
    );
    if (share != true || !mounted) return;
    final shop = await loadShopHeader();
    if (!mounted) return;
    await shareSlip(context, orderSlipData(order, shopName: shop.name, shopPhone: shop.phone),
        fallbackText: orderText(order, shopName: shop.name), whatsappPhone: order.phone.isEmpty ? null : order.phone);
  }

  Future<void> _openOrders() async {
    final picked = await Navigator.of(context)
        .push<CustomerOrder>(MaterialPageRoute(builder: (_) => const CustomerOrdersScreen(pickForSale: true)));
    if (picked == null || !mounted) return;
    if (_lines.isNotEmpty) {
      final ok = await AppDialogs.confirm(
        context,
        title: Loc.t('Deliver order', 'آرڈر کا سامان دیں'),
        message: Loc.t('Current bill items will be replaced by the order.', 'موجودہ بل کی آئٹمز آرڈر سے بدل جائیں گی۔'),
        okLabel: Loc.t('Replace', 'بدلیں'),
      );
      if (!ok || !mounted) return;
    }
    final d = picked.draft;
    _set(() {
      _editingIndex = null;
      _clearItemEntry();
      _customerCtrl.text = picked.customerName;
      _isWholesale = d.isWholesale;
      _isShopkeeper = d.isShopkeeper;
      _discountCtrl.text = d.discountText;
      _paidCtrl.clear(); // advance pehle hi khata mein — Paid mein sirf ABHI mila paisa
      _splitPayments = [];
      _lines
        ..clear()
        ..addAll(d.lines);
      _fromEstimateId = null;
      _fromOrderId = picked.id; // sale save hote hi order "delivered"
    });
    _toast(picked.advance > 0.009
        ? Loc.t('Advance ${slipMoney(picked.advance)} is already in the khata. Remaining ${slipMoney(picked.remaining)} — '
            'enter in Paid only what the customer pays now.',
            'ایڈوانس ${slipMoney(picked.advance)} پہلے ہی کھاتے میں ہے۔ باقی ${slipMoney(picked.remaining)} — Paid میں صرف ابھی ملی رقم لکھیں۔')
        : Loc.t('Order ${picked.number} loaded — check rates, then save the sale',
            'آرڈر ${picked.number} آ گیا — ریٹ دیکھ کر سیل محفوظ کریں'));
  }
}

class _OrderForm {
  final double advance;
  final String method, phone, note;
  final int deliveryDate;
  const _OrderForm(this.advance, this.method, this.phone, this.note, this.deliveryDate);
}

class _OrderDialog extends StatefulWidget {
  final String customer;
  final double total;
  const _OrderDialog({required this.customer, required this.total});

  @override
  State<_OrderDialog> createState() => _OrderDialogState();
}

class _OrderDialogState extends State<_OrderDialog> {
  final _advance = TextEditingController();
  final _phone = TextEditingController();
  final _note = TextEditingController();
  String _method = 'Cash';
  DateTime? _date;
  String? _error;

  @override
  void dispose() {
    _advance.dispose();
    _phone.dispose();
    _note.dispose();
    super.dispose();
  }

  void _submit() {
    final a = double.tryParse(_advance.text.trim().replaceAll(',', '')) ?? 0.0;
    if (!a.isFinite || a < 0) return setState(() => _error = Loc.t('Enter a valid advance', 'درست ایڈوانس لکھیں'));
    if (a > widget.total + 0.009) {
      return setState(() => _error = Loc.t('Advance cannot be more than ${slipMoney(widget.total)}',
          'ایڈوانس ${slipMoney(widget.total)} سے زیادہ نہیں ہو سکتا'));
    }
    final d = _date;
    Navigator.pop(
        context,
        _OrderForm(a, _method, _phone.text.trim(), _note.text.trim(),
            d == null ? 0 : DateTime(d.year, d.month, d.day).millisecondsSinceEpoch));
  }

  @override
  Widget build(BuildContext context) {
    final p = ThemeManager.palette;
    final a = double.tryParse(_advance.text.trim().replaceAll(',', '')) ?? 0.0;
    final left = (widget.total - a).clamp(0.0, double.infinity);
    return AlertDialog(
      title: Text(Loc.t('Order + advance', 'آرڈر + ایڈوانس')),
      content: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('${widget.customer} · ${Loc.t('Total', 'کل')} ${slipMoney(widget.total)}',
              style: TextStyle(fontWeight: FontWeight.bold, color: p.textDark)),
          const SizedBox(height: 14),
          TextField(
            controller: _advance,
            autofocus: true,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            onChanged: (_) => setState(() => _error = null),
            decoration: InputDecoration(
              labelText: Loc.t('Advance received (0 = none)', 'ایڈوانس ملا (0 = نہیں)'),
              prefixIcon: const Icon(Icons.payments_outlined),
              errorText: _error,
              helperText: '${Loc.t('Remaining on delivery', 'سامان پر باقی')}: ${slipMoney(left)}',
            ),
          ),
          const SizedBox(height: 10),
          SegmentedButton<String>(
            segments: [
              ButtonSegment(value: 'Cash', label: Text(Loc.t('Cash', 'نقد'))),
              ButtonSegment(value: 'Bank', label: Text(Loc.t('Bank / JazzCash', 'بینک / جاز کیش'))),
            ],
            selected: {_method},
            showSelectedIcon: false,
            onSelectionChanged: (s) => setState(() => _method = s.first),
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: () async {
              final now = DateTime.now();
              final d = await showDatePicker(
                context: context,
                initialDate: _date ?? now.add(const Duration(days: 1)),
                firstDate: DateTime(now.year, now.month, now.day),
                lastDate: now.add(const Duration(days: 365)),
              );
              if (d != null && mounted) setState(() => _date = d);
            },
            icon: const Icon(Icons.event_outlined),
            label: Text(_date == null
                ? Loc.t('Delivery date (optional)', 'سامان کی تاریخ (اختیاری)')
                : DateFormat('dd MMM yyyy').format(_date!)),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _phone,
            keyboardType: TextInputType.phone,
            decoration: InputDecoration(
                labelText: Loc.t('Phone for WhatsApp (optional)', 'واٹس ایپ فون (اختیاری)'),
                prefixIcon: const Icon(Icons.call_outlined)),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _note,
            decoration: InputDecoration(
                labelText: Loc.t('Note (optional)', 'نوٹ (اختیاری)'), prefixIcon: const Icon(Icons.notes_outlined)),
          ),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(Loc.t('Cancel', 'منسوخ'))),
        FilledButton(onPressed: _submit, child: Text(Loc.t('Save order', 'آرڈر محفوظ کریں'))),
      ],
    );
  }
}
