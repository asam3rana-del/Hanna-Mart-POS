part of 'party_transaction_screen.dart';

// party_transaction_screen.dart se alag kiya (sirf jagah badli, code wahi).

class _StatementLabel extends StatelessWidget {
  const _StatementLabel();

  @override
  Widget build(BuildContext context) => Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        Icon(Icons.assignment_outlined, size: 24, color: _PartyTransactionScreenState._actionBlue),
        const SizedBox(width: 10),
        Text(Loc.t('Send Statement', 'سٹیٹمنٹ بھیجیں'),
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: _PartyTransactionScreenState._actionBlue)),
      ]);
}

// ===========================================================================
// Billed Items dialog (Kotlin showBilledItemsDialog)
// ===========================================================================

class _BilledItemsDialog extends StatefulWidget {
  final bool isSale;
  final String reference; // invoice / billNo
  final Color accent;
  const _BilledItemsDialog({required this.isSale, required this.reference, required this.accent});

  @override
  State<_BilledItemsDialog> createState() => _BilledItemsDialogState();
}

class _BilledItemsDialogState extends State<_BilledItemsDialog> {
  final _repo = PartyTransactionRepository.instance;
  bool _loading = true;
  Sale? _sale;
  Purchase? _purchase;
  List<SaleItem> _saleItems = const [];
  List<PurchaseItem> _purchaseItems = const [];
  Map<String, String> _names = const {};

  AppPalette get _p => ThemeManager.palette;
  String _rs(double v) => rsText(v);

  @override
  void initState() {
    super.initState();
    _reload();
  }

  void _toast(String msg) => AppToast.show(context, msg);

  /// Bill khud delete ho gayi (aakhri line gayi) => dialog band.
  Future<void> _reload() async {
    if (widget.isSale) {
      final s = await _repo.findSale(widget.reference);
      if (s == null) {
        _close();
        return;
      }
      final items = await _repo.saleItems(widget.reference);
      if (!mounted) return;
      setState(() {
        _sale = s;
        _saleItems = items;
        _loading = false;
      });
    } else {
      final b = await _repo.findPurchase(widget.reference);
      if (b == null) {
        _close();
        return;
      }
      final items = await _repo.purchaseItems(widget.reference);
      final names = await _repo.productNames(items.map((i) => i.barcode));
      if (!mounted) return;
      setState(() {
        _purchase = b;
        _purchaseItems = items;
        _names = names;
        _loading = false;
      });
    }
  }

  void _close() {
    if (mounted) Navigator.of(context).pop();
  }

