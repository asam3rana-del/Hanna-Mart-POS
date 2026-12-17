part of 'sale_screen.dart';

// Hanna Mart: tez scan (seedha bill mein), kanda (scale) barcode, offers / schemes aur loyalty points.
// Offer + points ki chhoot bill ke Discount mein judti hai (SaleRepository ko ek hi discount jata hai — hisaab,
// sync, receipt sab purane jaise). Cashier ka apna likha Discount alag rehta hai.

extension _SaleMart on _SaleScreenState {
  MartConfig get _martCfg => MartRepository.config.value;

  Future<void> _loadMart() async {
    try {
      await MartRepository.instance.loadConfig();
      final offers = await MartRepository.instance.offers(includeInactive: false);
      if (!mounted) return;
      _set(() => _martOffers = offers);
    } catch (e, st) {
      ErrorLog.note('sale mart load', e, st);
    }
  }

  // ------------------------------------------------------------ scan

  /// Code kis item ka hai: sticker / company barcode, ya kanda ka barcode (PLU + wazan / qiymat).
  ({Product product, double? weight, double? amount})? _resolveScan(String code) {
    final p = findProductByScan(_products, code);
    if (p != null) return (product: p, weight: null, amount: null);
    final r = parseScaleBarcode(code, _martCfg);
    if (r == null) return null;
    final sp = findProductByPlu(_products, r.plu);
    if (sp == null) return null;
    return (product: sp, weight: r.isWeight ? r.value : null, amount: r.isWeight ? null : r.value);
  }

  bool _isScaleCode(String code) => parseScaleBarcode(code, _martCfg) != null;

  /// Kanda barcode mila magar PLU kisi item par nahi.
  bool _toastUnknownPlu(String code) {
    final r = parseScaleBarcode(code, _martCfg);
    if (r == null) return false;
    _toast(Loc.t('Scale item no. ${int.parse(r.plu)} not set on any item — Mart Tools > Scale items',
        'کانٹے کا آئٹم نمبر ${int.parse(r.plu)} کسی آئٹم پر نہیں — مارٹ ٹولز > کانٹا آئٹمز'));
    return true;
  }

  /// Scan hua item seedha bill mein: aam item 1 qty (wahi line ho to +1), kanda wala apne wazan se.
  /// true = line jud gayi.
  Future<bool> _addScanned(Product p, {double? weight, double? amount}) async {
    _editingIndex = null;
    if (_qtyIsAmountMode) _set(() => _qtyIsAmountMode = false);
    _onProductPicked(p);
    final isScale = weight != null || amount != null;
    if (isScale) _set(() => _selectedUnit = p.unit); // kanda hamesha bari (pehli) unit mein — jaise kg
    await _suggestCustomerRate();
    if (!mounted) return false;
    final price = double.tryParse(_priceCtrl.text.trim()) ?? 0.0;
    if (price <= 0) {
      _toast(Loc.t('"${p.name}" has no rate — type the rate, then Add', '"${p.name}" کا ریٹ نہیں — ریٹ لکھ کر ایڈ کریں'));
      _focus(_priceFocus);
      return false;
    }
    final unit = _selectedUnit.isNotEmpty ? _selectedUnit : defaultUnitFor(p);
    double add;
    if (weight != null) {
      add = weight;
    } else if (amount != null) {
      add = ((amount / price) * 1000).roundToDouble() / 1000; // Rs ÷ rate = wazan (3 decimal)
    } else {
      add = 1;
    }
    if (add <= 0) return false;
    // Wahi item (same unit + rate) pehle se bill mein: nayi line ki jagah us ki qty barhao.
    final same = _lines.indexWhere(
        (l) => l.barcode == p.barcode && l.unit == unit && (l.unitPrice - price).abs() < 0.001);
    _editingIndex = same >= 0 ? same : null;
    _qtyCtrl.text = formatQty(same >= 0 ? ((_lines[same].qty + add) * 1000).roundToDouble() / 1000 : add);
    _addLine();
    if (_itemCtrl.text.trim().isNotEmpty) {
      _editingIndex = null;
      return false; // stock kam / koi aur rukawat — paigham _addLine de chuka
    }
    return true;
  }

  // ------------------------------------------------------------ offers

  List<OfferHit> get _offerHits {
    if (_isEdit || _rateMode != RateMode.retail || _lines.isEmpty || _martOffers.isEmpty) return const [];
    final needCat = _martOffers.any((o) => o.kind == 'percent' && o.scope == 'category');
    final cats = <String, String>{};
    if (needCat) {
      final want = {for (final l in _lines) l.barcode};
      for (final p in _products) {
        if (want.contains(p.barcode)) cats[p.barcode] = p.category;
      }
    }
    return computeOffers([
      for (final l in _lines)
        OfferLine(
            barcode: l.barcode,
            category: cats[l.barcode] ?? '',
            unit: l.unit,
            qty: l.qty,
            unitPrice: l.unitPrice,
            amount: l.amount),
    ], _martOffers, DateTime.now().millisecondsSinceEpoch);
  }

