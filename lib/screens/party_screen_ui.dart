part of 'party_screen.dart';

// _PartyScreenState ka hissa — party_screen.dart se alag kiya (sirf jagah badli, code wahi; setState => _set).

extension _PartyScreenUi on _PartyScreenState {
  List<Widget> _buildRows(AppPalette p) {
    final widgets = <Widget>[];
    if (_showingCustomers) {
      final filtered = _customers.where((c) {
        final running = _customerBalances[c.id] ?? 0.0;
        return partyMatchesQuery(c.name, c.phone, _query) &&
            (!_duesOnly || partyHasDue(opening: c.openingBalance, running: running, stuck: c.stuckBalance));
      }).toList();
      if (filtered.isEmpty) {
        widgets.add(_emptyCard(p, _customers.isEmpty
            ? Loc.t('No customers yet', 'کوئی کسٹمر نہیں ہے')
            : Loc.t('No matching customers', 'کوئی مماثل کسٹمر نہیں')));
      }
      for (final c in filtered) {
        widgets.add(_partyCard(
          p,
          name: c.name,
          phone: c.phone,
          opening: c.openingBalance,
          running: _customerBalances[c.id] ?? 0.0,
          stuck: c.stuckBalance,
          accent: _customerAccent,
          icon: Icons.person,
          isCustomer: true,
          partyId: c.id,
          onCall: () => _callCustomer(
              c, partyClosing(opening: c.openingBalance, running: _customerBalances[c.id] ?? 0.0, stuck: c.stuckBalance)),
          onRabta: () => _showRabta(
              c, partyClosing(opening: c.openingBalance, running: _customerBalances[c.id] ?? 0.0, stuck: c.stuckBalance)),
          onTap: () => _showCustomerHistory(c),
          onEdit: () => _editCustomer(c),
          onDelete: () => _deleteCustomer(c),
        ));
      }
    } else {
      final filtered = _suppliers.where((s) {
        final running = _supplierBalances[s.id] ?? 0.0;
        return partyMatchesQuery(s.name, s.phone, _query) &&
            (!_duesOnly || partyHasDue(opening: s.openingBalance, running: running));
      }).toList();
      if (filtered.isEmpty) {
        widgets.add(_emptyCard(p, _suppliers.isEmpty
            ? Loc.t('No suppliers yet', 'کوئی سپلائر نہیں ہے')
            : Loc.t('No matching suppliers', 'کوئی مماثل سپلائر نہیں')));
      }
      for (final s in filtered) {
        widgets.add(_partyCard(
          p,
          name: s.name,
          phone: s.phone,
          opening: s.openingBalance,
          running: _supplierBalances[s.id] ?? 0.0,
          stuck: 0.0,
          accent: _supplierAccent,
          icon: Icons.shopping_bag,
          isCustomer: false,
          partyId: s.id,
          onTap: () => _showSupplierHistory(s),
          onEdit: () => _editSupplier(s),
          onDelete: () => _deleteSupplier(s),
        ));
      }
    }
    return widgets;
  }

