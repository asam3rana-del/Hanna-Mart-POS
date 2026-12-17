part of 'dashboard_screen.dart';

/// PREMIUM (Executive) phone Dashboard — upar salaam + dukaan, search, "Aaj ka hisaab" (Sale / Munafa / Lene /
/// Dene — upar Munafa / Lene / Dene, neeche Aaj ki sale; Settings ke mutabiq chhupe, card tap se dikhen), bara "Nayi Sale" button (lamba dabane par Quick
/// Sale; sale par % nahi), chhoti Wasooli patti (khol kar poora card), 9 fauri kaam (Daily Report samet) + "Mazeed" button.
/// Rang palette se — Light / Dark / Premium teeno mein chalta hai; Premium mein sunehri.
extension _DashboardHome on _DashboardScreenState {
  // Grid mein ye (is tarteeb se); Sale / Quick Sale bare button mein; baqi "Mazeed" sheet mein.
  static const _primary = <String>[
    'Hanna AI', // bol kar sale / purchase / hisaab (Dec 15)
    'Reports', // Purchase ab New Sale ke saath bare button mein (Dec 14)
    'Payment\nReceived',
    'Payment\nMade',
    'Collection',
    'Customers &\nSuppliers',
    'Items',
    'Daily Report',
    'Low Stock',
    'Daily Bills', // Reports ki jagah (Reports ab "Mazeed" mein)
  ];
  static const _inHero = {'Sale', 'Quick Sale', 'Purchase'};