  Future<(double, double)?> _qtyRateDialog(String title, double qty, double rate) async {
    final qCtrl = TextEditingController(text: formatQty(qty));
    final rCtrl = TextEditingController(text: formatQty(rate));
    return showDialog<(double, double)>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(
            controller: qCtrl,
            autofocus: true,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(labelText: Loc.t('Quantity', 'مقدار')),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: rCtrl,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(labelText: Loc.t('Rate', 'ریٹ')),
          ),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(Loc.t('Cancel', 'منسوخ کریں'))),
          TextButton(
            onPressed: () {
              final q = double.tryParse(qCtrl.text.trim());
              final r = double.tryParse(rCtrl.text.trim());
              if (q == null || q <= 0 || r == null || r < 0) {
                _toast(Loc.t('Enter a valid qty and rate', 'درست مقدار اور ریٹ درج کریں'));
                return;
              }
              Navigator.pop(ctx, (q, r));
            },
            child: Text(Loc.t('Save', 'محفوظ کریں')),
          ),
        ],
      ),
    );
  }

  Future<bool> _confirmDelete(String name) async =>
      await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(Loc.t('Delete Item', 'آئٹم ڈیلیٹ کریں')),
          content: Text(name),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(Loc.t('Cancel', 'منسوخ کریں'))),
            TextButton(onPressed: () => Navigator.pop(ctx, true), child: Text(Loc.t('Delete', 'ڈیلیٹ کریں'))),
          ],
        ),
      ) ==
      true;

  /// Har write ke baad dobara load; error par Kotlin jaisa toast.
  Future<void> _run(Future<void> Function() action, {required String failPrefix}) async {
    try {
      await action();
      await _reload();
    } on InsufficientStockException catch (e) {
      _toast(e.message);
    } catch (e) {
      _toast('$failPrefix: $e');
    }
  }

  Future<void> _editSale(SaleItem it) async {
    if (!Session.isAdmin) return _toast(Loc.t('Only Admin can do this action', 'صرف ایڈمن یہ عمل کر سکتا ہے'));
    final r = await _qtyRateDialog(it.product, it.qty, it.unitPrice);
    if (r == null) return;
    await _run(() => _repo.editSaleItem(item: it, newQty: r.$1, newRate: r.$2), failPrefix: 'Could not update item');
  }

  Future<void> _deleteSale(SaleItem it) async {
    if (!Session.isAdmin) return _toast(Loc.t('Only Admin can do this action', 'صرف ایڈمن یہ عمل کر سکتا ہے'));
    if (!await _confirmDelete(it.product)) return;
    await _run(() async {
      final whole = await _repo.deleteSaleItem(it);
      if (whole) _toast(Loc.t('Sale deleted', 'سیل ڈیلیٹ ہو گئی'));
    }, failPrefix: 'Could not delete item');
  }

  Future<void> _editPurchase(PurchaseItem it) async {
    if (!Session.isAdmin) return _toast(Loc.t('Only Admin can do this action', 'صرف ایڈمن یہ عمل کر سکتا ہے'));
    final r = await _qtyRateDialog(_names[it.barcode] ?? it.barcode, it.qty, it.unitCost);
    if (r == null) return;
    await _run(() => _repo.editPurchaseItem(item: it, newQty: r.$1, newRate: r.$2), failPrefix: 'Could not update item');
  }

  Future<void> _deletePurchase(PurchaseItem it) async {
    if (!Session.isAdmin) return _toast(Loc.t('Only Admin can do this action', 'صرف ایڈمن یہ عمل کر سکتا ہے'));
    if (!await _confirmDelete(_names[it.barcode] ?? it.barcode)) return;
    await _run(() async {
      bool whole;
      try {
        whole = await _repo.deletePurchaseItem(it);
      } on InsufficientStockException {
        if (!mounted) return;
        final force = await AppDialogs.confirm(
          context,
          title: Loc.t('Stock is low', 'اسٹاک کم ہے'),
          message: Loc.t(
              'Stock of this item went down after this purchase. Delete anyway? Stock goes down to 0 (not minus), '
                  'cost stays the same. Check Stock Movement / Adjustment later.',
              'اس خریداری کے بعد اس آئٹم کا اسٹاک کم ہو چکا ہے۔ پھر بھی حذف کریں؟ اسٹاک 0 تک کم ہو گا (منفی نہیں)، '
                  'لاگت وہی رہے گی۔ بعد میں اسٹاک موومنٹ / ایڈجسٹمنٹ سے چیک کر لیں۔'),
          okLabel: Loc.t('Delete anyway', 'پھر بھی حذف کریں'),
          danger: true,
        );
        if (!force) return;
        whole = await _repo.deletePurchaseItem(it, force: true);
      }
      if (whole) _toast(Loc.t('Purchase deleted', 'خریداری ڈیلیٹ ہو گئی'));
    }, failPrefix: 'Could not delete item');
  }

  Widget _itemRow(String name, double qty, double amount, VoidCallback? onEdit, VoidCallback? onDelete) {
    final p = _p;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(name, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: p.textDark)),
            Text('${Loc.t('Qty', 'مقدار')}: ${formatQty(qty)}', style: TextStyle(fontSize: 12.5, color: p.textMuted)),
          ]),
        ),
        Text(_rs(amount), style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: widget.accent)),
        if (onEdit != null)
          IconButton(visualDensity: VisualDensity.compact, icon: Icon(Icons.edit_outlined, size: 18, color: p.textDark), onPressed: onEdit),
        if (onDelete != null)
          IconButton(visualDensity: VisualDensity.compact, icon: Icon(Icons.delete_outline, size: 18, color: p.red), onPressed: onDelete),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = _p;
    final fmt = DateFormat('dd MMM yyyy, hh:mm a');
    final createdAt = _sale?.createdAt ?? _purchase?.createdAt ?? DateTime.now().millisecondsSinceEpoch;
    final status = _sale?.status ?? _purchase?.status ?? 'active';
    final total = _sale?.total ?? _purchase?.total ?? 0.0;
    final count = widget.isSale ? _saleItems.length : _purchaseItems.length;
    // Returned bill ke items edit/delete nahi (stock/balance pehle hi wapas ho chuka hota hai).
    final admin = Session.isAdmin && status != 'returned';

    return AlertDialog(
      titlePadding: const EdgeInsets.fromLTRB(24, 20, 24, 4),
      title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(
          widget.isSale
              ? Loc.t('Billed Items \u2014 Sale', 'بل شدہ آئٹمز \u2014 سیل')
              : Loc.t('Billed Items \u2014 Purchase', 'بل شدہ آئٹمز \u2014 خریداری'),
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: p.textDark),
        ),
        const SizedBox(height: 4),
        Text(
          fmt.format(DateTime.fromMillisecondsSinceEpoch(createdAt)) +
              (status == 'returned' ? '  \u2022  ${Loc.t('Returned', 'واپس')}' : ''),
          style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.normal, color: status == 'returned' ? p.red : p.textMuted),
        ),
      ]),
      content: SizedBox(
        width: double.maxFinite,
        child: _loading
            ? const SizedBox(height: 80, child: Center(child: CircularProgressIndicator()))
            : count == 0
                ? Padding(
                    padding: const EdgeInsets.all(16),
                    child: Text(Loc.t('No items found', 'کوئی آئٹم نہیں ملا'), style: TextStyle(color: p.textMuted)),
                  )
                : SingleChildScrollView(
                    child: Column(children: [
                      if (widget.isSale)
                        for (final it in _saleItems)
                          _itemRow(it.product, it.qty, it.amount, admin ? () => _editSale(it) : null,
                              admin ? () => _deleteSale(it) : null)
                      else
                        for (final it in _purchaseItems)
                          _itemRow(_names[it.barcode] ?? it.barcode, it.qty, it.amount,
                              admin ? () => _editPurchase(it) : null, admin ? () => _deletePurchase(it) : null),
                      Divider(color: p.border, height: 18),
                      Row(children: [
                        Expanded(
                            child: Text(Loc.t('Total', 'کل'),
                                style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: p.textDark))),
                        Text(_rs(total), style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: widget.accent)),
                      ]),
                    ]),
                  ),
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: Text(Loc.t('Close', 'بند کریں')))],
    );
  }
}