  Widget _header(AppPalette p) {
    return Container(
      color: p.navy,
      padding: EdgeInsets.fromLTRB(8, MediaQuery.of(context).padding.top + 10, 16, 16),
      child: Row(children: [
        IconButton(icon: const Icon(Icons.arrow_back, color: Colors.white), onPressed: () => Navigator.of(context).maybePop()),
        Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(color: p.headerBadgeOverlay, shape: BoxShape.circle),
          child: const Icon(Icons.people, color: Colors.white, size: 18),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(Loc.t('Customers & Suppliers', 'کسٹمرز اور سپلائرز'),
                style: const TextStyle(color: Colors.white, fontSize: 19, fontWeight: FontWeight.bold)),
            Text(Loc.t('Manage parties & view ledgers', 'پارٹیز کا انتظام اور کھاتے دیکھیں'),
                style: TextStyle(color: p.headerSubtitleColor, fontSize: 11.5)),
          ]),
        ),
      ]),
    );
  }

  BoxDecoration _cardDeco(AppPalette p, {double r = 16}) => BoxDecoration(
        color: p.cardWhite,
        borderRadius: BorderRadius.circular(r),
        border: Border.all(color: p.border),
        boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.05), blurRadius: 8, offset: const Offset(0, 3))],
      );

  Widget _tabs(AppPalette p) {
    Widget tab(String label, IconData icon, bool selected, Color accent, VoidCallback onTap) => Expanded(
          child: InkWell(
            borderRadius: BorderRadius.circular(24),
            onTap: onTap,
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 13),
              decoration: BoxDecoration(
                color: selected ? accent : p.fieldFill,
                borderRadius: BorderRadius.circular(24),
                border: selected ? null : Border.all(color: p.border),
              ),
              child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                Icon(icon, size: 15, color: selected ? Colors.white : p.textMuted),
                const SizedBox(width: 6),
                Text(label,
                    style: TextStyle(
                        fontSize: 12.5, fontWeight: FontWeight.bold, color: selected ? Colors.white : p.textMuted)),
              ]),
            ),
          ),
        );

    return Row(children: [
      tab(Loc.t('CUSTOMERS', 'کسٹمرز'), Icons.person, _showingCustomers, _customerAccent,
          () => _set(() => _showingCustomers = true)),
      const SizedBox(width: 12),
      tab(Loc.t('SUPPLIERS', 'سپلائرز'), Icons.shopping_bag, !_showingCustomers, _supplierAccent,
          () => _set(() => _showingCustomers = false)),
    ]);
  }

  InputDecoration _fieldDeco(AppPalette p, String hint, {Widget? prefix}) => InputDecoration(
        hintText: hint,
        hintStyle: TextStyle(color: p.textMuted, fontSize: 14),
        prefixIcon: prefix,
        isDense: true,
        filled: true,
        fillColor: p.fieldFill,
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide(color: p.border)),
        enabledBorder:
            OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide(color: p.border)),
        focusedBorder:
            OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide(color: _accent, width: 1.4)),
      );

  Widget _formCard(AppPalette p) {
    const money = TextInputType.numberWithOptions(decimal: true);
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: _cardDeco(p),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Icon(_showingCustomers ? Icons.person : Icons.shopping_bag, size: 14, color: _accent),
          const SizedBox(width: 8),
          Text(_showingCustomers ? Loc.t('Add Customer', 'کسٹمر شامل کریں') : Loc.t('Add Supplier', 'سپلائر شامل کریں'),
              style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold, color: _accent)),
        ]),
        const SizedBox(height: 12),
        TextField(
          controller: _name,
          textCapitalization: TextCapitalization.words,
          style: TextStyle(color: p.textDark),
          decoration: _fieldDeco(p, Loc.t('Name *', 'نام *')),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _phone,
          keyboardType: TextInputType.phone,
          style: TextStyle(color: p.textDark),
          decoration: _fieldDeco(p, Loc.t('Phone (optional)', 'فون (اختیاری)')).copyWith(
            suffixIcon: IconButton(
              icon: Icon(Icons.contacts, color: _accent),
              tooltip: Loc.t('Pick from contacts', 'رابطوں سے چنیں'),
              onPressed: _pickContact,
            ),
          ),
        ),
        if (_showingCustomers) ...[
          const SizedBox(height: 10),
          TextField(
            controller: _credit,
            keyboardType: money,
            style: TextStyle(color: p.textDark),
            decoration: _fieldDeco(p, Loc.t('Credit Limit (optional)', 'کریڈٹ لیمٹ (اختیاری)')),
          ),
        ],
        const SizedBox(height: 10),
        TextField(
          controller: _opening,
          keyboardType: money,
          style: TextStyle(color: p.textDark),
          decoration: _fieldDeco(p, Loc.t('Opening Balance (Rs, if any previous due)',
              'ابتدائی بیلنس (روپے، اگر کوئی پرانا واجب الادا ہو)')),
        ),
        if (_showingCustomers && _canEditStuck) ...[
          const SizedBox(height: 10),
          TextField(
            controller: _stuck,
            keyboardType: money,
            style: TextStyle(color: p.textDark),
            decoration: _fieldDeco(
                p,
                Loc.t("Stuck Balance (Rs, optional — old amount that doesn't move)",
                    'اسٹک بیلنس (روپے، اختیاری — پرانا رکا ہوا رقم)')),
          ),
        ],
        const SizedBox(height: 14),
        FilledButton(
          style: FilledButton.styleFrom(
              backgroundColor: _accent,
              padding: const EdgeInsets.symmetric(vertical: 16),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
          onPressed: _busy ? null : _save,
          child: Text(Loc.t('SAVE', 'محفوظ کریں'), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold)),
        ),
      ]),
    );
  }

  Widget _listHeader(AppPalette p) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 0, 4, 10),
        child: Row(children: [
          Icon(Icons.list, size: 16, color: p.navy),
          const SizedBox(width: 8),
          Text(Loc.t('Party List', 'پارٹی لسٹ'),
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: p.textDark)),
          const Spacer(),
          Flexible(
            child: Text(Loc.t('Tap for history · icons to edit/delete', 'تاریخ کے لیے ٹیپ کریں · ترمیم/حذف کے آئیکنز'),
                textAlign: TextAlign.end, style: TextStyle(fontSize: 11.5, color: p.textMuted)),
          ),
        ]),
      );

  Widget _searchField(AppPalette p) => TextField(
        onChanged: (v) => _set(() => _query = v),
        style: TextStyle(color: p.textDark),
        decoration: _fieldDeco(p, Loc.t('Search by name or phone', 'نام یا فون سے تلاش کریں'),
            prefix: Icon(Icons.search, size: 18, color: p.textMuted)),
      );

  Widget _chipRow(AppPalette p) {
    Widget chip(String label, IconData icon, VoidCallback? onTap, {bool active = false}) => Padding(
          padding: const EdgeInsets.only(right: 10),
          child: InkWell(
            borderRadius: BorderRadius.circular(24),
            onTap: onTap,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              decoration: BoxDecoration(
                color: active ? _accent : p.fieldFill,
                borderRadius: BorderRadius.circular(24),
                border: active ? null : Border.all(color: p.border),
              ),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(icon, size: 14, color: active ? Colors.white : p.textMuted),
                const SizedBox(width: 6),
                Text(label,
                    style: TextStyle(
                        fontSize: 12.5, fontWeight: FontWeight.bold, color: active ? Colors.white : p.textMuted)),
              ]),
            ),
          ),
        );

    // Maintenance chips kaam ke dauran (busy) band rehte hain — double-tap guard.
    VoidCallback? guard(VoidCallback f) => _busy ? null : f;
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(children: [
        chip(Loc.t('Dues only', 'صرف واجبات'), Icons.account_balance_wallet_outlined,
            () => _set(() => _duesOnly = !_duesOnly),
            active: _duesOnly),
        chip(Loc.t('Fix Balances', 'بیلنس ٹھیک کریں'), Icons.sync, guard(_fixBalances)),
        chip(Loc.t('Merge Duplicates', 'ڈپلیکیٹ ملائیں'), Icons.people_outline, guard(_mergeDuplicates)),
        chip(Loc.t('Cleanup Payments', 'ادائیگیاں صاف کریں'), Icons.account_balance_wallet_outlined,
            guard(_cleanupPayments)),
        chip(Loc.t('Cleanup Orphaned', 'بے مالک صاف کریں'), Icons.account_balance_wallet_outlined,
            guard(_cleanupOrphaned)),
      ]),
    );
  }

  Widget _emptyCard(AppPalette p, String text) => Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
        decoration: _cardDeco(p),
        alignment: Alignment.center,
        child: Text(text, style: TextStyle(color: p.textMuted, fontSize: 12.5)),
      );

  /// Closing figure ka rang party ki qism ke hisaab se (Kotlin FIX):
  ///  Customer closing > 0 => sabz (lene hain), < 0 => surkh (dene hain);
  ///  Supplier closing > 0 => surkh (dene hain), < 0 => sabz (lene hain).
  Widget _partyCard(
    AppPalette p, {
    required String name,
    required String phone,
    required double opening,
    required double running,
    required double stuck,
    required Color accent,
    required IconData icon,
    required bool isCustomer,
    int? partyId,
    VoidCallback? onCall,
    VoidCallback? onRabta,
    required VoidCallback onTap,
    required VoidCallback onEdit,
    required VoidCallback onDelete,
  }) {
    final closing = partyClosing(opening: opening, running: running, stuck: stuck);
    final isGive = partyIsGive(isCustomer: isCustomer, closing: closing);
    final closingColor = isGive ? p.red : p.flatTealFg;

    Widget action(IconData i, String label, Color color, VoidCallback onPressed, {bool danger = false}) => InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: _busy ? null : onPressed,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
            decoration: BoxDecoration(
              color: danger ? p.red.withValues(alpha: 0.12) : accent.withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(20),
            ),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(i, size: 14, color: color),
              const SizedBox(width: 6),
              Text(label, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold, color: color)),
            ]),
          ),
        );

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 12),
      decoration: _cardDeco(p),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        InkWell(
          onTap: onTap,
          child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
            PartyAvatar(
              isCustomer: isCustomer,
              partyId: partyId,
              name: name,
              radius: 21,
              onTap: partyId == null ? null : () => showPartyPhotoSheet(context, isCustomer: isCustomer, partyId: partyId),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(name, style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: p.textDark)),
                if (phone.isNotEmpty) Text(phone, style: TextStyle(fontSize: 12.5, color: p.textMuted)),
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    // Stuck ho to "Daily • Stuck" split, warna sirf Opening.
                    stuck != 0.0
                        ? '${Loc.t('Daily', 'روزانہ')}: ${_rs(opening + running)}  •  ${Loc.t('Stuck', 'اسٹک')}: ${_rs(stuck)}'
                        : '${Loc.t('Opening', 'ابتدائی')}: ${_rs(opening)}',
                    style: TextStyle(fontSize: 11.5, color: p.textMuted),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(Loc.t('Tap for full history  ›', 'مکمل تاریخ کے لیے ٹیپ کریں  ›'),
                      style: TextStyle(fontSize: 11.5, color: accent)),
                ),
              ]),
            ),
            const SizedBox(width: 10),
            Text(_rs(closing), style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: closingColor)),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.only(top: 12, bottom: 8),
          child: Divider(height: 1, color: p.border),
        ),
        Align(
          alignment: AlignmentDirectional.centerEnd,
          child: Wrap(spacing: 10, runSpacing: 8, children: [
            if (phone.isNotEmpty)
              action(Icons.phone, Loc.t('Call', 'کال کریں'), p.flatTealFg, onCall ?? () => unawaited(_dial(phone))),
            if (onRabta != null) action(Icons.forum_outlined, Loc.t('Rabta', 'رابطہ'), accent, onRabta),
            action(Icons.edit, Loc.t('Edit', 'ترمیم'), accent, onEdit),
            action(Icons.delete, Loc.t('Delete', 'حذف کریں'), p.red, onDelete, danger: true),
          ]),
        ),
      ]),
    );
  }
}
