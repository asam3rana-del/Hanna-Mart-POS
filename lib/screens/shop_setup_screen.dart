import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../db/user_repository.dart';
import '../services/extra_tools.dart';
import '../services/payment_info.dart';
import '../theme/theme_manager.dart';
import '../utils/due_days.dart';
import '../utils/loc.dart';
import '../widgets/app_ui.dart';
import '../widgets/theme_scheme_picker.dart';

/// DUKAAN KI MALOOMAT + SETUP (Dec 2026) — ek hi jagah: (1) dukaan + account (naam, malik, phone, pata, payment
/// account, udhaar muddat — bill / receipt / WhatsApp par), (2) rang, (3) extra hisse. Settings ka alag
/// "Shop Information" form hata diya (dohra tha); Settings > Shop information yahi screen kholta hai.
/// Dashboard khud ek dafa kholta hai jab dukaan ka naam khali ho (nayi install); Settings se dobara bhi.
class ShopSetupScreen extends StatefulWidget {
  const ShopSetupScreen({super.key});

  static const doneKey = 'shop_setup_wizard_done';

  /// PURE: wizard khud kholna hai? (Admin, naam khali, pehle na dekha.)
  static bool shouldOffer({required bool isAdmin, required String shopName, required bool alreadyDone}) =>
      isAdmin && shopName.trim().isEmpty && !alreadyDone;

  static Future<bool> alreadyDone() async {
    try {
      return (await SharedPreferences.getInstance()).getBool(doneKey) ?? false;
    } catch (_) {
      return true; // shak ho to tang na karo
    }
  }

  static Future<void> markDone() async {
    try {
      await (await SharedPreferences.getInstance()).setBool(doneKey, true);
    } catch (_) {}
  }

  @override
  State<ShopSetupScreen> createState() => _ShopSetupScreenState();
}

class _ShopSetupScreenState extends State<ShopSetupScreen> {
  final _repo = UserRepository.instance;
  final _name = TextEditingController();
  final _owner = TextEditingController();
  final _phone = TextEditingController();
  final _address = TextEditingController();
  final _payInfo = TextEditingController(); // JazzCash / Raast / bank — bill aur yaad-dahani ke neeche
  final _dueDays = TextEditingController(); // default udhaar muddat (din, 0 = band)
  bool _hadName = false; // pehle se dukaan bani hai => pehle qadam par hi "Save" (teeno qadam zaroori nahi)
  int _step = 0;
  bool _saving = false;
  String _mode = ThemeManager.mode.value;
  final Map<ExtraTool, bool> _tools = {for (final t in ExtraTool.values) t: ExtraTools.on(t)};

  @override
  void initState() {
    super.initState();
    () async {
      _name.text = (await _repo.getSetting('shop_name')) ?? '';
      _owner.text = (await _repo.getSetting('shop_owner')) ?? '';
      _phone.text = (await _repo.getSetting('shop_phone')) ?? '';
      _address.text = (await _repo.getSetting('shop_address')) ?? '';
      _payInfo.text = await PaymentInfo.load();
      _dueDays.text = parseShopDueDays(await _repo.getSetting(kDueDaysSetting)).toString();
      _hadName = _name.text.trim().isNotEmpty;
      if (mounted) setState(() {});
    }();
  }

  @override
  void dispose() {
    _name.dispose();
    _owner.dispose();
    _phone.dispose();
    _address.dispose();
    _payInfo.dispose();
    _dueDays.dispose();
    super.dispose();
  }

