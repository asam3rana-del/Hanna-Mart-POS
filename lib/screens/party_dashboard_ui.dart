part of 'party_dashboard_screen.dart';

// _PartyDashboardScreenState ka hissa — party_dashboard_screen.dart se alag kiya (sirf jagah badli, code wahi; setState => _set).

extension _PartyDashboardUi on _PartyDashboardScreenState {
  Widget _header(AppPalette p) {
    return Container(
      // Ultra premium patti (Sale / Purchase jaisi): navy gradient + sunehra kinara, neeche gol.
      decoration: AppBrand.header(radius: const BorderRadius.vertical(bottom: Radius.circular(22))),
      padding: EdgeInsets.fromLTRB(8, MediaQuery.of(context).padding.top + 8, 8, 16),
      child: Row(children: [
        IconButton(icon: Icon(Icons.menu, color: AppBrand.champagne), onPressed: _showMainMenu),
        Expanded(
          child: Text(Loc.t('Dashboard', 'ڈیش بورڈ'),
              style: const TextStyle(color: Colors.white, fontSize: 19, fontWeight: FontWeight.bold)),
        ),
        if (ExtraTools.on(ExtraTool.amanat))
          IconButton(
          tooltip: Loc.t('Deposit / Loan', 'امانت / قرض'),
          icon: const Icon(Icons.savings_outlined, color: Colors.white),
          onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const AmanatLoanScreen())),
        ),
        IconButton(
          icon: const Icon(Icons.notifications_none, color: Colors.white),
          onPressed: () => _toast(Loc.t('No new notifications', 'کوئی نئی اطلاع نہیں')),
        ),
        IconButton(icon: Icon(Icons.share, color: AppBrand.champagne), onPressed: _copySummary),
      ]),
    );
  }

  // ---- summary cards

  Widget _summaryCards(AppPalette p) {
    final t = partyTotals(_parties);
    return Row(children: [
      Expanded(
        child: _summaryCard(p,
            arrow: '↓',
            label: Loc.t("You'll Get", 'آپ کو ملیں گے'),
            accent: _green,
            value: t.toGet,
            active: _filter == PartyFilter.receivable,
            onTap: () => _toggleSummaryFilter(PartyFilter.receivable)),
      ),
      const SizedBox(width: 12),
      Expanded(
        child: _summaryCard(p,
            arrow: '↑',
            label: Loc.t("You'll Give", 'آپ کو دینے ہیں'),
            accent: _red,
            value: t.toGive,
            active: _filter == PartyFilter.payable,
            onTap: () => _toggleSummaryFilter(PartyFilter.payable)),
      ),
    ]);
  }

  /// Dashboard par seedha Amanat / Loan screen ka button (add, edit, delete wahin).
  Widget _amanatTile(AppPalette p) {
    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const AmanatLoanScreen())),
      child: Container(
        padding: const EdgeInsets.fromLTRB(16, 13, 12, 13),
        decoration: _cardDeco(p),
        child: Row(children: [
          Icon(Icons.savings_outlined, size: 22, color: p.flatPurpleFg),
          const SizedBox(width: 12),
          Expanded(
            child: Text(Loc.t('Deposit / Loan', 'امانت / قرض'),
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: p.textDark)),
          ),
          Icon(Icons.chevron_right, color: p.textMuted),
        ]),
      ),
    );
  }

  Widget _summaryCard(
    AppPalette p, {
    required String arrow,
    required String label,
    required Color accent,
    required double value,
    required bool active,
    required VoidCallback onTap,
  }) {
    return InkWell(
      borderRadius: BorderRadius.circular(20),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
        decoration: _cardDeco(p).copyWith(
          color: active ? accent.withValues(alpha: 0.10) : p.cardWhite,
          border: active ? Border.all(color: accent, width: 1.5) : null,
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Container(
              width: 26,
              height: 26,
              alignment: Alignment.center,
              decoration: BoxDecoration(color: accent, shape: BoxShape.circle),
              child: Text(arrow, style: const TextStyle(color: Colors.white, fontSize: 12.5, fontWeight: FontWeight.bold)),
            ),
            const SizedBox(width: 8),
            Expanded(child: Text(label, style: TextStyle(fontSize: 12.5, color: p.textMuted))),
          ]),
          const SizedBox(height: 10),
          Text(_rs(value), style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: p.textDark)),
        ]),
      ),
    );
  }

  // ---- tabs + search row

  Widget _tabs(AppPalette p) {
    final entries = <(_Tab, String)>[
      (_Tab.parties, Loc.t('Parties', 'پارٹیز')),
      (_Tab.transactions, Loc.t('Transactions', 'لین دین')),
      (_Tab.items, Loc.t('Items', 'آئٹمز')),
    ];
    return Row(children: [
      for (var i = 0; i < entries.length; i++) ...[
        if (i > 0) const SizedBox(width: 8),
        Expanded(
          child: InkWell(
            borderRadius: BorderRadius.circular(20),
            onTap: () => _setTab(entries[i].$1),
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 13),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: p.cardWhite,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: _tab == entries[i].$1 ? AppBrand.ink : p.border, width: _tab == entries[i].$1 ? 1.6 : 1),
              ),
              child: Text(
                entries[i].$2,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: _tab == entries[i].$1 ? FontWeight.bold : FontWeight.normal,
                  color: _tab == entries[i].$1 ? AppBrand.ink : p.textMuted,
                ),
              ),
            ),
          ),
        ),
      ],
    ]);
  }

  Widget _searchField(AppPalette p, TextEditingController c, String hint) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        decoration: BoxDecoration(
          color: p.cardWhite,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: p.border),
        ),
        child: Row(children: [
          Icon(Icons.search, size: 18, color: p.textMuted),
          const SizedBox(width: 10),
          Expanded(
            child: TextField(
              controller: c,
              onChanged: (_) => _set(() {}),
              style: TextStyle(fontSize: 14, color: p.textDark),
              decoration: InputDecoration(
                hintText: hint,
                hintStyle: TextStyle(color: p.textMuted, fontSize: 14),
                border: InputBorder.none,
                suffixIcon: VoiceInput.searchMic(context, c, onChanged: (_) => _set(() {})),
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(vertical: 14),
              ),
            ),
          ),
        ]),
      ),
    );
  }

  Widget _accentButton(String label, Color color, VoidCallback onTap) {
    return Material(
      color: color,
      borderRadius: BorderRadius.circular(20),
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
          child: Text(label, style: TextStyle(color: AppBrand.onFill(color), fontSize: 12.5, fontWeight: FontWeight.bold)),
        ),
      ),
    );
  }

  Widget _searchRow(AppPalette p) {
    switch (_tab) {
      case _Tab.parties:
        return Row(children: [
          _searchField(p, _partyQ, Loc.t('Search party', 'پارٹی تلاش کریں')),
          const SizedBox(width: 10),
          InkWell(
            customBorder: const CircleBorder(),
            onTap: _showFilterDialog,
            child: Container(
              width: 46,
              height: 46,
              decoration: BoxDecoration(
                color: _filter == PartyFilter.all ? p.cardWhite : AppBrand.ink.withValues(alpha: 0.12),
                shape: BoxShape.circle,
                border: Border.all(color: _filter == PartyFilter.all ? p.border : AppBrand.ink),
              ),
              child: Icon(Icons.filter_list, size: 20, color: _filter == PartyFilter.all ? p.textMuted : AppBrand.ink),
            ),
          ),
          const SizedBox(width: 10),
          _accentButton('+ ${Loc.t('New Party', 'نئی پارٹی')}', AppBrand.secondary, () => _push(const PartyScreen())),
        ]);
      case _Tab.transactions:
        return Row(children: [
          _searchField(p, _txQ,
              Loc.t('Search transaction (party or item name)', 'پارٹی یا آئٹم کا نام سے تلاش کریں')),
        ]);
      case _Tab.items:
        return Row(children: [
          _searchField(p, _itemQ, Loc.t('Search item', 'آئٹم تلاش کریں')),
          if (Session.isAdmin) ...[
            const SizedBox(width: 10),
            _accentButton('+ ${Loc.t('Add Item', 'آئٹم شامل کریں')}', AppBrand.secondary,
                () => _push(const RoleGuard(allowed: {'admin'}, child: ProductScreen()))),
          ],
        ]);
    }
  }

  // ---- list

  Widget _emptySliver(AppPalette p, String msg) => SliverToBoxAdapter(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 30),
          decoration: _cardDeco(p),
          alignment: Alignment.center,
          child: Text(msg, textAlign: TextAlign.center, style: TextStyle(color: p.textMuted, fontSize: 12.5)),
        ),
      );

  Widget _listSliver(AppPalette p) {
    switch (_tab) {
      case _Tab.parties:
        final partyRows = filterPartyRows(_parties, _filter, _partyQ.text);
        if (partyRows.isEmpty) {
          final msg = switch (_filter) {
            PartyFilter.receivable => Loc.t('No one owes you right now', 'ابھی کوئی آپ کا مقروض نہیں'),
            PartyFilter.payable => Loc.t("You don't owe anyone right now", 'ابھی آپ کسی کے مقروض نہیں'),
            _ => Loc.t('No parties found', 'کوئی پارٹی نہیں ملی'),
          };
          return _emptySliver(p, msg);
        }
        return SliverList(
            delegate: SliverChildBuilderDelegate((_, i) => _partyCard(p, partyRows[i]), childCount: partyRows.length));

      case _Tab.transactions:
        if (_loadingTab && _tx.rows.isEmpty) return _loadingSliver();
        final txRows = filterTxRows(_tx.rows, _txQ.text, _tx.itemNamesByKey);
        if (txRows.isEmpty) {
          return _emptySliver(p, Loc.t('No transactions yet', 'ابھی تک کوئی لین دین نہیں ہے'));
        }
        return SliverList(
            delegate: SliverChildBuilderDelegate((_, i) => _txCard(p, txRows[i]), childCount: txRows.length));

      case _Tab.items:
        if (_loadingTab && _items.isEmpty) return _loadingSliver();
        final itemRows = filterItemAggs(_items, _itemQ.text);
        if (itemRows.isEmpty) return _emptySliver(p, Loc.t('No items found', 'کوئی آئٹم نہیں ملا'));
        return SliverList(
            delegate: SliverChildBuilderDelegate((_, i) => _itemCard(p, itemRows[i]), childCount: itemRows.length));
    }
  }

  Widget _loadingSliver() => const SliverToBoxAdapter(
        child: Padding(padding: EdgeInsets.all(30), child: Center(child: CircularProgressIndicator())),
      );

  Widget _partyCard(AppPalette p, PartyRow r) {
    final amountColor = r.isSettled ? p.textDark : (r.isGive ? _red : _green);
    final caption = r.isSettled
        ? ''
        : (r.isGive ? Loc.t("You'll Give", 'آپ کو دینے ہیں') : Loc.t("You'll Get", 'آپ کو ملیں گے'));
    final subtitle = r.lastActivityAt != null
        ? _dateFmt.format(DateTime.fromMillisecondsSinceEpoch(r.lastActivityAt!))
        : (r.isCustomer ? Loc.t('Customer', 'کسٹمر') : Loc.t('Supplier', 'سپلائر'));

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: _cardDeco(p),
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: () => _openParty(r),
        onLongPress: () => _editParty(r),
        child: Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(18, 16, 6, 16),
          child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(r.name, style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: p.textDark)),
                const SizedBox(height: 4),
                Text(subtitle, style: TextStyle(fontSize: 11.5, color: p.textMuted)),
                // Due badge: is customer ki aaj/purani due-date wali sale baqi hai (Kotlin DueStatus).
                if (r.dueStatus != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: r.dueStatus == PartyDueStatus.overdue ? _red : _gold,
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        const Icon(Icons.alarm, size: 12, color: Colors.white),
                        const SizedBox(width: 4),
                        Text(
                          r.dueStatus == PartyDueStatus.overdue
                              ? Loc.t('Overdue', 'میعاد گزر گئی')
                              : Loc.t('Due Today', 'آج واجب الادا'),
                          style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold, color: Colors.white),
                        ),
                      ]),
                    ),
                  ),
                // Stuck Balance: badi figure TOTAL hai, ye line use Daily + Stuck mein todti hai.
                if (r.stuck != 0.0)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      '${Loc.t('Daily', 'روزانہ')} Rs ${(r.closing - r.stuck).toStringAsFixed(0)}  •  '
                      '${Loc.t('Stuck', 'اسٹک')} Rs ${r.stuck.toStringAsFixed(0)}',
                      style: TextStyle(fontSize: 11.5, color: p.textMuted),
                    ),
                  ),
              ]),
            ),
            Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Text(
                r.isSettled ? 'Rs 0' : _rs(r.closing.abs()),
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: amountColor),
              ),
              if (caption.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(caption, style: TextStyle(fontSize: 11.5, color: amountColor)),
                ),
            ]),
            // ✏️ ek tap edit (naam, phone, limit, opening balance …) — party kholne ki zaroorat nahi.
            IconButton(
              tooltip: Loc.t('Edit', 'ترمیم'),
              visualDensity: VisualDensity.compact,
              icon: Icon(Icons.edit_outlined, size: 20, color: p.textMuted),
              onPressed: () => _editParty(r),
            ),
          ]),
        ),
      ),
    );
  }

  Widget _txCard(AppPalette p, TxRow row) {
    final accent = row.isSale ? _green : _orange;
    final typeLabel = row.isSale ? Loc.t('Sale', 'سیل') : Loc.t('Purchase', 'خریداری');
    final date = _dateTimeFmt.format(DateTime.fromMillisecondsSinceEpoch(row.createdAt));

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: _cardDeco(p),
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: () => _openTx(row),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(row.partyName, style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: p.textDark)),
                const SizedBox(height: 6),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                  decoration: BoxDecoration(color: accent.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(20)),
                  child: Text(typeLabel, style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: accent)),
                ),
                const SizedBox(height: 4),
                Text(
                  row.isReturned ? '$date  •  ${Loc.t('Returned', 'واپس')}' : date,
                  style: TextStyle(fontSize: 11.5, color: row.isReturned ? _red : p.textMuted),
                ),
              ]),
            ),
            Text(_rs(row.amount), style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: accent)),
          ]),
        ),
      ),
    );
  }

  Widget _itemCard(AppPalette p, ItemAgg c) {
    final pr = c.product;
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: _cardDeco(p),
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: () => _showItemDetail(c),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(
                child: Text(pr.name, style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: p.textDark)),
              ),
              Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                if (pr.category.isNotEmpty)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                    decoration:
                        BoxDecoration(color: p.textMuted.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(20)),
                    child: Text(pr.category,
                        style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: p.textMuted)),
                  ),
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  // Stock SMALLEST unit mein hota hai — hamesha formatStockBreakdown se dikhayen.
                  child: Text('${Loc.t('Stock', 'اسٹاک')}: ${pr.formatStockBreakdown()}',
                      style: TextStyle(fontSize: 11.5, color: p.textMuted)),
                ),
              ]),
            ]),
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                '${Loc.t('Category', 'کیٹگری')}: ${pr.category.isEmpty ? '-' : pr.category}  ·  '
                '${Loc.t('Unit', 'یونٹ')}: ${pr.unit}',
                style: TextStyle(fontSize: 11.5, color: p.textMuted),
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Row(children: [
                if (_canSeeCost)
                  Expanded(
                    child: Text('${Loc.t('Purchase Rate', 'خرید ریٹ')}: ${_rs(pr.cost)}',
                        style: TextStyle(fontSize: 11.5, color: _orange)),
                  ),
                Expanded(
                  child: Text('${Loc.t('Retail Rate', 'ریٹیل ریٹ')}: ${_rs(pr.salePrice)}',
                      style: TextStyle(fontSize: 11.5, color: _blue)),
                ),
              ]),
            ),
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text('${Loc.t('Wholesale Rate', 'ہول سیل ریٹ')}: ${_rs(pr.wholesalePrice)}',
                  style: TextStyle(fontSize: 11.5, color: _purple)),
            ),
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Row(children: [
                Expanded(
                  child: Text('${Loc.t('Sold', 'فروخت')}: ${c.soldQty} · ${_rs(c.soldAmt)}',
                      style: TextStyle(fontSize: 12.5, color: _green)),
                ),
                if (_canSeeCost)
                  Text('${Loc.t('Purchased', 'خریدا')}: ${c.purQty} · ${_rs(c.purAmt)}',
                      style: TextStyle(fontSize: 12.5, color: _orange)),
              ]),
            ),
          ]),
        ),
      ),
    );
  }

  // ---- bottom bar

  Widget _bottomBar(AppPalette p) {
    Widget pill(String label, Color color, VoidCallback onTap) => Expanded(
          child: Material(
            color: color,
            borderRadius: BorderRadius.circular(26),
            child: InkWell(
              borderRadius: BorderRadius.circular(26),
              onTap: onTap,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 17),
                child: Center(
                  child: Text(label,
                      style: TextStyle(color: AppBrand.onFill(color), fontSize: 14, fontWeight: FontWeight.bold)),
                ),
              ),
            ),
          ),
        );

    return Container(
      padding: EdgeInsets.fromLTRB(20, 14, 20, 14 + MediaQuery.of(context).padding.bottom),
      decoration: BoxDecoration(
        color: p.cardWhite,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.10), blurRadius: 14, offset: const Offset(0, -2))],
      ),
      child: Row(children: [
        if (Session.isAdmin) ...[
          pill(Loc.t('Add Purchase', 'خریداری شامل کریں'), AppBrand.secondary,
              () => _push(const RoleGuard(allowed: {'admin'}, child: PurchaseScreen()))),
          const SizedBox(width: 10),
        ],
        Material(
          color: p.cardWhite,
          shape: CircleBorder(side: BorderSide(color: AppBrand.ink, width: 2)),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: _showQuickAdd,
            child: SizedBox(width: 52, height: 52, child: Icon(Icons.add, color: AppBrand.ink, size: 30)),
          ),
        ),
        const SizedBox(width: 10),
        pill(Loc.t('Add Sale', 'سیل شامل کریں'), AppBrand.primary, () => _push(const SaleScreen())),
      ]),
    );
  }
}
