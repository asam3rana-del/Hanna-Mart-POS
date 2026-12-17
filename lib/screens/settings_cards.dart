part of 'settings_screen.dart';

// _SettingsScreenState ka hissa — settings_screen.dart se alag kiya (sirf jagah badli, code wahi; setState => _set).

extension _SettingsCards on _SettingsScreenState {
  /// [collapsible] (default ON): title par tap se khulta/band hota hai (shuru mein band) — Settings saaf rahe;
  /// sirf License jaisa "ek nazar" wala card khula (collapsible: false).
  Widget _card(String title, IconData icon, List<Widget> children, {bool collapsible = true}) {
    final header = Row(children: [
      Icon(icon, color: ThemeManager.palette.navyInk),
      const SizedBox(width: 8),
      Expanded(child: Text(title, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16))),
    ]);
    if (collapsible) {
      return Card(
        margin: const EdgeInsets.only(bottom: 14),
        clipBehavior: Clip.antiAlias,
        child: Theme(
          // ExpansionTile ki upar/neeche ki lakeerein hatao (Card ke andar saaf dikhe).
          data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
          child: ExpansionTile(
            // ValueKey (PageStorageKey NAHI): PageStorageKey par ExpansionTile apna khula/band (bool) likhta hai, aur
            // andar ka TextField / list wahi chaabi le kar scroll (double) parhta hai => crash
            // "type 'bool' is not a subtype of type 'double?'". Khula/band card zinda rehne tak yaad rehta hai.
            key: ValueKey<String>('settings_card_$title'),
            initiallyExpanded: false,
            maintainState: true, // band karne par bhi text fields ka likha hua na jaye
            tilePadding: const EdgeInsets.symmetric(horizontal: 16),
            childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            expandedCrossAxisAlignment: CrossAxisAlignment.start,
            title: header,
            children: children,
          ),
        ),
      );
    }
    return Card(
      margin: const EdgeInsets.only(bottom: 14),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          header,
          const SizedBox(height: 12),
          ...children,
        ]),
      ),
    );
  }

  /// Groups ka chhota sunehra/halka label (DUKAAN AUR BILL, LOGIN …).
  Widget _section(String en, String ur) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 14, 4, 8),
        child: Text(
          Loc.t(en, ur),
          style: TextStyle(fontSize: 11.5, letterSpacing: 1.3, fontWeight: FontWeight.w800, color: ThemeManager.palette.textMuted),
        ),
      );

  Widget _tf(TextEditingController c, String label, {bool obscure = false, bool enabled = true, bool number = false}) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: TextField(
          controller: c, obscureText: obscure, enabled: enabled,
          keyboardType: number ? TextInputType.number : null,
          decoration: InputDecoration(labelText: label, filled: true, fillColor: ThemeManager.palette.fieldFill,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12))),
        ),
      );

  /// Hanna Mart license (Hanna Fitness jaisa): rangeen nishan + "Licensed / Free trial / Not active",
  /// plan · kab tak, aur Device ID. Tap => License screen (renew / key). Sab users dekh sakte hain.
  Widget _licenseCard() {
    return _card(collapsible: false, Loc.t('License', 'لائسنس'), Icons.verified_user_outlined, [
      ValueListenableBuilder<LicenseState>(
        valueListenable: LicenseService.instance.state,
        builder: (_, s, __) {
          final p = ThemeManager.palette;
          String plan(LicensePlan x) => switch (x) {
                LicensePlan.lifetime => Loc.t('Lifetime', 'لائف ٹائم'),
                LicensePlan.yearly => Loc.t('Yearly', 'سالانہ'),
                LicensePlan.monthly => Loc.t('Monthly', 'ماہانہ'),
                LicensePlan.days => Loc.t('Custom', 'مخصوص'),
              };
          String date(int day) => DateFormat('d MMM yyyy').format(dateFromDay(day));
          final String title;
          final String detail;
          final IconData icon;
          final Color fg;
          final Color bg;
          switch (s.status) {
            case LicenseStatus.active:
              final l = s.license!;
              title = Loc.t('Licensed', 'لائسنس یافتہ');
              detail = l.isLifetime
                  ? '${plan(l.plan)} · ${Loc.t('no expiry', 'کبھی ختم نہیں')}'
                  : '${plan(l.plan)} · ${Loc.t('valid till', 'تک')} ${date(l.expiryDay - 1)}';
              icon = Icons.verified;
              fg = p.flatTealFg;
              bg = p.flatTealBg;
            case LicenseStatus.trial:
              title = Loc.t('Free trial', 'مفت ٹرائل');
              detail = Loc.t('${s.daysLeft} days left', '${s.daysLeft} دن باقی');
              icon = Icons.hourglass_top;
              fg = p.flatAmberFg;
              bg = p.flatAmberBg;
            default:
              title = Loc.t('Not active', 'فعال نہیں');
              detail = Loc.t('Tap to activate', 'فعال کرنے کے لیے دبائیں');
              icon = Icons.lock_outline;
              fg = p.red;
              bg = p.red.withValues(alpha: 0.10);
          }
          return InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: () => _open(const LicenseScreen()),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(children: [
                Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(14)),
                  child: Icon(icon, color: fg, size: 26),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(title, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: s.usable ? p.textDark : p.red)),
                    const SizedBox(height: 2),
                    Text(detail, style: TextStyle(color: p.textMuted)),
                    Text('${Loc.t('Device ID', 'ڈیوائس آئی ڈی')}: ${LicenseService.instance.deviceCode}',
                        style: TextStyle(color: p.textMuted)),
                  ]),
                ),
                Icon(Icons.chevron_right, color: p.textMuted),
              ]),
            ),
          );
        },
      ),
    ]);
  }

  /// Sirf PC (Windows): text size, sidebar, keyboard shortcuts. Har user ka apna (is computer par).
  /// Chupke se pakri ghaltiyan (khud-ba-khud backup / background / PC copy) — dekhna aur developer ko bhejna.
  Widget _errorLogButton() => Align(
        alignment: Alignment.center,
        child: TextButton.icon(
          icon: const Icon(Icons.bug_report_outlined, size: 18),
          label: Text(Loc.t('Error log (for developer)', 'ایرر لاگ (ڈویلپر کے لیے)')),
          onPressed: () async {
            final list = await ErrorLog.entries();
            if (!mounted) return;
            await showDialog<void>(
              context: context,
              builder: (ctx) => AlertDialog(
                title: Text(Loc.t('Error log', 'ایرر لاگ')),
                content: SizedBox(
                  width: 520,
                  child: SingleChildScrollView(
                    child: SelectableText(
                      list.isEmpty ? Loc.t('No errors recorded 👍', 'کوئی ایرر نہیں 👍') : list.join('\n\n'),
                      style: const TextStyle(fontSize: 12.5),
                    ),
                  ),
                ),
                actions: [
                  if (list.isNotEmpty)
                    TextButton(
                      onPressed: () async {
                        await ErrorLog.clear();
                        if (ctx.mounted) Navigator.pop(ctx);
                      },
                      child: Text(Loc.t('Clear', 'صاف کریں')),
                    ),
                  if (list.isNotEmpty)
                    TextButton(
                      onPressed: () async {
                        try {
                          await launchUrl(CrashReporter.whatsAppUri(ErrorLog.asText(list)),
                              mode: LaunchMode.externalApplication);
                        } catch (_) {}
                      },
                      child: Text(Loc.t('Send on WhatsApp', 'واٹس ایپ پر بھیجیں')),
                    ),
                  TextButton(onPressed: () => Navigator.pop(ctx), child: Text(Loc.t('Close', 'بند کریں'))),
                ],
              ),
            );
          },
        ),
      );

  /// Extra tools on / off — kiryana dukaan ko jo nahi chahiye wo menu se chhup jaye (data nahi mitta).
  Widget _extraToolsCard() {
    return _card(Loc.t('Extra tools', 'اضافی ٹولز'), Icons.tune, [
      Text(
        Loc.t('Turn off what your shop does not use — it only hides the menu, no data is deleted. Turn on again anytime.',
            'جو آپ کی دکان میں استعمال نہیں ہوتا اسے بند کریں — صرف مینیو چھپتا ہے، کوئی ڈیٹا نہیں مٹتا۔ جب چاہیں دوبارہ آن کریں۔'),
        style: TextStyle(fontSize: 12.5, color: ThemeManager.palette.textMuted),
      ),
      const SizedBox(height: 4),
      for (final t in ExtraTools.offered)
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          dense: true,
          value: ExtraTools.on(t),
          title: Text(ExtraTools.title(t)),
          onChanged: (v) async {
            await ExtraTools.set(t, v);
            if (mounted) _set(() {});
          },
        ),
    ]);
  }

  Widget _desktopCard() {
    return _card(Loc.t('Computer (PC)', 'کمپیوٹر (PC)'), Icons.desktop_windows_outlined, [
      Text(Loc.t('Text size', 'ٹیکسٹ کا سائز'), style: const TextStyle(fontWeight: FontWeight.bold)),
      const SizedBox(height: 6),
      ValueListenableBuilder<double>(
        valueListenable: DesktopPrefs.textScale,
        builder: (_, scale, __) => Wrap(spacing: 8, runSpacing: 8, children: [
          for (final v in DesktopPrefs.textScales)
            ChoiceChip(
              label: Text(DesktopPrefs.scaleLabel(v)),
              selected: v == scale,
              onSelected: (_) => DesktopPrefs.setTextScale(v),
            ),
        ]),
      ),
      const SizedBox(height: 4),
      Text(Loc.t('Shortcut: Ctrl + / Ctrl − / Ctrl 0', 'شارٹ کٹ: Ctrl + / Ctrl − / Ctrl 0'),
          style: TextStyle(fontSize: 12.5, color: ThemeManager.palette.textMuted)),
      const SizedBox(height: 8),
      ValueListenableBuilder<bool>(
        valueListenable: DesktopPrefs.sidebarCollapsed,
        builder: (_, collapsed, __) => SwitchListTile(
          contentPadding: EdgeInsets.zero,
          dense: true,
          value: collapsed,
          onChanged: DesktopPrefs.setSidebarCollapsed,
          title: Text(Loc.t('Small side menu (icons only)', 'چھوٹا سائیڈ مینیو (صرف آئیکن)')),
          subtitle: Text(Loc.t('More room for bills and reports', 'بل اور رپورٹ کے لیے زیادہ جگہ')),
        ),
      ),
      const SizedBox(height: 4),
      OutlinedButton.icon(
        onPressed: showDesktopShortcuts,
        icon: const Icon(Icons.keyboard_outlined),
        label: Text(Loc.t('KEYBOARD SHORTCUTS (F1)', 'کی بورڈ شارٹ کٹس (F1)')),
      ),
      const SizedBox(height: 8),
      Text(
        Loc.t(
            'Printer: use "Printer Setup" above for a USB (installed in Windows) or network thermal printer.',
            'پرنٹر: اوپر "پرنٹر سیٹ اپ" سے USB (ونڈوز میں انسٹال) یا نیٹ ورک تھرمل پرنٹر چنیں۔'),
        style: TextStyle(fontSize: 12.5, color: ThemeManager.palette.textMuted),
      ),
    ]);
  }

  void _open(Widget screen) => Navigator.of(context).push(MaterialPageRoute(builder: (_) => screen));

  /// Kotlin SettingsActivity ke upar wali link rows (Parties, Items, Reports, Sale, Purchase, Expense,
  /// Cash & Bank, Shell Ledger) — usi tarteeb mein; role gates Dashboard ke barabar.
  List<Widget> _linkRows() {
    final p = ThemeManager.palette;
    // Chhoti tile (4 ek qatar mein) — pehle lambi list thi, ab Settings ke upar kam jagah.
    Widget row(IconData icon, String en, String ur, Widget screen, {Color? color}) => Material(
          color: p.cardWhite,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: p.border)),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => _open(screen),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
              child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                Icon(icon, size: 22, color: p.premium ? p.accent : (color ?? p.teal)),
                const SizedBox(height: 6),
                Text(Loc.t(en, ur),
                    maxLines: 2,
                    textAlign: TextAlign.center,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 11.5, height: 1.15, fontWeight: FontWeight.w600, color: p.textDark)),
              ]),
            ),
          ),
        );
    return [
      row(Icons.people_outline, 'Parties', 'پارٹیز', const PartyDashboardScreen()),
      row(Icons.list_alt, 'Items', 'آئٹمز', const ItemsScreen()),
      if (Permissions.canAnyReport()) row(Icons.trending_up, 'Reports', 'رپورٹس', const ReportsScreen()),
      row(Icons.receipt_outlined, 'Sale', 'سیل', const SaleScreen()),
      if (Session.isAdmin)
        row(Icons.shopping_cart_outlined, 'Purchase', 'خریداری',
            const RoleGuard(allowed: {'admin'}, child: PurchaseScreen())),
      if (Permissions.can('expense'))
        row(Icons.business_center_outlined, 'Expense', 'اخراجات',
            const PermissionGuard(permission: 'expense', child: ExpenseScreen()), color: p.navyInk),
      if (Session.isAdminOrManager && ExtraTools.on(ExtraTool.shopRent))
        row(Icons.storefront_outlined, 'Shop Rents', 'دکانوں کا کرایہ',
            const RoleGuard(allowed: {'admin', 'manager'}, child: ShopRentScreen()), color: p.navyInk),
      if (Session.isAdminOrManager && ExtraTools.on(ExtraTool.workers))
        row(Icons.badge_outlined, 'Workers', 'ورکرز',
            const RoleGuard(allowed: {'admin', 'manager'}, child: WorkersScreen()), color: p.navyInk),
      if (Session.isAdminOrManager && ExtraTools.on(ExtraTool.utilityBills))
        row(Icons.receipt_long_outlined, 'Utility Bills', 'یوٹیلیٹی بلز',
            const RoleGuard(allowed: {'admin', 'manager'}, child: UtilityBillsScreen()), color: p.navyInk),
      if (Permissions.can('cash_register'))
        row(Icons.account_balance_outlined, 'Galla', 'گلہ', const GallaScreen(initial: GallaTab.cash), color: p.navyInk),
      if (Permissions.can('zakat') && ExtraTools.on(ExtraTool.zakat))
        row(Icons.volunteer_activism_outlined, 'Zakat', 'زکوٰۃ',
            const PermissionGuard(permission: 'zakat', child: ZakatScreen()), color: p.navyInk),
      if (Permissions.can('shell_ledger') && ExtraTools.on(ExtraTool.shellLedger))
        row(Icons.inventory_2_outlined, 'Shell Ledger', 'شیل لیجر',
            const PermissionGuard(permission: 'shell_ledger', child: ShellLedgerScreen()), color: p.navyInk),
    ];
  }
}