  double get _loyaltyValue => _loyaltyPoints <= 0 ? 0 : redeemValue(_loyaltyPoints, _martCfg);

  /// Offers + points — cashier ke Discount ke upar.
  double get _martDiscount => offersTotal(_offerHits) + _loyaltyValue;

  double get _discountInputTotal => (double.tryParse(_discountCtrl.text.trim()) ?? 0.0) + _martDiscount;

  // ------------------------------------------------------------ loyalty

  /// Customer badla: points dobara (aur pehle wale istemal hata do).
  Future<void> _refreshLoyalty() async {
    final cfg = _martCfg;
    final c = _selectedCustomer;
    if (!cfg.loyaltyOn || c?.id == null || _isEdit) {
      if (_loyaltyBal != null || _loyaltyPoints != 0) {
        _set(() {
          _loyaltyBal = null;
          _loyaltyCustId = null;
          _loyaltyPoints = 0;
        });
      }
      return;
    }
    final id = c!.id!;
    if (_loyaltyCustId == id && _loyaltyBal != null) return;
    try {
      final bal = await MartRepository.instance.loyaltyBalance(id, cfg);
      if (!mounted || _selectedCustomer?.id != id) return;
      _set(() {
        _loyaltyCustId = id;
        _loyaltyBal = bal;
        _loyaltyPoints = 0;
      });
    } catch (e, st) {
      ErrorLog.note('loyalty balance', e, st);
    }
  }

  void _toggleRedeem() {
    final bal = _loyaltyBal;
    if (bal == null) return;
    if (_loyaltyPoints > 0) {
      _set(() => _loyaltyPoints = 0);
      return;
    }
    final before = _subtotal - offersTotal(_offerHits) - (double.tryParse(_discountCtrl.text.trim()) ?? 0.0);
    final n = maxRedeemable(bal.balance, before, _martCfg);
    if (n <= 0) {
      _toast(Loc.t('Needs at least ${_martCfg.loyaltyMinRedeem} points', 'کم از کم ${_martCfg.loyaltyMinRedeem} پوائنٹس چاہئیں'));
      return;
    }
    _set(() => _loyaltyPoints = n);
  }

  /// Bill save ho gaya: istemal shuda points likho.
  Future<void> _afterSaveMart(String invoice, int? customerId) async {
    final pts = _loyaltyPoints;
    final value = _loyaltyValue;
    _loyaltyPoints = 0;
    _loyaltyBal = null;
    _loyaltyCustId = null;
    if (pts <= 0 || customerId == null) return;
    try {
      await MartRepository.instance.recordRedeem(customerId: customerId, points: pts, invoice: invoice, value: value);
    } catch (e, st) {
      ErrorLog.note('loyalty redeem save', e, st);
    }
  }

  /// Billing card mein: offers ki lines + points.
  List<Widget> _martTotalsRows() {
    final p = ThemeManager.palette;
    final hits = _offerHits;
    final bal = _loyaltyBal;
    final out = <Widget>[];
    for (final h in hits) {
      out.add(Padding(
        padding: const EdgeInsets.only(top: 6),
        child: Row(children: [
          Icon(Icons.local_offer_outlined, size: 16, color: p.flatTealFg),
          const SizedBox(width: 6),
          Expanded(
            child: Text(h.offer.name.isEmpty ? h.offer.describe() : h.offer.name,
                style: TextStyle(color: p.flatTealFg, fontWeight: FontWeight.w600)),
          ),
          Text('−${formatRound(h.amount)}', style: TextStyle(color: p.flatTealFg, fontWeight: FontWeight.w700)),
        ]),
      ));
    }
    if (bal != null && _martCfg.loyaltyOn) {
      final using = _loyaltyPoints > 0;
      out.add(Padding(
        padding: const EdgeInsets.only(top: 6),
        child: Row(children: [
          Icon(Icons.stars_rounded, size: 18, color: p.amber),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              using
                  ? Loc.t('$_loyaltyPoints points used', '$_loyaltyPoints پوائنٹس استعمال')
                  : Loc.t('${bal.balance} points (Rs ${formatRound(redeemValue(bal.balance, _martCfg))})',
                      '${bal.balance} پوائنٹس (Rs ${formatRound(redeemValue(bal.balance, _martCfg))})'),
              style: TextStyle(color: p.textDark, fontWeight: FontWeight.w600),
            ),
          ),
          if (using)
            Text('−${formatRound(_loyaltyValue)}  ', style: TextStyle(color: p.flatTealFg, fontWeight: FontWeight.w700)),
          TextButton(
            onPressed: bal.balance > 0 || using ? _toggleRedeem : null,
            child: Text(using ? Loc.t('Remove', 'ہٹائیں') : Loc.t('Use', 'استعمال')),
          ),
        ]),
      ));
    }
    if (out.isNotEmpty) out.add(const SizedBox(height: 4));
    return out;
  }
}
