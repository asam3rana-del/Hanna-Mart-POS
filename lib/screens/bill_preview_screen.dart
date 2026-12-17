import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';

import '../db/customer_repository.dart';
import '../db/due_reminders_repository.dart' show whatsAppDigits;
import '../db/party_repository.dart';
import '../db/supplier_repository.dart';
import '../db/user_repository.dart';
import '../services/printer_service.dart';
import '../services/session.dart';
import '../widgets/slip_share.dart';
import '../utils/bill_doc.dart';
import '../utils/loc.dart';
import '../utils/slip_pdf_data.dart';
import '../utils/slip_text.dart';
import 'pack_check_screen.dart';
import '../db/later_goods_repository.dart';
import '../theme/theme_manager.dart';
import '../widgets/contact_pick_button.dart';
import '../utils/money_format.dart';
import '../widgets/app_ui.dart';
import '../app_info.dart';

/// Kotlin BillPreviewActivity: bill ka receipt-jaisa preview + PRINT (Bluetooth), WhatsApp par bhejein,
/// DONE, aur (naye bill ke baad) "+ NAYI SALE / PURCHASE BILL".
/// Pop result: 'new' agar "+ NAYA BILL" dabaya, warna null.
class BillPreviewScreen extends StatefulWidget {
  final BillDoc doc;
  final bool showNewBill;

  /// true => bill abhi save hui hai: Prev/Net balance party ke current ledger se (backdated bill par bhi).
  final bool justSaved;
  const BillPreviewScreen({super.key, required this.doc, this.showNewBill = false, this.justSaved = false});

  /// Sab call sites yahi istemal karte hain.
  static Future<String?> open(BuildContext context, BillDoc doc, {bool showNewBill = false, bool justSaved = false}) =>
      Navigator.of(context).push<String>(
          MaterialPageRoute(builder: (_) => BillPreviewScreen(doc: doc, showNewBill: showNewBill, justSaved: justSaved)));

  @override
  State<BillPreviewScreen> createState() => _BillPreviewScreenState();
}