  Future<void> _finish() async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      await _repo.setSetting('shop_name', _name.text.trim());
      await _repo.setSetting('shop_owner', _owner.text.trim());
      await _repo.setSetting('shop_phone', _phone.text.trim());
      await _repo.setSetting('shop_address', _address.text.trim());
      await PaymentInfo.save(_payInfo.text);
      await _repo.setSetting(kDueDaysSetting, parseShopDueDays(_dueDays.text).toString());
      for (final e in _tools.entries) {
        await ExtraTools.set(e.key, e.value);
      }
      await ShopSetupScreen.markDone();
      if (!mounted) return;
      AppToast.success(context, Loc.t('Shop is ready ✓', 'دکان تیار ہے ✓'));
      Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) AppToast.error(context, '$e');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _skip() async {
    await ShopSetupScreen.markDone();
    if (mounted) Navigator.of(context).pop(false);
  }

  @override
  Widget build(BuildContext context) {
    final p = ThemeManager.palette;
    final steps = [_shopStep(p), _themeStep(p), _toolsStep(p)];
    return Scaffold(
      backgroundColor: p.bg,
      appBar: AppBar(
        title: Text(Loc.t('Set up your shop', 'اپنی دکان سیٹ اپ کریں')),
        actions: [TextButton(onPressed: _saving ? null : _skip, child: Text(Loc.t('Later', 'بعد میں')))],
      ),
      body: SafeArea(
        child: Column(children: [
          Container(
            margin: const EdgeInsets.fromLTRB(14, 12, 14, 4),
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
            decoration: AppBrand.header(radius: BorderRadius.circular(18)),
            child: Row(children: [
              for (var i = 0; i < 3; i++) ...[
                Expanded(
                  child: Container(
                    height: 6,
                    decoration: BoxDecoration(
                      color: i <= _step ? AppBrand.champagne : Colors.white.withValues(alpha: 0.18),
                      borderRadius: BorderRadius.circular(3),
                    ),
                  ),
                ),
                if (i < 2) const SizedBox(width: 6),
              ],
            ]),
          ),
          Expanded(child: ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 16), children: [steps[_step]])),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
            child: Row(children: [
              if (_step > 0) ...[
                Expanded(
                  child: OutlinedButton(
                    style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(52)),
                    onPressed: _saving ? null : () => setState(() => _step--),
                    child: Text(Loc.t('Back', 'پیچھے')),
                  ),
                ),
                const SizedBox(width: 10),
              ],
              Expanded(
                flex: 2,
                child: FilledButton(
                  style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
                  onPressed: _saving || (_step == 0 && _name.text.trim().isEmpty)
                      ? null
                      : () => _step < 2 ? setState(() => _step++) : _finish(),
                  child: Text(_step < 2 ? Loc.t('Next', 'آگے') : Loc.t('Finish', 'مکمل')),
                ),
              ),
            ]),
          ),
          // Pehle se bani dukaan (Settings se khola): sirf maloomat badalni ho to yahin Save — rang / hisse wese hi.
          if (_hadName && _step < 2)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: TextButton.icon(
                onPressed: _saving || _name.text.trim().isEmpty ? null : _finish,
                icon: const Icon(Icons.save_outlined),
                label: Text(Loc.t('Save now', 'ابھی محفوظ کریں')),
              ),
          ),
        ]),
      ),
    );
  }

  Widget _title(AppPalette p, String t, String sub) => Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(t, style: TextStyle(fontSize: AppText.heading, fontWeight: FontWeight.w800, color: p.textDark)),
          const SizedBox(height: 4),
          Text(sub, style: TextStyle(fontSize: AppText.small, color: p.textMuted)),
        ]),
      );

  Widget _field(TextEditingController c, String label, IconData icon,
          {TextInputType? type, int lines = 1, String? hint, String? helper}) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: TextField(
          controller: c,
          keyboardType: lines > 1 ? TextInputType.multiline : type,
          minLines: lines,
          maxLines: lines > 1 ? lines + 2 : 1,
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(
            labelText: label,
            prefixIcon: Icon(icon),
            hintText: hint,
            helperText: helper,
            helperMaxLines: 3,
          ),
        ),
      );

  Widget _shopStep(AppPalette p) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        _title(p, Loc.t('1. Your shop', '1۔ آپ کی دکان'),
            Loc.t('Printed on every bill, receipt and WhatsApp message.', 'ہر بل، رسید اور واٹس ایپ پیغام پر چھپے گا۔')),
        _field(_name, Loc.t('Shop name *', 'دکان کا نام *'), Icons.storefront_outlined),
        _field(_owner, Loc.t('Owner name', 'مالک کا نام'), Icons.person_outline),
        _field(_phone, Loc.t('Phone', 'فون'), Icons.phone_outlined, type: TextInputType.phone),
        _field(_address, Loc.t('Address / city', 'پتہ / شہر'), Icons.place_outlined),
        const SizedBox(height: 4),
        Text(Loc.t('Account & credit', 'اکاؤنٹ اور ادھار'),
            style: TextStyle(fontWeight: FontWeight.bold, color: p.textDark)),
        const SizedBox(height: 10),
        _field(_payInfo, Loc.t('Payment account (JazzCash / Raast / bank)', 'ادائیگی اکاؤنٹ (جاز کیش / راست / بینک)'),
            Icons.account_balance_wallet_outlined,
            lines: 2,
            hint: 'JazzCash / Raast ID: 03001234567\nAccount Title: Your Name',
            helper: Loc.t('Printed at the bottom of customer bills (PDF) and added under WhatsApp reminders. Write the account name too.',
                'کسٹمر بل (PDF) کے نیچے اور واٹس ایپ یاد دہانی میں لگے گا۔ اکاؤنٹ کا نام بھی لکھیں۔')),
        _field(_dueDays, Loc.t('Default credit period (days, 0 = off)', 'ڈیفالٹ ادھار مدت (دن، 0 = بند)'),
            Icons.event_outlined,
            type: TextInputType.number),
      ]);

  Widget _themeStep(AppPalette p) {
    Widget option(String mode, String label, String sub, IconData icon) {
      final on = _mode == mode;
      return Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Material(
          color: on ? AppBrand.primary.withValues(alpha: 0.10) : p.cardWhite,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(color: on ? AppBrand.primary : p.border, width: on ? 1.6 : 1),
          ),
          child: ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            leading: Icon(icon, color: on ? AppBrand.ink : p.textMuted),
            title: Text(label, style: TextStyle(fontWeight: FontWeight.bold, color: p.textDark)),
            subtitle: Text(sub),
            trailing: on ? Icon(Icons.check_circle_rounded, color: AppBrand.ink) : null,
            onTap: () async {
              setState(() => _mode = mode);
              await ThemeManager.setMode(mode);
              if (mounted) setState(() {});
            },
          ),
        ),
      );
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _title(p, Loc.t('2. Look', '2۔ رنگ'), Loc.t('Both are premium. Change any time in Settings.', 'دونوں پریمیم ہیں۔ کبھی بھی سیٹنگز سے بدلیں۔')),
      option(ThemeManager.darkMode, Loc.t('Dark (navy + gold)', 'ڈارک (نیوی + سنہرا)'),
          Loc.t('Easy on the eyes, executive look', 'آنکھوں کے لیے آرام دہ'), Icons.dark_mode_outlined),
      option(ThemeManager.lightMode, Loc.t('Light (ivory + gold)', 'لائٹ (ہلکا + سنہرا)'),
          Loc.t('Bright shop / daylight', 'روشن دکان / دن کی روشنی'), Icons.light_mode_outlined),
      const SizedBox(height: 14),
      Text(Loc.t('Colour', 'رنگ'), style: TextStyle(fontWeight: FontWeight.bold, color: p.textDark)),
      const SizedBox(height: 8),
      const ThemeSchemePicker(),
    ]);
  }

  Widget _toolsStep(AppPalette p) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        _title(
            p,
            Loc.t('3. Extra sections', '3۔ اضافی حصے'),
            Loc.t('Sale, purchase, khata and stock are always on. Turn on only what your shop needs — keeps the app simple.',
                'سیل، خریداری، کھاتہ اور اسٹاک ہمیشہ آن۔ صرف وہی آن کریں جو آپ کی دکان کو چاہیے — ایپ سادہ رہے گی۔')),
        for (final t in ExtraTools.offered)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Material(
              color: p.cardWhite,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: p.border)),
              child: SwitchListTile(
                title: Text(ExtraTools.title(t), style: TextStyle(fontWeight: FontWeight.w600, color: p.textDark)),
                value: _tools[t] ?? false,
                onChanged: (v) => setState(() => _tools[t] = v),
              ),
            ),
          ),
      ]);
}
