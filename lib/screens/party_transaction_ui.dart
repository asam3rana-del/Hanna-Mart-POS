part of 'party_transaction_screen.dart';

// _PartyTransactionScreenState ka hissa — party_transaction_screen.dart se alag kiya (sirf jagah badli, code wahi; setState => _set).

extension _PartyTransactionUi on _PartyTransactionScreenState {
  Widget _bottomActions(AppPalette p) {
    Widget pill(String label, Color color, VoidCallback onTap) => Expanded(
          child: SizedBox(
            height: 52,
            child: ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: color,
                foregroundColor: AppBrand.onFill(color),
                elevation: 4,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(30)),
              ),
              onPressed: onTap,
              child: FittedBox(fit: BoxFit.scaleDown, child: Text(label, maxLines: 1, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600))),
            ),
          ),
        );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14),
      child: Row(children: [
        pill(widget.isCustomer ? Loc.t('Take Payment', 'ادائیگی لیں') : Loc.t('Make Payment', 'ادائیگی کریں'), AppBrand.secondary, () => _payment()),
        const SizedBox(width: 10),
        Material(
          color: p.cardWhite,
          shape: CircleBorder(side: BorderSide(color: _PartyTransactionScreenState._actionBlue, width: 2)),
          elevation: 4,
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: _showPlusMenu,
            child: SizedBox(width: 52, height: 52, child: Icon(Icons.add, color: _PartyTransactionScreenState._actionBlue, size: 32)),
          ),
        ),
        if (_canAddBill) ...[
          const SizedBox(width: 10),
          pill(widget.isCustomer ? Loc.t('Add Sale', 'سیل شامل کریں') : Loc.t('Add Purchase', 'خریداری شامل کریں'), _PartyTransactionScreenState._actionRed, _addBill),
        ],
      ]),
    );
  }

  Widget _headerCard(AppPalette p) {
    final st = _stats;
    final give = st != null && partyGive(st.closing);
    final color = give ? p.red : p.flatTealFg;
    final amount = st == null ? 0.0 : st.closing.abs();
    final noPhone = _phone.trim().isEmpty;
    final remindColor = _canRemind ? _PartyTransactionScreenState._actionBlue : p.textMuted.withValues(alpha: 0.6);
    return Container(
      decoration: _cardDeco(p),
      clipBehavior: Clip.antiAlias,
      child: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            PartyAvatar(
              isCustomer: widget.isCustomer,
              partyId: widget.partyId,
              name: _name,
              radius: 26,
              onTap: () => showPartyPhotoSheet(context, isCustomer: widget.isCustomer, partyId: widget.partyId),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(_name, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 16, color: p.textDark)),
                const SizedBox(height: 6),
                InkWell(
                  onTap: _editPhone,
                  child: Text(noPhone ? Loc.t('Add Phone', 'فون شامل کریں') : _phone,
                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: _PartyTransactionScreenState._actionBlue)),
                ),
              ]),
            ),
            const SizedBox(width: 8),
            Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Row(mainAxisSize: MainAxisSize.min, children: [
                Container(
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(color: color.withValues(alpha: 0.13), shape: BoxShape.circle),
                  child: Icon(give ? Icons.north_east : Icons.south_west, size: 15, color: color),
                ),
                const SizedBox(width: 8),
                Text('${give ? Loc.t('Payable', 'قابل ادائیگی') : Loc.t('Receivable', 'قابل وصولی')}: ${_rs2(amount)}',
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: color)),
              ]),
              if (widget.isCustomer) ...[
                const SizedBox(height: 8),
                Text(
                  (st != null && st.creditLimit > 0)
                      ? '${Loc.t('Credit Limit', 'کریڈٹ حد')}: ${_rs(st.creditLimit)}'
                      : Loc.t('No Credit Limit Set', 'کریڈٹ حد مقرر نہیں'),
                  style: TextStyle(fontSize: 14, color: p.textDark),
                ),
              ],
            ]),
          ]),
        ),
        Container(
          color: p.fieldFill,
          child: IntrinsicHeight(
            child: Row(children: [
              Expanded(
                child: InkWell(
                  onTap: _canRemind ? _sendReminder : null,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                      Icon(Icons.notifications_active_outlined, size: 24, color: remindColor),
                      const SizedBox(width: 10),
                      Text(Loc.t('Send Reminder', 'یاد دہانی'),
                          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: remindColor)),
                    ]),
                  ),
                ),
              ),
              VerticalDivider(width: 1, thickness: 1, indent: 12, endIndent: 12, color: p.border),
              Expanded(
                child: InkWell(
                  onTap: _copyStatement,
                  child: const Padding(
                    padding: EdgeInsets.symmetric(vertical: 16),
                    child: _StatementLabel(),
                  ),
                ),
              ),
            ]),
          ),
        ),
      ]),
    );
  }

  Widget _searchBox(AppPalette p) => Container(
        padding: const EdgeInsets.only(left: 14, right: 10),
        decoration: BoxDecoration(color: p.cardWhite, borderRadius: BorderRadius.circular(14), border: Border.all(color: p.border)),
        child: Row(children: [
          Icon(Icons.search, color: _PartyTransactionScreenState._actionBlue, size: 28),
          const SizedBox(width: 10),
          Expanded(
            child: TextField(
              controller: _searchCtrl,
              onChanged: (_) => _set(() {}),
              style: const TextStyle(fontSize: 16),
              decoration: InputDecoration(
                border: InputBorder.none,
                hintText: Loc.t('Search Transactions', 'لین دین تلاش کریں'),
                hintStyle: TextStyle(color: p.textMuted),
              ),
            ),
          ),
          const SizedBox(width: 4),
        ]),
      );

  Widget _placeholder(AppPalette p, String text) => Container(
        padding: const EdgeInsets.all(28),
        decoration: _cardDeco(p),
        child: Center(child: Text(text, style: TextStyle(color: p.textMuted, fontSize: 14))),
      );

  Widget _col(AppPalette p, String label, String value, {Color? valueColor}) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: TextStyle(fontSize: 16, color: p.textMuted)),
          const SizedBox(height: 4),
          Text(value, style: TextStyle(fontSize: 19, fontWeight: FontWeight.w500, color: valueColor ?? p.textDark)),
        ],
      );

  Widget _iconBtn(AppPalette p, IconData icon, VoidCallback onTap) => InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: Padding(padding: const EdgeInsets.all(8), child: Icon(icon, size: 26, color: p.textMuted)),
      );

  /// Amanat / Loan ki ledger row: sirf history (na print / share, na edit) — edit / delete Amanat / Loan screen se.
  Widget _loanCard(AppPalette p, TxEntry e) {
    final r = e.loan!;
    final raises = r.balanceEffect > 0;
    final color = raises ? p.red : p.flatTealFg;
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: p.cardWhite,
        borderRadius: BorderRadius.circular(12),
        border: Border(left: BorderSide(color: color, width: 4)),
        boxShadow: const [BoxShadow(color: Color(0x1A000000), blurRadius: 6, offset: Offset(0, 2))],
      ),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(
              child: Text(_loanLabel(r),
                  style: TextStyle(fontSize: 19, fontWeight: FontWeight.w600, color: p.textDark))),
          if (r.date > 0) Text(_shortDate(r.date), style: TextStyle(fontSize: 16, color: p.textMuted)),
        ]),
        const SizedBox(height: 14),
        Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          _col(p, Loc.t('Amount', 'رقم'), _rs2(r.amount.abs())),
          const SizedBox(width: 44),
          _col(p, Loc.t('Effect on balance', 'بیلنس پر اثر'),
              raises ? Loc.t('Adds to balance', 'بیلنس میں اضافہ') : Loc.t('Reduces balance', 'بیلنس میں کمی'),
              valueColor: color),
        ]),
        if (r.note.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(r.note, style: TextStyle(fontSize: 12.5, color: p.textMuted)),
          ),
      ]),
    );
  }

  Widget _txCard(AppPalette p, TxEntry e) {
    if (e.isLoan) return _loanCard(p, e);
    final isPay = e.isPayment;
    final pay = e.payment;
    final returned = e.status == 'returned';
    final String title;
    if (isPay && pay!.method == adjustmentMethod) {
      title = _adjTitle(pay);
    } else if (isPay) {
      title = widget.isCustomer ? Loc.t('Payment Received', 'ادائیگی وصول ہوئی') : Loc.t('Payment Made', 'ادائیگی ہوئی');
    } else {
      title = (e.sale != null ? Loc.t('Sale', 'سیل') : Loc.t('Purchase', 'خریداری')) +
          (returned ? '  \u2022  ${Loc.t('Returned', 'واپس')}' : '');
    }
    final paid = e.sale?.paid ?? e.purchase?.paid ?? 0.0;
    final due = returned ? 0.0 : (e.amount - paid).clamp(0, double.infinity).toDouble();
    final extra = isPay
        ? [if (pay!.note.isNotEmpty) pay.note, if (pay.billReference.isNotEmpty) '${Loc.t('Against', 'برائے')} ${pay.billReference}'].join('  \u2022  ')
        : '';
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: p.cardWhite,
        borderRadius: BorderRadius.circular(12),
        boxShadow: const [BoxShadow(color: Color(0x1A000000), blurRadius: 6, offset: Offset(0, 2))],
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: isPay ? null : () => _openBill(e),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 8, 8),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Row(children: [
                Expanded(
                    child: Text(title,
                        style: TextStyle(fontSize: 19, fontWeight: FontWeight.w600, color: returned ? p.red : p.textDark))),
                Text(_shortDate(e.createdAt), style: TextStyle(fontSize: 16, color: p.textMuted)),
              ]),
            ),
            const SizedBox(height: 16),
            Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
              _col(p, isPay ? Loc.t('Amount', 'رقم') : Loc.t('Total', 'کل'), _rs2(e.amount)),
              const SizedBox(width: 44),
              if (isPay)
                _col(p, Loc.t('Method', 'ذریعہ'), pay!.method.toUpperCase())
              else
                _col(p, Loc.t('Balance', 'بقایا'), _rs2(due), valueColor: due > 0.009 ? p.red : null),
              const Spacer(),
              if (!isPay) _iconBtn(p, Icons.print_outlined, () => _printBill(e)),
              _iconBtn(p, Icons.share_outlined, () => isPay ? _copyReceipt(pay!) : _shareBill(e)),
              _moreMenu(p, e),
            ]),
            if (extra.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 4, bottom: 6),
                child: Text(extra, style: TextStyle(fontSize: 12.5, color: p.textMuted)),
              ),
          ]),
        ),
      ),
    );
  }

  Widget _moreMenu(AppPalette p, TxEntry e) {
    if (e.isPayment && !Session.isAdmin) return const SizedBox(width: 8);
    return PopupMenuButton<String>(
      icon: Icon(Icons.more_vert, size: 26, color: p.textMuted),
      onSelected: (v) {
        if (v == 'items') _openBill(e);
        if (v == 'edit') _payment(existing: e.payment);
        if (v == 'delete') _deletePayment(e.payment!);
      },
      itemBuilder: (_) => [
        if (!e.isPayment) PopupMenuItem(value: 'items', child: Text(Loc.t('View Items', 'آئٹمز دیکھیں'))),
        if (e.isPayment) PopupMenuItem(value: 'edit', child: Text(Loc.t('Edit', 'ترمیم'))),
        if (e.isPayment) PopupMenuItem(value: 'delete', child: Text(Loc.t('Delete', 'حذف'))),
      ],
    );
  }

  Widget _chips(AppPalette p) {
    Widget chip(String label, TxFilter mode) {
      final active = _filter == mode;
      return Padding(
        padding: const EdgeInsets.only(right: 10),
        child: InkWell(
          borderRadius: BorderRadius.circular(24),
          onTap: () => _set(() => _filter = mode),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
            decoration: BoxDecoration(
              color: active ? AppBrand.primary : p.border.withValues(alpha: 0.5),
              borderRadius: BorderRadius.circular(24),
            ),
            child: Text(label,
                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold, color: active ? AppBrand.onPrimary : p.textMuted)),
          ),
        ),
      );
    }

    return Row(children: [
      chip(Loc.t('All', 'سب'), TxFilter.all),
      chip(Loc.t('Bills', 'بل'), TxFilter.bills),
      chip(Loc.t('Payments', 'ادائیگیاں'), TxFilter.payments),
      if (_hasLoanRows) chip(_loanChipLabel, TxFilter.loan),
    ]);
  }

  /// Ek hi card: (stuck ho to) Daily/Stuck/Total Payable, phir Total Sales/Paid/Overdue/Credit Limit/Last Sale.
  Widget _summaryCard(AppPalette p, PartyTxStats st) => Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.fromLTRB(18, 12, 18, 10),
        decoration: _cardDeco(p),
        child: Column(children: [
          if (st.stuck != 0) ...[
            _stuckCard(p, st),
            Divider(color: p.border, height: 18),
          ],
          _statsCard(p, st),
        ]),
      );

  Widget _stuckCard(AppPalette p, PartyTxStats st) {
    Widget line(String label, double v, {bool bold = false}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(children: [
            Expanded(
                child: Text(label,
                    style: TextStyle(
                        fontSize: bold ? 13 : 12,
                        fontWeight: bold ? FontWeight.bold : FontWeight.normal,
                        color: bold ? p.textDark : p.textMuted))),
            Text(_rs(v),
                style: TextStyle(
                    fontSize: bold ? 13 : 12, fontWeight: bold ? FontWeight.bold : FontWeight.normal, color: p.textDark)),
          ]),
        );
    return Column(children: [
      line(Loc.t('Daily Payable', 'روزانہ واجب الادا'), st.daily),
      line(Loc.t('Stuck (Purana)', 'اسٹک (پرانا)'), st.stuck),
      Divider(color: p.border, height: 10),
      line(Loc.t('Total Payable', 'کل واجب الادا'), st.daily + st.stuck, bold: true),
    ]);
  }

  Widget _statsCard(AppPalette p, PartyTxStats st) {
    Widget tile(String label, String value, Color valueColor) => Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(label, style: TextStyle(fontSize: 11.5, color: p.textMuted)),
              const SizedBox(height: 3),
              Text(value, style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: valueColor)),
            ]),
          ),
        );
    final credit = widget.isCustomer
        ? (st.creditLimit > 0 ? _rs(st.creditLimit) : Loc.t('No Limit', 'کوئی حد نہیں'))
        : '-';
    final last = (st.lastActivityAt != null && st.lastActivityAt! > 0)
        ? _dateFmt.format(DateTime.fromMillisecondsSinceEpoch(st.lastActivityAt!))
        : Loc.t('No activity yet', 'ابھی تک کوئی سرگرمی نہیں');
    return Column(children: [
        Row(children: [
          tile(widget.isCustomer ? Loc.t('Total Sales', 'کل سیلز') : Loc.t('Total Purchases', 'کل خریداری'),
              _rs(st.totalAmount), _accent),
          tile(Loc.t('Total Paid', 'کل ادا شدہ'), _rs(st.totalPaid), p.flatTealFg),
        ]),
        Row(children: [
          tile(Loc.t('Overdue', 'واجب الادا'), _rs(st.overdue), st.overdue > 0 ? p.red : p.textDark),
          tile(Loc.t('Credit Limit', 'کریڈٹ حد'), credit, p.textDark),
        ]),
        if (widget.isCustomer && _loanKind.isNotEmpty && (_loanOutstanding.abs() > 0.009 || _hasLoanRows))
          Row(children: [
            tile(
                _loanKind == 'amanat' ? Loc.t('Deposit Held', 'امانت جمع') : Loc.t('Loan Outstanding', 'قرض بقایا'),
                _rs(_loanOutstanding.abs()),
                _loanOutstanding > 0.009 ? p.red : p.textDark),
          ]),
        Row(children: [
          tile(widget.isCustomer ? Loc.t('Last Sale', 'آخری سیل') : Loc.t('Last Purchase', 'آخری خریداری'), last,
              p.textDark),
          // Dec 17: opening balance pehle Receivable mein judta tha par kahin likha nahi tha — customer ko
          // hisaab ghalat lagta tha. Sirf dikhana; koi raqam / formula nahi badla.
          if (st.opening.abs() > 0.009)
            tile(Loc.t('Opening Balance', 'ابتدائی بیلنس'), _rs(st.opening), p.textDark)
          else
            const Expanded(child: SizedBox()),
        ]),
        if (_hisaabMatches(st)) _hisaabLine(p, st),
    ]);
  }

  /// Opening + kul bill − kul wusool == roz ka baqaya? (stuck / qarz wale customer par na mile to line nahi.)
  bool _hisaabMatches(PartyTxStats st) =>
      st.opening.abs() > 0.009 &&
      st.stuck.abs() < 0.009 &&
      (st.opening + st.totalAmount - st.totalPaid - st.closing).abs() < 1.0;

  Widget _hisaabLine(AppPalette p, PartyTxStats st) {
    String n(double v) => _rs(v).replaceFirst('Rs ', '');
    final bill = widget.isCustomer ? Loc.t('Sales', 'سیل') : Loc.t('Purchases', 'خریداری');
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.only(top: 10),
      decoration: BoxDecoration(border: Border(top: BorderSide(color: p.border))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(Loc.t('Hisaab', 'حساب'), style: TextStyle(fontSize: 11.5, color: p.textMuted)),
        const SizedBox(height: 3),
        Text(
          '${Loc.t('Opening', 'ابتدائی')} ${n(st.opening)} + $bill ${n(st.totalAmount)} − '
          '${Loc.t('Paid', 'ادا')} ${n(st.totalPaid)} = ${_rs(st.closing)}',
          style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: p.textDark),
        ),
      ]),
    );
  }
}