class _BillPreviewScreenState extends State<BillPreviewScreen> {
  late BillDoc _doc = widget.doc;
  int? _partyId;
  double? _net; // Net Balance = bill ke waqt ka Prev Balance + is bill ka due
  bool _printing = false;
  String _shopAddress = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    var d = widget.doc;
    try {
      final repo = UserRepository.instance;
      _shopAddress = ((await repo.getSetting('shop_address')) ?? '').trim();
      d = d.copyWith(
        shopName: d.shopName.isEmpty ? (await repo.getSetting('shop_name')) ?? '' : d.shopName,
        shopOwner: d.shopOwner.isEmpty ? (await repo.getSetting('shop_owner')) ?? '' : d.shopOwner,
        shopPhone: d.shopPhone.isEmpty ? (await repo.getSetting('shop_phone')) ?? '' : d.shopPhone,
        receiptFooter: (await repo.getSetting('receipt_footer')) ?? '',
      );
      final name = d.partyName.trim().toLowerCase();
      if (name.isNotEmpty) {
        if (d.isPurchase) {
          final s = (await SupplierRepository.instance.listAll()).where((x) => x.name.trim().toLowerCase() == name).firstOrNull;
          if (s?.id != null) {
            _partyId = s!.id;
            d = d.copyWith(partyPhone: d.partyPhone.isEmpty ? s.phone : d.partyPhone);
            _net = widget.justSaved
                ? await PartyRepository.instance.closingBalance(isCustomer: false, partyId: s.id!)
                : (await PartyRepository.instance.balanceBeforeBill(
                        isCustomer: false, partyId: s.id!, billRef: d.ref, billDate: d.date)) +
                    d.balance;
          }
        } else {
          final c = (await CustomerRepository.instance.listAll()).where((x) => x.name.trim().toLowerCase() == name).firstOrNull;
          if (c?.id != null) {
            _partyId = c!.id;
            d = d.copyWith(partyPhone: d.partyPhone.isEmpty ? c.phone : d.partyPhone);
            _net = widget.justSaved
                ? await PartyRepository.instance.closingBalance(isCustomer: true, partyId: c.id!)
                : (await PartyRepository.instance.balanceBeforeBill(
                        isCustomer: true, partyId: c.id!, billRef: d.ref, billDate: d.date)) +
                    d.balance;
          }
        }
      }
    } catch (_) {}
    if (!d.isPurchase) d = d.copyWith(later: await _laterFor(d.ref));
    if (mounted) setState(() => _doc = d);
  }

  /// Is bill ka "baad mein dena" maal (bill / print / PDF / WhatsApp par neeche).
  Future<List<BillLater>> _laterFor(String invoice) async {
    try {
      return [
        for (final l in await LaterGoodsRepository.instance.billLines(invoice))
          if (l.laterQty > 0) BillLater(name: l.name, qty: l.laterQty, unit: l.unit),
      ];
    } catch (_) {
      return const [];
    }
  }

  Future<void> _openPackCheck() async {
    await PackCheckScreen.open(context, _doc.ref);
    final later = await _laterFor(_doc.ref);
    if (mounted) setState(() => _doc = _doc.copyWith(later: later));
  }

  void _toast(String m) => AppToast.show(context, m);

  Future<void> _print() async {
    if (_printing) return;
    setState(() => _printing = true);
    try {
      // netBalance sirf tab jab party mili ho (BillDoc.partyId ke bina footer mein nahi aata).
      final doc = _partyId == null ? _doc : _withPartyId(_doc, _partyId!);
      final err = await PrinterService.instance.printBill(doc, netBalance: _net);
      if (!mounted) return;
      _toast(err ?? Loc.t('Printed', 'پرنٹ ہو گیا'));
    } catch (e) {
      if (mounted) _toast('Print: $e');
    } finally {
      if (mounted) setState(() => _printing = false);
    }
  }

  BillDoc _withPartyId(BillDoc d, int id) => BillDoc(
        isPurchase: d.isPurchase,
        ref: d.ref,
        date: d.date,
        items: d.items,
        subtotal: d.subtotal,
        discount: d.discount,
        total: d.total,
        paid: d.paid,
        shopName: d.shopName,
        shopOwner: d.shopOwner,
        shopPhone: d.shopPhone,
        receiptFooter: d.receiptFooter,
        partyName: d.partyName,
        partyPhone: d.partyPhone,
        partyId: id,
        paymentMethod: d.paymentMethod,
        returns: d.returns,
        later: d.later,
      );

  Future<void> _sharePdf() async {
    final base = '${_doc.isPurchase ? 'Purchase' : 'Sale'}_${_doc.ref}';
    final data = billDocSlipData(_doc, netBalance: _partyId == null ? null : _net);
    await shareSlip(context, data, fileBase: base, fileName: slipAutoFileName(data, ref: _doc.ref), whatsappPhone: _doc.partyPhone);
  }

  Future<void> _whatsApp() async {
    var phone = _doc.partyPhone.trim();
    if (phone.isEmpty) {
      final ctrl = TextEditingController();
      final entered = await showDialog<String>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(Loc.t('WhatsApp number', 'واٹس ایپ نمبر')),
          content: TextField(
            controller: ctrl,
            autofocus: true,
            keyboardType: TextInputType.phone,
            decoration: InputDecoration(hintText: '03001234567', suffixIcon: ContactPickButton(phone: ctrl)),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: Text(Loc.t('Cancel', 'منسوخ'))),
            FilledButton(onPressed: () => Navigator.pop(ctx, ctrl.text.trim()), child: Text(Loc.t('Send', 'بھیجیں'))),
          ],
        ),
      );
      ctrl.dispose();
      if (entered == null || entered.isEmpty) return;
      phone = entered;
    }
    final digits = whatsAppDigits(phone);
    if (digits.isEmpty) return _toast(Loc.t('Invalid number', 'نمبر درست نہیں'));
    // Header (shop naam + phone) WhatsApp mein center dikhane ke liye monospace block mein.
    final waText = whatsAppMono(_doc.toText(netBalance: _partyId == null ? null : _net));
    final uri = Uri.parse('https://wa.me/$digits?text=${Uri.encodeComponent(waText)}');
    try {
      if (!await launchUrl(uri, mode: LaunchMode.externalApplication)) {
        await Clipboard.setData(ClipboardData(text: waText));
        _toast(Loc.t('WhatsApp not found — bill copied', 'واٹس ایپ نہیں ملا — بل کاپی ہو گیا'));
      }
    } catch (_) {
      await Clipboard.setData(ClipboardData(text: waText));
      _toast(Loc.t('Bill copied', 'بل کاپی ہو گیا'));
    }
  }

  String _m(double v) => rsText(v);
  String _q(double v) => v == v.truncateToDouble() ? v.toInt().toString() : v.toString();

  Widget _kv(String k, String v, {bool bold = false, Color? color}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(children: [
          Expanded(child: Text(k, style: TextStyle(fontWeight: bold ? FontWeight.bold : FontWeight.normal, fontSize: 14))),
          Text(v, style: TextStyle(fontWeight: bold ? FontWeight.bold : FontWeight.normal, fontSize: 14, color: color ?? ThemeManager.palette.textDark)),
        ]),
      );

  // ------------------------------------------------------------ Kotlin "Purchase Saved" screen

  String _savedDate(DateTime t) {
    final mon = t.month == 9 ? 'Sept' : DateFormat('MMM').format(t); // Kotlin: "28 Sept 2026"
    final day = t.day.toString().padLeft(2, '0');
    final hasTime = t.hour != 0 || t.minute != 0;
    return hasTime ? '$day $mon ${t.year}, ${DateFormat('hh:mm a').format(t).toLowerCase()}' : '$day $mon ${t.year}';
  }

  /// Ek line mein chhota button: card + bareek kinara, upar icon (brand rang), neeche naam. Rush kam, premium.
  Widget _tileBtn(String label, IconData icon, Color iconColor, VoidCallback? onTap) {
    final p = ThemeManager.palette;
    return Material(
      color: p.cardWhite,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: p.border)),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: SizedBox(
          height: 74,
          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(color: iconColor.withValues(alpha: 0.12), shape: BoxShape.circle),
              child: Icon(icon, size: 20, color: onTap == null ? p.textMuted : iconColor),
            ),
            const SizedBox(height: 6),
            Text(label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: AppText.small, fontWeight: FontWeight.bold, color: p.textDark)),
          ]),
        ),
      ),
    );
  }

  /// Dono preview (sale / purchase) ke neeche ke button — ek jaise:
  /// 1) WhatsApp · PDF · Print ek line; 2) (sale) Maal milao; 3) Done (navy) + Naya bill (sona) ek line.
  Widget _actions({required bool isPurchase, required bool newBill, required VoidCallback onDone}) {
    const gap = SizedBox(width: 10);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        Expanded(child: _tileBtn(Loc.t('WhatsApp', 'واٹس ایپ'), Icons.send_rounded, AppTone.whatsApp, _whatsApp)),
        gap,
        Expanded(child: _tileBtn(Loc.t('PDF', 'پی ڈی ایف'), Icons.picture_as_pdf_outlined, AppTone.pdf, _sharePdf)),
        gap,
        Expanded(
          child: _tileBtn(_printing ? Loc.t('Printing…', 'پرنٹ…') : Loc.t('Print', 'پرنٹ'), Icons.print_outlined,
              AppBrand.ink, _printing ? null : _print),
        ),
      ]),
      // Maal dete waqt har item tick / scan — kuch reh na jaye; jo abhi na diya "baad mein dena".
      if (!isPurchase) ...[
        const SizedBox(height: 10),
        OutlinedButton.icon(
          style: OutlinedButton.styleFrom(
            minimumSize: const Size.fromHeight(48),
            foregroundColor: AppBrand.ink,
            side: BorderSide(color: AppBrand.ink.withValues(alpha: 0.6)),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          ),
          onPressed: _openPackCheck,
          icon: const Icon(Icons.fact_check_outlined, size: 20),
          label: Text(Loc.t('Check items (match the bag)', 'مال ملاؤ (تھیلا چیک کریں)'),
              style: const TextStyle(fontWeight: FontWeight.bold)),
        ),
      ],
      const SizedBox(height: 12),
      Row(children: [
        Expanded(
          child: FilledButton.icon(
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(54),
              backgroundColor: newBill ? AppBrand.secondary : AppBrand.primary,
              foregroundColor: newBill ? Colors.white : AppBrand.onPrimary,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            ),
            onPressed: onDone,
            icon: const Icon(Icons.check_rounded, size: 20),
            label: Text(Loc.t('Done', 'مکمل'), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: AppText.body)),
          ),
        ),
        if (newBill) ...[
          gap,
          Expanded(
            child: FilledButton.icon(
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(54),
                backgroundColor: AppBrand.primary,
                foregroundColor: AppBrand.onPrimary,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              ),
              onPressed: () => Navigator.of(context).pop('new'),
              icon: const Icon(Icons.add_rounded, size: 20),
              label: Text(isPurchase ? Loc.t('New purchase', 'نئی خریداری') : Loc.t('New sale', 'نئی سیل'),
                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: AppText.body)),
            ),
          ),
        ],
      ]),
    ]);
  }

  Widget _sKv(String k, String v, {bool bold = false, Color? color, double size = 15}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(children: [
          Expanded(
              child: Text(k,
                  style: TextStyle(
                      fontSize: size + (bold ? 2 : 0),
                      fontWeight: bold ? FontWeight.bold : FontWeight.normal,
                      color: bold ? ThemeManager.palette.textDark : ThemeManager.palette.textMuted))),
          Flexible(
              child: Text(v,
                  textAlign: TextAlign.right,
                  style: TextStyle(
                      fontSize: size + (bold ? 2 : 0),
                      fontWeight: bold ? FontWeight.bold : FontWeight.normal,
                      color: color ?? ThemeManager.palette.textDark))),
        ]),
      );

  Widget _savedPurchase(BillDoc d) {
    final due = d.total - d.paid;
    final cashier = Session.displayName.trim().isNotEmpty ? Session.displayName.trim() : (Session.username ?? '');
    final contact = [
      if (d.shopPhone.trim().isNotEmpty) '📞 ${d.shopPhone.trim()}',
      if (_shopAddress.isNotEmpty) _shopAddress,
    ].join('  •  ');
    final hStyle = TextStyle(fontWeight: FontWeight.bold, fontSize: AppText.small, color: ThemeManager.palette.textMuted);
    return Scaffold(
      backgroundColor: ThemeManager.palette.bg,
      body: SafeArea(
        child: ListView(padding: const EdgeInsets.all(12), children: [
          Container(
            padding: const EdgeInsets.symmetric(vertical: 18, horizontal: 16),
            decoration: AppBrand.header(radius: BorderRadius.circular(18)),
            child: Column(children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: AppBrand.champagne.withValues(alpha: 0.15),
                  border: Border.all(color: AppBrand.champagne, width: 1.5),
                ),
                child: Icon(Icons.check_rounded, color: AppBrand.champagne, size: 26),
              ),
              const SizedBox(height: 8),
              Text(Loc.t('Purchase Saved', 'خریداری محفوظ ہو گئی'),
                  style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.bold)),
              const SizedBox(height: 2),
              Text(d.ref, style: TextStyle(color: AppBrand.headerSub, fontSize: AppText.body, letterSpacing: 0.4)),
            ]),
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: ThemeManager.palette.cardWhite,
              borderRadius: BorderRadius.circular(16),
              boxShadow: const [BoxShadow(color: Color(0x22000000), blurRadius: 8, offset: Offset(0, 2))],
            ),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(d.shopName.trim().isEmpty ? AppInfo.defaultShopName : d.shopName.trim(),
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: ThemeManager.palette.navyInk)),
              if (contact.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(contact, textAlign: TextAlign.center, style: TextStyle(color: ThemeManager.palette.textMuted, fontSize: 14)),
                ),
              const Divider(height: 22),
              _sKv('Supplier', d.partyName.trim().isEmpty ? 'Cash Purchase' : d.partyName.trim()),
              _sKv('Bill No', d.ref),
              _sKv('Cashier', cashier),
              _sKv('Date', _savedDate(d.date)),
              _sKv('Payment Method', d.paymentMethod),
              const Divider(height: 22),
              Row(children: [
                SizedBox(width: 26, child: Text('#', style: hStyle)),
                Expanded(flex: 4, child: Text('ITEM', style: hStyle)),
                Expanded(flex: 3, child: Text('AMOUNT', textAlign: TextAlign.center, style: hStyle)),
                Expanded(flex: 3, child: Text('QTY', textAlign: TextAlign.center, style: hStyle)),
                Expanded(flex: 3, child: Text('RATE', textAlign: TextAlign.right, style: hStyle)),
              ]),
              const SizedBox(height: 6),
              for (var n = 0; n < d.items.length; n++)
                Builder(builder: (_) {
                  final i = d.items[n];
                  return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 7),
                  child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
                    SizedBox(width: 26, child: Text('${n + 1}', style: TextStyle(fontSize: 16, color: ThemeManager.palette.textMuted))),
                    Expanded(flex: 4, child: Text(i.name, style: TextStyle(fontSize: 16, color: ThemeManager.palette.textDark))),
                    Expanded(
                        flex: 3,
                        child: Text(i.amount.round().toString(),
                            textAlign: TextAlign.center,
                            style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: ThemeManager.palette.textDark))),
                    Expanded(
                        flex: 3,
                        child: Text('${_q(i.qty)} ${i.unit}',
                            textAlign: TextAlign.center, style: TextStyle(fontSize: 16, color: ThemeManager.palette.textDark))),
                    Expanded(
                        flex: 3,
                        child: Text(i.rate.toStringAsFixed(2),
                            textAlign: TextAlign.right, style: TextStyle(fontSize: 16, color: ThemeManager.palette.textDark))),
                  ]),
                  );
                }),
              const Divider(height: 22),
              _sKv('Total Items', '${d.items.length}'),
              _sKv('Subtotal', _m(d.subtotal)),
              if (d.discount > 0.009) _sKv('Discount', '-${_m(d.discount)}'),
              _sKv('Total', _m(d.total), bold: true),
              _sKv('Paid', _m(d.paid)),
              if (due > 0.009) _sKv('Balance Due', _m(due), color: ThemeManager.palette.red),
              if (_partyId != null && _net != null && (_net!.abs() > 0.009 || (_net! - due).abs() > 0.009)) ...[
                _sKv('Prev Balance', _m(_net! - due)),
                _sKv('Net Balance', _m(_net!), bold: true, color: _net! > 0.009 ? ThemeManager.palette.red : null),
              ],
              const SizedBox(height: 8),
              Text(d.receiptFooter.trim().isEmpty ? 'Thank you! Please visit again.' : d.receiptFooter.trim(),
                  textAlign: TextAlign.center, style: TextStyle(color: ThemeManager.palette.textMuted, fontSize: 14)),
            ]),
          ),
          const SizedBox(height: 14),
          _actions(isPurchase: true, newBill: true, onDone: () => Navigator.of(context).pop('done')),
          const SizedBox(height: 30),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final d = _doc;
    final due = d.balance;
    // Purchase abhi save/update hui => Kotlin wali "Purchase Saved" screen.
    if (d.isPurchase && widget.justSaved) return _savedPurchase(d);
    final title = d.isPurchase ? Loc.t('Purchase Bill', 'خریداری بل') : Loc.t('Bill Preview', 'بل پری ویو');
    return Scaffold(
      backgroundColor: ThemeManager.palette.bg,
      appBar: AppBar(title: Text(title)),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: ThemeManager.palette.cardWhite,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: ThemeManager.palette.border),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(d.shopName.trim().isEmpty ? AppInfo.defaultShopName : d.shopName.trim(),
                textAlign: TextAlign.center, style: TextStyle(fontSize: 19, fontWeight: FontWeight.bold, color: ThemeManager.palette.navyInk)),
            if (d.shopOwner.trim().isNotEmpty)
              Text(d.shopOwner.trim(), textAlign: TextAlign.center, style: TextStyle(color: ThemeManager.palette.navyInk, fontSize: 14, fontWeight: FontWeight.w600)),
            if (d.shopPhone.trim().isNotEmpty)
              Text('📞 ${d.shopPhone.trim()}', textAlign: TextAlign.center, style: TextStyle(color: ThemeManager.palette.textMuted, fontSize: 12.5)),
            const Divider(height: 20),
            _kv(d.isPurchase ? 'Bill No' : 'Invoice', d.ref),
            _kv('Date', '${d.date.day.toString().padLeft(2, '0')}/${d.date.month.toString().padLeft(2, '0')}/${d.date.year}'),
            _kv(d.isPurchase ? 'Supplier' : 'Customer',
                d.partyName.trim().isEmpty ? (d.isPurchase ? 'Cash Purchase' : 'Walk-in') : d.partyName.trim()),
            const Divider(height: 20),
            Row(children: const [
              Expanded(flex: 3, child: Text('AMOUNT', textAlign: TextAlign.left, style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5))),
              Expanded(flex: 2, child: Text('RATE', textAlign: TextAlign.right, style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5))),
              Expanded(flex: 2, child: Text('QTY', textAlign: TextAlign.right, style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5))),
              Expanded(flex: 4, child: Text('ITEM', textAlign: TextAlign.right, style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5))),
              SizedBox(width: 24, child: Text('#', textAlign: TextAlign.right, style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5))),
            ]),
            const SizedBox(height: 6),
            for (var n = 0; n < d.items.length; n++)
              Builder(builder: (_) {
                final i = d.items[n];
                return Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Expanded(flex: 3, child: Text(i.amount.round().toString(), textAlign: TextAlign.left, style: const TextStyle(fontSize: 12.5))),
                  Expanded(flex: 2, child: Text(i.rate.toStringAsFixed(2), textAlign: TextAlign.right, style: const TextStyle(fontSize: 12.5))),
                  Expanded(flex: 2, child: Text('${_q(i.qty)} ${i.unit}', textAlign: TextAlign.right, style: const TextStyle(fontSize: 12.5))),
                  Expanded(flex: 4, child: Text(i.name, textAlign: TextAlign.right, style: const TextStyle(fontSize: 12.5))),
                  SizedBox(width: 24, child: Text('${n + 1}', textAlign: TextAlign.right, style: const TextStyle(fontSize: 12.5))),
                ]),
              );
              }),
            const Divider(height: 20),
            _kv('Total Items', '${d.items.length}'),
            _kv('Subtotal', _m(d.subtotal)),
            if (d.discount > 0.009) _kv('Discount', '-${_m(d.discount)}'),
            if (d.returns.isEmpty)
              _kv('Total', _m(d.total), bold: true)
            else ...[
              // Poora bill, phir wapsi minus, phir net (baqaya net par).
              _kv('Bill', _m(d.total), bold: true),
              for (final r in d.returns)
                _kv('Return: ${r.name} ${_q(r.qty)} ${r.unit}', '-${_m(r.amount)}', color: ThemeManager.palette.red),
              _kv('Net bill', _m(d.netTotal), bold: true),
            ],
            _kv('Paid (${d.paymentMethod})', _m(d.paid)),
            if (due > 0.009) _kv('Balance Due', _m(due), color: ThemeManager.palette.red),
            if (_partyId != null && _net != null) ...[
              _kv('Prev Balance', _m(_net! - due)),
              _kv('Net Balance', _m(_net!), bold: true, color: _net! > 0.009 ? ThemeManager.palette.red : ThemeManager.palette.textDark),
            ],
            const SizedBox(height: 10),
            Text(d.receiptFooter.trim().isEmpty ? 'Thank you! Please visit again.' : d.receiptFooter.trim(),
                textAlign: TextAlign.center, style: TextStyle(color: ThemeManager.palette.textMuted, fontSize: 12.5)),
          ]),
        ),
        const SizedBox(height: 16),
        _actions(isPurchase: d.isPurchase, newBill: widget.showNewBill, onDone: () => Navigator.of(context).pop()),
        const SizedBox(height: 30),
      ]),
    );
  }
}