  Widget _homeBody(AppPalette p, MediaQueryData mq) {
    final all = _quickActions(p);
    final byName = {for (final a in all) a.en: a};
    final primary = [for (final n in _primary) if (byName[n] != null) byName[n]!];
    final more = [for (final a in all) if (!_inHero.contains(a.en) && !_primary.contains(a.en)) a];
    final cols = mq.size.width >= 600 ? 4 : 3;
    return Scaffold(
      backgroundColor: p.bg,
      body: RefreshIndicator(
        onRefresh: _refresh,
        color: p.accent,
        child: ListView(
          padding: EdgeInsets.fromLTRB(18, mq.padding.top + 18, 18, 28 + mq.padding.bottom),
          children: [
            // Executive card: dukaan + aaj ka hisaab ek chamakte card mein (Hanna series ka andaaz).
            ValueListenableBuilder<bool>(
              valueListenable: DashboardPrefs.hideAmounts,
              builder: (_, hide, __) => _heroCard(p, hide),
            ),
            const SizedBox(height: 16),
            _searchBar(p),
            if (_query.isNotEmpty) _unifiedResults(p),
            const SizedBox(height: 16),
            // New Sale + Purchase ek hi khane mein (Purchase sirf jinhein ijazat — warna akela Sale poori chaurai).
            if (byName['Purchase'] case final purchase?)
              IntrinsicHeight(
                child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Expanded(flex: 3, child: _saleButton(p, compact: true)),
                  const SizedBox(width: 10),
                  Expanded(flex: 2, child: _purchaseButton(p, purchase)),
                ]),
              )
            else
              _saleButton(p),
            if (_focus != null || (_wasooli?.total ?? 0) > 0) ...[
              const SizedBox(height: 14),
              _wasooliStrip(p),
            ],
            if (_ordersToday.isNotEmpty) ...[
              const SizedBox(height: 10),
              _ordersStrip(p),
            ],
            if (_laterCount > 0) ...[
              const SizedBox(height: 10),
              _laterStrip(p),
            ],
            if (_laterInCount > 0) ...[
              const SizedBox(height: 10),
              _laterInStrip(p),
            ],
            if (_dbProblems != null) ...[
              const SizedBox(height: 10),
              _dbHealthStrip(p),
            ],
            if (_drift > 0) ...[
              const SizedBox(height: 10),
              _driftStrip(p),
            ],
            const SizedBox(height: 22),
            _homeLabel(p, Loc.t('QUICK ACTIONS', 'فوری کام')),
            const SizedBox(height: 12),
            GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              padding: EdgeInsets.zero,
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: cols,
                mainAxisSpacing: 10,
                crossAxisSpacing: 10,
                mainAxisExtent: 96.0 * mq.textScaler.scale(1).clamp(1.0, 1.4).toDouble(),
              ),
              itemCount: primary.length,
              itemBuilder: (_, i) => _homeTile(p, primary[i]),
            ),
            if (more.isNotEmpty) ...[
              const SizedBox(height: 10),
              // "Mazeed": grid ke neeche poori chaurai — 9 tiles (3 x 3) barabar rahein.
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: p.premium ? p.accent : p.navyInk,
                  side: BorderSide(color: p.premium ? p.accent.withValues(alpha: 0.35) : p.border),
                  minimumSize: const Size.fromHeight(48),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                ),
                onPressed: () => _openMore(p, more),
                icon: const Icon(Icons.grid_view_rounded, size: 18),
                label: Text(Loc.t('More', 'مزید'), style: const TextStyle(fontWeight: FontWeight.w700)),
              ),
            ],
            if (_pending > 0) _syncPendingLabel(),
          ],
        ),
      ),
    );
  }

  // ─────────────────────────────── header

  static const _cream = Color(0xFFF7F1E3);

  /// EXECUTIVE CARD: gehra (scheme ka) rang, sunehri kinara; logo + salaam + dukaan; aaj ki sale bari sunehri raqam;
  /// neeche Lene hain / Dene hain. Raqam chhupane ki setting aur tap / long-press pehle jaise.
  Widget _heroCard(AppPalette p, bool hide) {
    final role = Session.role;
    final roleLabel = role.isEmpty ? '' : role[0].toUpperCase() + role.substring(1);
    final user = Session.username ?? '';
    final gold = p.headerAccent;
    final s = _summary;
    const keys = ['sale', 'get', 'give'];
    final allShown = keys.every(_shown.contains);
    void openReport() {
      if (Permissions.can('reports_summary')) _push(const DailyReportScreen());
    }

    void openParties() => _push(const PartyDashboardScreen());
    final saleHidden = _isHidden(hide, 'sale');

    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [p.navy, p.navyLight, p.navy],
          stops: const [0, 0.6, 1],
        ),
        borderRadius: BorderRadius.circular(26),
        border: Border.all(color: gold.withValues(alpha: 0.32)),
        boxShadow: [
          BoxShadow(color: p.navy.withValues(alpha: 0.28), blurRadius: 22, offset: const Offset(0, 10)),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(children: [
        // Halka sunehra daira (sajawat) — kone mein.
        PositionedDirectional(
          top: -60,
          end: -50,
          child: Container(
            width: 190,
            height: 190,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: gold.withValues(alpha: 0.10), width: 22),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 18, 14, 16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const HannaPosLogo(size: 44),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(
                    user.isEmpty
                        ? Loc.t('Assalam-o-Alaikum', 'السلام علیکم')
                        : '${Loc.t('Assalam-o-Alaikum', 'السلام علیکم')}, $user',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, color: _cream.withValues(alpha: 0.7), letterSpacing: 0.3),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    _shopName.isEmpty ? _DashboardScreenState._defaultShopName : _shopName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 19, height: 1.2, fontWeight: FontWeight.w900, color: gold, letterSpacing: 0.3),
                  ),
                ]),
              ),
              _ringButton(p, Icons.swap_horiz, Loc.t('Switch user', 'یوزر تبدیل کریں'), _openQuickSwitch),
              const SizedBox(width: 6),
              _homeSyncButton(p),
              const SizedBox(width: 6),
              _ringButton(p, Icons.settings_outlined, Loc.t('Settings', 'سیٹنگز'), () => _push(const SettingsScreen())),
            ]),
            const SizedBox(height: 18),
            // Aaj ki sale — bari sunehri raqam.
            Row(children: [
              Text(Loc.t("TODAY'S SALE", 'آج کی سیل'),
                  style: TextStyle(
                      fontSize: 11, letterSpacing: 1.8, fontWeight: FontWeight.w800, color: _cream.withValues(alpha: 0.65))),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: gold.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text('${s.bills} ${Loc.t('bills', 'بل')}',
                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: gold)),
              ),
              const Spacer(),
              Text('${_dateLine(DateTime.now())}${roleLabel.isEmpty ? '' : '  ·  $roleLabel'}',
                  style: TextStyle(fontSize: 11.5, color: _cream.withValues(alpha: 0.6))),
            ]),
            const SizedBox(height: 4),
            InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: () => _tapAmount(hide, 'sale', openReport),
              onLongPress: openReport,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Row(children: [
                  Flexible(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: AlignmentDirectional.centerStart,
                      child: Text(saleHidden ? 'Rs ••••••' : rsText(s.sale),
                          style: TextStyle(
                              fontSize: 34, fontWeight: FontWeight.w900, color: saleHidden ? _cream.withValues(alpha: 0.5) : gold)),
                    ),
                  ),
                  if (hide) ...[
                    const SizedBox(width: 10),
                    InkWell(
                      customBorder: const CircleBorder(),
                      onTap: () => _set(() {
                        if (allShown) {
                          _shown.clear();
                        } else {
                          _shown.addAll(keys);
                        }
                      }),
                      child: Padding(
                        padding: const EdgeInsets.all(6),
                        child: Icon(allShown ? Icons.visibility_off_outlined : Icons.visibility_outlined,
                            size: 20, color: _cream.withValues(alpha: 0.7)),
                      ),
                    ),
                  ],
                ]),
              ),
            ),
            const SizedBox(height: 14),
            // Lene hain / Dene hain — shishe jaisi patti.
            Container(
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.06),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
              ),
              child: IntrinsicHeight(
                child: Row(children: [
                  Expanded(
                    child: _heroStat(
                      label: Loc.t('To get', 'لینے ہیں'),
                      icon: Icons.south_west_rounded,
                      iconColor: const Color(0xFF7FD6B0),
                      value: _toGet,
                      hidden: _isHidden(hide, 'get'),
                      onTap: () => _tapAmount(hide, 'get', openParties),
                      onLongPress: openParties,
                    ),
                  ),
                  VerticalDivider(width: 1, thickness: 1, indent: 12, endIndent: 12, color: Colors.white.withValues(alpha: 0.10)),
                  Expanded(
                    child: _heroStat(
                      label: Loc.t('To give', 'دینے ہیں'),
                      icon: Icons.north_east_rounded,
                      iconColor: const Color(0xFFF2A28C),
                      value: _toGive,
                      hidden: _isHidden(hide, 'give'),
                      onTap: () => _tapAmount(hide, 'give', openParties),
                      onLongPress: openParties,
                    ),
                  ),
                ]),
              ),
            ),
          ]),
        ),
      ]),
    );
  }

  Widget _heroStat({
    required String label,
    required IconData icon,
    required Color iconColor,
    required double value,
    required bool hidden,
    required VoidCallback onTap,
    VoidCallback? onLongPress,
  }) =>
      InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        onLongPress: onLongPress,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
          child: Row(children: [
            Container(
              width: 30,
              height: 30,
              decoration: BoxDecoration(color: iconColor.withValues(alpha: 0.16), shape: BoxShape.circle),
              child: Icon(icon, size: 16, color: iconColor),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(label, maxLines: 1, style: TextStyle(fontSize: 11.5, color: _cream.withValues(alpha: 0.65))),
                const SizedBox(height: 2),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: AlignmentDirectional.centerStart,
                  child: Text(hidden ? 'Rs ••••' : rsText(value),
                      style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                          color: hidden ? _cream.withValues(alpha: 0.5) : _cream)),
                ),
              ]),
            ),
          ]),
        ),
      );

  /// Gol button (gehre card par): halka shisha, sunehra icon.
  Widget _ringButton(AppPalette p, IconData icon, String tooltip, VoidCallback? onTap, {Widget? child}) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: Colors.white.withValues(alpha: 0.07),
        shape: CircleBorder(side: BorderSide(color: p.headerAccent.withValues(alpha: 0.30))),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: SizedBox(
            width: 40,
            height: 40,
            child: child ?? Icon(icon, size: 18, color: p.headerAccent),
          ),
        ),
      ),
    );
  }

  Widget _homeSyncButton(AppPalette p) {
    final fg = p.headerAccent;
    return _ringButton(
      p,
      Icons.sync,
      Loc.t('Sync now', 'ابھی سنک کریں'),
      _syncing ? null : _syncNow,
      child: Stack(alignment: Alignment.center, children: [
        _syncing
            ? SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: fg))
            : Icon(Icons.sync, size: 19, color: fg),
        if (_pending > 0 && !_syncing)
          Positioned(
            top: 9,
            right: 9,
            child: Container(
              width: 9,
              height: 9,
              decoration: BoxDecoration(
                color: _DashboardScreenState._partyRed,
                shape: BoxShape.circle,
                border: Border.all(color: p.navy, width: 1.5),
              ),
            ),
          ),
      ]),
    );
  }

  String _dateLine(DateTime d) {
    const enDays = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];
    const urDays = ['پیر', 'منگل', 'بدھ', 'جمعرات', 'جمعہ', 'ہفتہ', 'اتوار'];
    const enMonths = [
      'January', 'February', 'March', 'April', 'May', 'June',
      'July', 'August', 'September', 'October', 'November', 'December',
    ];
    const urMonths = [
      'جنوری', 'فروری', 'مارچ', 'اپریل', 'مئی', 'جون',
      'جولائی', 'اگست', 'ستمبر', 'اکتوبر', 'نومبر', 'دسمبر',
    ];
    final i = d.weekday - 1;
    final m = d.month - 1;
    return Loc.isUrdu ? '${urDays[i]}، ${d.day} ${urMonths[m]}' : '${enDays[i]}, ${d.day} ${enMonths[m]}';
  }

  /// Section ka unwan: chhoti sunehri lakeer + halke huroof.
  Widget _homeLabel(AppPalette p, String text) => Padding(
        padding: const EdgeInsetsDirectional.only(start: 2),
        child: Row(children: [
          Container(width: 18, height: 3, decoration: BoxDecoration(color: p.accent, borderRadius: BorderRadius.circular(2))),
          const SizedBox(width: 8),
          Text(text, style: TextStyle(fontSize: 11.5, letterSpacing: 1.6, fontWeight: FontWeight.w800, color: p.textMuted)),
        ]),
      );

  // ─────────────────────────────── aaj ka hisaab

  bool _isHidden(bool hide, String key) => hide && !_shown.contains(key);

  /// Chhupi raqam par tap => dikhao / phir chhupao. Setting band ho (sab dikhta) to tap => us ki screen.
  void _tapAmount(bool hide, String key, VoidCallback open) {
    if (!hide) {
      open();
      return;
    }
    _set(() => _shown.contains(key) ? _shown.remove(key) : _shown.add(key));
  }

  // ─────────────────────────────── Nayi Sale

  Widget _saleButton(AppPalette p, {bool compact = false}) {
    final bg = p.premium ? p.accent : p.teal;
    final fg = p.premium ? p.onAccent : Colors.white;
    final chip = p.premium ? p.onAccent : Colors.white.withValues(alpha: 0.18);
    final chipFg = p.premium ? p.accent : Colors.white;
    return Semantics(
      button: true,
      label: Loc.t('New sale. Long press for quick sale', 'نئی سیل۔ کوئیک سیل کے لیے دیر تک دبائیں'),
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(20),
          boxShadow: [BoxShadow(color: bg.withValues(alpha: 0.35), blurRadius: 18, offset: const Offset(0, 8))],
        ),
        child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(20),
        clipBehavior: Clip.antiAlias,
        child: Ink(
        decoration: BoxDecoration(
          gradient: LinearGradient(colors: [bg, Color.lerp(bg, Colors.black, 0.14)!]),
          borderRadius: BorderRadius.circular(20),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: () => _push(const SaleScreen()),
          onLongPress: () => _push(const SaleScreen(openQuickSale: true)),
          child: Container(
            constraints: const BoxConstraints(minHeight: 70),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Row(children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(color: chip, borderRadius: BorderRadius.circular(14)),
                child: Icon(Icons.shopping_cart_outlined, color: chipFg, size: 22),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(Loc.t('New Sale', 'نئی سیل'),
                      style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: fg)),
                  const SizedBox(height: 2),
                  Text(Loc.t('Long press: Quick Sale', 'دیر تک دبائیں: کوئیک سیل'),
                      maxLines: compact ? 2 : 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: compact ? 11.5 : 12.5, color: fg.withValues(alpha: 0.75))),
                ]),
              ),
              if (!compact) Icon(Icons.add_rounded, color: fg, size: 26),
            ]),
          ),
        ),
        ),
        ),
      ),
    );
  }

  /// New Sale ke saath Purchase: card ka rang, sunehra kinara + icon (Sale se halka — Sale hi asal kaam).
  Widget _purchaseButton(AppPalette p, _Action a) => DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(20),
          boxShadow: ThemeManager.isDark.value
              ? null
              : [BoxShadow(color: p.navy.withValues(alpha: 0.06), blurRadius: 12, offset: const Offset(0, 4))],
        ),
        child: Material(
          color: p.cardWhite,
          shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20), side: BorderSide(color: p.accent.withValues(alpha: 0.45))),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => _run(a),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
              child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(color: p.accentSoft, borderRadius: BorderRadius.circular(13)),
                  child: Icon(Icons.inventory_2_outlined, color: p.accent, size: 21),
                ),
                const SizedBox(height: 6),
                Text(Loc.t('Purchase', 'خریداری'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: p.textDark)),
              ]),
            ),
          ),
        ),
      );

  // ─────────────────────────────── Wasooli patti

  Widget _wasooliStrip(AppPalette p) {
    final w = _wasooli ?? WasooliProgress.empty;
    final accent = p.premium ? p.accent : p.flatAmberFg;
    return Container(
      decoration: BoxDecoration(
        color: p.cardWhite,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: p.border),
      ),
      child: Column(children: [
        InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: () => _set(() => _wasooliOpen = !_wasooliOpen),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Expanded(
                      child: Text(Loc.t("Today's collection", 'آج کی وصولی'),
                          style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: p.textDark)),
                    ),
                    Text(
                      w.total == 0
                          ? Loc.t('Nothing due', 'کچھ نہیں')
                          : '${w.done} / ${w.total} ${Loc.t('parties', 'پارٹیاں')}',
                      style: TextStyle(fontSize: 12.5, color: p.textMuted),
                    ),
                    Icon(_wasooliOpen ? Icons.expand_less : Icons.expand_more, size: 20, color: p.textMuted),
                  ]),
                  const SizedBox(height: 8),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LinearProgressIndicator(
                      value: w.fraction,
                      minHeight: 6,
                      color: accent,
                      backgroundColor: p.border,
                    ),
                  ),
                ]),
              ),
              const SizedBox(width: 12),
              OutlinedButton(
                style: OutlinedButton.styleFrom(
                  foregroundColor: accent,
                  side: BorderSide(color: accent),
                  minimumSize: const Size(64, 44),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                ),
                onPressed: () => _push(const WasooliRunScreen()),
                child: Text(Loc.t('Start', 'شروع')),
              ),
            ]),
          ),
        ),
        if (_wasooliOpen && _focus != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
            child: TodaysCollectionCard(
              focus: _focus!,
              onOpen: () => _push(const CollectionHubScreen(initialFilter: FollowUpFilter.focus)),
              onOpenFilter: (f) => _push(CollectionHubScreen(initialFilter: f)),
              onChanged: _refresh,
              progress: _wasooli,
              onStart: () => _push(const WasooliRunScreen()),
              onOpenReceivables: () => _push(const CollectionHubScreen(initialTab: 2)),
              onReceive: (f) async {
                final id = f.party.partyId;
                if (id == null) return;
                final saved = await receiveFromParty(context, partyId: id, partyName: f.party.partyName, due: f.total);
                if (saved) await _refresh();
              },
            ),
          ),
      ]),
    );
  }

  /// Admin: kuch parties ka STORED balance asal ledger (bills + payments) se farq. Screens par baqaya ledger se hi
  /// dikhta hai (sahi), lekin stored number sync / purane hisaab mein jata hai — ek tap mein theek.
  /// Database file mein kharabi (quick_check) — sab se pehle backup, phir support.
  Widget _dbHealthStrip(AppPalette p) => Material(
        color: AppTone.bad.bg,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () => showDialog<void>(
            context: context,
            builder: (ctx) => AlertDialog(
              title: Text(Loc.t('Database problem', 'ڈیٹا بیس میں خرابی')),
              content: SingleChildScrollView(
                child: Text(
                  '${Loc.t('The data file has a problem. Take a backup NOW (Settings > Backup), keep using carefully and contact support.', 'ڈیٹا فائل میں خرابی ہے۔ ابھی بیک اپ لیں (Settings > Backup)، احتیاط سے چلائیں اور سپورٹ سے رابطہ کریں۔')}\n\n${(_dbProblems ?? const []).join('\n')}',
                ),
              ),
              actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: Text(Loc.t('OK', 'ٹھیک ہے')))],
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
            child: Row(children: [
              Icon(Icons.warning_amber_rounded, color: AppTone.bad.fg),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  Loc.t('Database problem — take a backup now', 'ڈیٹا بیس میں خرابی — ابھی بیک اپ لیں'),
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: AppTone.bad.fg),
                ),
              ),
              Icon(Icons.chevron_right, color: AppTone.bad.fg),
            ]),
          ),
        ),
      );

  Widget _driftStrip(AppPalette p) => Material(
        color: p.flatCoralBg,
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
          child: Row(children: [
            Icon(Icons.rule, color: p.flatCoralFg),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                Loc.t('Balance check: $_drift part(ies) need fixing', 'حساب چیک: $_drift پارٹی کا بیلنس ٹھیک کرنا ہے'),
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: p.flatCoralFg),
              ),
            ),
            TextButton(
              style: TextButton.styleFrom(foregroundColor: p.flatCoralFg, minimumSize: const Size(64, 44)),
              onPressed: () async {
                try {
                  final r = await PartyRepository.instance.recalculateBalances();
                  _toast(Loc.t('Fixed: ${r.customersFixed + r.suppliersFixed}', 'ٹھیک ہو گئے: ${r.customersFixed + r.suppliersFixed}'));
                } catch (e) {
                  _toast('$e');
                }
                await _refresh();
              },
              child: Text(Loc.t('Fix', 'ٹھیک کریں'), style: const TextStyle(fontWeight: FontWeight.w800)),
            ),
          ]),
        ),
      );

  /// Customers ka "baad mein dena" maal baqi — bhoolna nahi (tap => list).
  Widget _laterStrip(AppPalette p) => Material(
        color: p.flatAmberBg,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () => _push(const LaterGoodsScreen()),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
            child: Row(children: [
              Icon(Icons.inventory_2_outlined, color: p.flatAmberFg),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  Loc.t('Goods to give: $_laterCount item(s)', 'باقی مال دینا ہے: $_laterCount آئٹم'),
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: p.flatAmberFg),
                ),
              ),
              Icon(Icons.chevron_right, color: p.flatAmberFg),
            ]),
          ),
        ),
      );

  /// Advance wale orders jo AAJ dene hain — "kis ka order kis din" bhoolein nahi. Tap => Orders.
  Widget _ordersStrip(AppPalette p) {
    final n = _ordersToday.length;
    final names = orderAlertBody(_ordersToday, maxNames: 3);
    return Material(
      color: AppTone.warn.bg,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => _push(const CustomerOrdersScreen()),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
          child: Row(children: [
            Icon(Icons.local_shipping_outlined, color: AppTone.warn.fg),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(Loc.t('Orders to deliver today: $n', 'آج آرڈر دینے ہیں: $n'),
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: AppTone.warn.fg)),
                Text(names,
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: AppTone.warn.fg)),
              ]),
            ),
            Icon(Icons.chevron_right, color: AppTone.warn.fg),
          ]),
        ),
      ),
    );
  }

  /// Suppliers se abhi na mila maal ("Baad mein aayega") — tap => list.
  Widget _laterInStrip(AppPalette p) => Material(
        color: AppTone.info.bg,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () => _push(const PurchaseLaterScreen()),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
            child: Row(children: [
              Icon(Icons.local_shipping_outlined, color: AppTone.info.fg),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  Loc.t('Goods to receive: $_laterInCount item(s)', 'مال آنا باقی: $_laterInCount آئٹم'),
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: AppTone.info.fg),
                ),
              ),
              Icon(Icons.chevron_right, color: AppTone.info.fg),
            ]),
          ),
        ),
      );

  // ─────────────────────────────── fauri kaam

  Widget _homeTile(AppPalette p, _Action a) {
    final iconBg = p.premium ? p.accentSoft : a.bg;
    final iconFg = p.premium ? p.accent : a.fg;
    final edge = p.border;
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        boxShadow: ThemeManager.isDark.value
            ? null
            : [BoxShadow(color: p.navy.withValues(alpha: 0.06), blurRadius: 12, offset: const Offset(0, 4))],
      ),
      child: Material(
      color: p.cardWhite,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20), side: BorderSide(color: edge)),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => _run(a),
        child: Stack(children: [
          Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [iconBg, Color.lerp(iconBg, iconFg, 0.12)!],
                    ),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Icon(a.icon, size: 21, color: iconFg),
                ),
                const SizedBox(height: 8),
                Text(
                  Loc.t(a.en, a.ur).replaceAll('\n', ' '),
                  maxLines: 2,
                  textAlign: TextAlign.center,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12.5, height: 1.2, fontWeight: FontWeight.w700, color: p.textDark),
                ),
              ]),
            ),
          ),
          if (a.badge > 0)
            PositionedDirectional(
              top: 7,
              end: 8,
              child: Container(
                constraints: const BoxConstraints(minWidth: 20),
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: p.premium ? p.accent : _DashboardScreenState._partyRed,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  a.badge > 99 ? '99+' : '${a.badge}',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                    color: p.premium ? p.onAccent : Colors.white,
                  ),
                ),
              ),
            ),
        ]),
      ),
      ),
    );
  }

  /// "Mazeed": baqi kaam (Daily Bills, Amanat, Backup, Day book, Logout …) neeche sheet mein.
  Future<void> _openMore(AppPalette p, List<_Action> more) async {
    final picked = await showModalBottomSheet<_Action>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: ListView(shrinkWrap: true, padding: const EdgeInsets.fromLTRB(12, 0, 12, 12), children: [
          for (final a in more)
            ListTile(
              leading: Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: p.premium ? p.accentSoft : a.bg,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(a.icon, size: 19, color: p.premium ? p.accent : a.fg),
              ),
              title: Text(Loc.t(a.en, a.ur).replaceAll('\n', ' ')),
              subtitle: Text(Loc.t(a.subEn, a.subUr)),
              onTap: () => Navigator.pop(ctx, a),
            ),
        ]),
      ),
    );
    if (picked != null && mounted) _run(picked);
  }
}
