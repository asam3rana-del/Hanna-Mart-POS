import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../db/user_repository.dart';
import '../backup/pc_backup_card.dart';
import '../backup/pc_backup_mirror.dart';
import '../desktop/desktop_prefs.dart';
import '../license/license_codec.dart';
import '../license/license_screen.dart';
import '../license/license_service.dart';
import '../widgets/hanna_about_card.dart';
import '../desktop/desktop_shell.dart' show showDesktopShortcuts;
import '../models/misc_entities.dart';
import '../services/credit_guard.dart';
import '../services/credit_override_policy.dart';
import '../services/staff_auth.dart';
import '../services/app_lock.dart';
import '../services/biometric.dart';
import '../services/printer_service.dart';
import '../services/usb_printer.dart';
import '../utils/escpos.dart';
import '../services/session.dart';
import '../services/dashboard_prefs.dart';
import '../theme/theme_manager.dart';
import '../utils/loc.dart';
import '../utils/stock_policy.dart';
import '../utils/password_hasher.dart';
import '../widgets/premium_header.dart';
import '../widgets/role_guard.dart';
import '../widgets/sync_section.dart';
import '../widgets/theme_scheme_picker.dart';
import 'backup_export_screen.dart';
import 'galla_screen.dart';
import 'expense_screen.dart';
import 'items_screen.dart';
import 'login_screen.dart';
import 'party_dashboard_screen.dart';
import 'purchase_screen.dart';
import 'recycle_bin_screen.dart';
import 'reports_screen.dart';
import 'sale_screen.dart';
import 'setup_guide_screen.dart';
import 'shell_ledger_screen.dart';
import 'shop_rent_screen.dart';
import 'user_management_screen.dart';
import 'utility_bills_screen.dart';
import 'workers_screen.dart';
import 'zakat_screen.dart';
import '../services/extra_tools.dart';
import '../services/permissions.dart';
import '../widgets/permission_guard.dart';
import '../services/error_log.dart';
import '../services/crash_reporter.dart';
import 'package:url_launcher/url_launcher.dart';
import '../widgets/books_lock_card.dart';
import 'shop_setup_screen.dart';
import '../widgets/tip_banner.dart';
part 'settings_cards.dart';

/// Receipt footer / address / currency / tax fields Kotlin mein user ke kehne par hata di gayi thin — yahan bhi nahi
/// (stored receipt_footer value print par ab bhi parha jata hai, jaisa Kotlin mein).
/// Mirrors SettingsActivity.kt (pehla hissa): Shop Info, Login method, Update Login,
/// Language, Manage Users, Logout.
/// Login method: password / fingerprint / both / none. Dark mode switch.
/// Printer (Phase 12) done — Bluetooth 58/80mm. Cloud Sync (Phase 10): `SyncSection` (Sync Now / Setup / History).
/// OTP login (Phase 10): login method 'otp'. Backup row: BackupExportScreen (admin/manager).
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  /// Part files (extension) se setState.
  void _set(VoidCallback fn) => setState(fn);

  final _repo = UserRepository.instance;
  // Dukaan ki maloomat ab sirf Shop Setup wizard mein bharti hai (Dec 2026) — yahan sirf naam (test print / header).
  String _shopName = '';
  final _newUsername = TextEditingController();
  final _newPassword = TextEditingController();
  String _loginMethod = 'password';
  String _headerShop = 'My Shop'; // Kotlin loadHeaderShopName: saved shop_name, warna "My Shop"
  String _printerName = '';
  int _dots = EscPos.defaultDotsWidth;
  bool _safePrint = false;
  bool _allowShort = true;
  bool _compatPrint = false;
  bool _testing = false;

  @override
  void initState() {
    super.initState();
    _load();
    Permissions.refresh().then((_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    for (final c in [_newUsername, _newPassword]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    final shopName = (await _repo.getSetting('shop_name') ?? '').trim();
    if (!mounted) return; // screen band ho chuki => disposed controller na chhedo
    _shopName = shopName;
    _headerShop = shopName.isNotEmpty ? shopName : 'My Shop';
    final pr = await PrinterService.instance.selected();
    _printerName = pr?.name ?? '';
    _dots = await PrinterService.instance.dotsWidth();
    _allowShort = await StockPolicy.load();
    _safePrint = await PrinterService.instance.safeMode();
    _compatPrint = await PrinterService.instance.compatibleMode();
    final m = await _repo.getSetting('login_method') ?? 'password';
    if (mounted) setState(() => _loginMethod = const ['none', 'fingerprint', 'both', 'otp'].contains(m) ? m : 'password');
  }

  void _toast(String m) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));
  }

  // ------------------------------------------------------------------ Printer

  Future<void> _selectPrinter() async {
    final svc = PrinterService.instance;
    if (PrinterService.isDesktop) return _selectDesktopPrinter();
    if (!PrinterService.supported) return _toast(Loc.t('Printing needs Android, iOS or Windows', 'پرنٹنگ کے لیے اینڈرائیڈ، آئی او ایس یا ونڈوز چاہیے'));
    // Bluetooth (paired) + Android par jude hue USB printers — ek hi list.
    final bluetooth = <PrinterInfo>[];
    final btGranted = await svc.hasPermission();
    if (btGranted) bluetooth.addAll(await svc.pairedPrinters());
    final usb = await UsbPrinter.list();
    if (!mounted) return;
    if (bluetooth.isEmpty && usb.isEmpty) {
      if (!btGranted && !UsbPrinter.supported) {
        return _toast(Loc.t('Bluetooth permission dein, phir dobara SELECT PRINTER dabayein', 'بلوٹوتھ کی اجازت دیں، پھر دوبارہ دبائیں'));
      }
      return _toast(Loc.t(
          'Koi printer nahi mila. Bluetooth printer ko phone ki Bluetooth Settings se pair karein, ya USB printer cable se jodein.',
          'کوئی پرنٹر نہیں ملا۔ بلوٹوتھ پرنٹر جوڑیں یا یو ایس بی کیبل لگائیں۔'));
    }
    final picked = await showDialog<PrinterInfo>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: Text(Loc.t('Select Printer', 'پرنٹر منتخب کریں')),
        children: [
          for (final d in bluetooth) SimpleDialogOption(onPressed: () => Navigator.pop(ctx, d), child: Text('🔵  ${d.name}')),
          for (final u in usb)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, PrinterInfo('USB ${u.name}', u.address)),
              child: Text('🔌  USB: ${u.name}'),
            ),
        ],
      ),
    );
    if (picked == null) return;
    // USB: ijazat abhi le lein taake pehli print par dialog na aaye.
    final id = UsbPrinter.parse(picked.mac);
    if (id != null && !await UsbPrinter.requestPermission(id.vid, id.pid)) {
      return _toast(Loc.t('USB ki ijazat nahi mili — Allow dabayein', 'یو ایس بی کی اجازت نہیں ملی'));
    }
    await svc.savePrinter(picked.name, picked.mac);
    if (mounted) setState(() => _printerName = picked.name);
    _toast(Loc.t('Printer saved: ${picked.name}', 'پرنٹر محفوظ: ${picked.name}'));
  }

  /// Windows: installed printers ki list + "Network printer (IP)".
  Future<void> _selectDesktopPrinter() async {
    final svc = PrinterService.instance;
    List<PrinterInfo> installed = [];
    try {
      installed = await svc.systemPrinters();
    } catch (_) {}
    if (!mounted) return;
    const networkMarker = PrinterInfo('__network__', '');
    final picked = await showDialog<PrinterInfo>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: Text(Loc.t('Select Printer', 'پرنٹر منتخب کریں')),
        children: [
          for (final d in installed)
            SimpleDialogOption(onPressed: () => Navigator.pop(ctx, d), child: Text('🖨  ${d.name}')),
          SimpleDialogOption(
            onPressed: () => Navigator.pop(ctx, networkMarker),
            child: Text(Loc.t('🌐  Network printer (IP address)…', '🌐  نیٹ ورک پرنٹر (IP)…')),
          ),
        ],
      ),
    );
    if (picked == null) return;
    if (picked.name != networkMarker.name) {
      await svc.savePrinter(picked.name, picked.mac);
      if (mounted) setState(() => _printerName = picked.name);
      return _toast(Loc.t('Printer saved: ${picked.name}', 'پرنٹر محفوظ: ${picked.name}'));
    }
    final ctrl = TextEditingController();
    final input = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(Loc.t('Network printer', 'نیٹ ورک پرنٹر')),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(hintText: '192.168.1.50  (ya 192.168.1.50:9100)'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(Loc.t('Cancel', 'منسوخ'))),
          TextButton(onPressed: () => Navigator.pop(ctx, ctrl.text), child: Text(Loc.t('Save', 'محفوظ'))),
        ],
      ),
    );
    ctrl.dispose();
    if (input == null) return;
    final addr = PrinterService.tcpAddress(input);
    if (addr == null) {
      return _toast(Loc.t('IP address theek nahi (misaal: 192.168.1.50 ya 192.168.1.50:9100)', 'IP ایڈریس درست نہیں'));
    }
    final label = 'Network ${addr.substring(PrinterService.tcpPrefix.length)}';
    await svc.savePrinter(label, addr);
    if (mounted) setState(() => _printerName = label);
    _toast(Loc.t('Printer saved: $label', 'پرنٹر محفوظ: $label'));
  }

  Future<void> _testPrint() async {
    if (_testing) return;
    setState(() => _testing = true);
    final err = await PrinterService.instance.testPrint(shopName: _shopName.isEmpty ? 'My Shop' : _shopName);
    if (!mounted) return;
    setState(() => _testing = false);
    _toast(err ?? Loc.t('Test print sent', 'ٹیسٹ پرنٹ بھیج دیا'));
  }

  Future<void> _testPrintText() async {
    if (_testing) return;
    setState(() => _testing = true);
    final err = await PrinterService.instance.testPrintText(shopName: _shopName);
    if (!mounted) return;
    setState(() => _testing = false);
    _toast(err ?? Loc.t('Plain text test sent', 'سادہ ٹیکسٹ ٹیسٹ بھیج دیا'));
  }

  Future<void> _pickWidth() async {
    final options = [384, 448, 512, 576];
    final labels = {
      384: '384 dots — standard 58mm (recommended)',
      448: '448 dots',
      512: '512 dots',
      576: '576 dots — 80mm printer',
    };
    final v = await showDialog<int>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: Text(Loc.t('Print Width', 'پرنٹ چوڑائی')),
        children: [
          for (final o in options)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, o),
              child: Text('${o == _dots ? '● ' : '○ '}${labels[o]}'),
            ),
        ],
      ),
    );
    if (v == null) return;
    await PrinterService.instance.saveDotsWidth(v);
    if (mounted) setState(() => _dots = v);
    _toast(Loc.t('Print width $v dots saved. TEST PRINT karke check karein.', 'چوڑائی $v محفوظ۔ ٹیسٹ پرنٹ کر کے دیکھیں۔'));
  }

  Future<void> _setLoginMethod(String m) async {
    // Lockout se bachao: fingerprint wale modes tabhi jab device par fingerprint enrolled ho.
    if ((m == 'fingerprint' || m == 'both') && !await Biometric.isAvailable()) {
      return _toast(Loc.t('No fingerprint set up on this device', 'اس ڈیوائس پر فنگر پرنٹ سیٹ نہیں'));
    }
    await _repo.setSetting('login_method', m);
    AppLock.instance.updateCachedLoginMethod(m);
    if (mounted) setState(() => _loginMethod = m);
  }

  Future<void> _updateLogin() async {
    final current = Session.username ?? '';
    if (current.isEmpty) return _toast(Loc.t('No session, please login again', 'لاگ اِن سیشن نہیں ملا، دوبارہ لاگ اِن کریں'));
    final user = await _repo.find(current);
    if (user == null) return _toast(Loc.t('User not found', 'یوزر نہیں ملا'));

    final newName = _newUsername.text.trim();
    final newPass = _newPassword.text;
    if (newName.contains(' ')) return _toast(Loc.t('Username must not contain spaces', 'یوزر نیم میں خالی جگہ نہیں ہونی چاہیے'));
    if (newPass.isNotEmpty && newPass.length < 6) return _toast(Loc.t('Password must be at least 6 characters', 'پاس ورڈ کم از کم 6 حروف کا ہو'));
    if (newName.isEmpty && newPass.isEmpty) {
      return _toast(Loc.t('Enter a new username or password', 'نیا یوزر نیم یا پاس ورڈ لکھیں'));
    }
    final finalName = newName.isNotEmpty ? newName : user.username;
    if (finalName != user.username && await _repo.find(finalName) != null) {
      return _toast(Loc.t('Username already exists', 'یہ یوزر نیم پہلے سے موجود ہے'));
    }
    final updated = User(
      username: finalName,
      displayName: user.displayName,
      role: user.role,
      passwordHash: newPass.isNotEmpty ? await PasswordHasher.hash(newPass) : user.passwordHash,
      active: true,
      phone: user.phone,
    );
    await _repo.rename(user, updated);
    await Session.start(updated);
    _newUsername.clear();
    _newPassword.clear();
    setState(() {});
    _toast(Loc.t('Login updated', 'لاگ اِن اپڈیٹ ہو گیا'));
    // Secure cloud login ON: cloud password alag hai — purana cloud password server par check hota hai.
    if (newPass.isNotEmpty && await StaffAuth.isEnabled()) {
      if (finalName != user.username) {
        _toast(Loc.t('Cloud username/password not changed (username changed). Ask your admin to update the cloud account.',
            'کلاؤڈ یوزر نیم/پاس ورڈ نہیں بدلا (یوزر نیم بدلا ہے)۔ ایڈمن سے کلاؤڈ اکاؤنٹ اپڈیٹ کروائیں۔'));
      } else {
        final old = await _askCloudPassword();
        if (old != null && old.isNotEmpty) {
          final ok = await StaffAuth.changeMyPassword(user.username, old, newPass);
          _toast(ok
              ? Loc.t('Cloud password changed', 'کلاؤڈ پاس ورڈ بدل گیا')
              : Loc.t('Cloud password NOT changed: ${StaffAuth.lastError}', 'کلاؤڈ پاس ورڈ نہیں بدلا: ${StaffAuth.lastError}'));
        } else {
          _toast(Loc.t('Cloud password not changed (still the old one)', 'کلاؤڈ پاس ورڈ نہیں بدلا (پرانا ہی ہے)'));
        }
      }
    }
  }

  Future<String?> _askCloudPassword() async {
    if (!mounted) return null;
    final field = TextEditingController();
    return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(Loc.t('Change cloud password', 'کلاؤڈ پاس ورڈ بدلیں')),
        content: TextField(
          controller: field,
          obscureText: true,
          decoration: InputDecoration(hintText: Loc.t('Current cloud password', 'موجودہ کلاؤڈ پاس ورڈ')),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(Loc.t('Skip', 'چھوڑیں'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, field.text), child: Text(Loc.t('Change', 'بدلیں'))),
        ],
      ),
    );
  }

  Future<void> _logout() async {
    await Session.clear();
    if (!mounted) return;
    Navigator.of(context).pushAndRemoveUntil(MaterialPageRoute(builder: (_) => const LoginScreen()), (_) => false);
  }

  @override
  Widget build(BuildContext context) {
    final admin = Session.isAdmin;
    return Scaffold(
      backgroundColor: ThemeManager.palette.bg,
      appBar: AppBar(backgroundColor: ThemeManager.palette.navy, foregroundColor: Colors.white, title: Text(Loc.t('Settings', 'سیٹنگز'))),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        PremiumHeader(title: _headerShop, subtitle: Loc.t('POINT OF SALE', 'پوائنٹ آف سیل')),
        _section('OPEN QUICKLY', 'جلدی کھولیں'),
        Builder(builder: (ctx) {
          final cols = MediaQuery.sizeOf(ctx).width >= 600 ? 6 : 4;
          return GridView.count(
            crossAxisCount: cols,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 8,
            crossAxisSpacing: 8,
            childAspectRatio: 0.95,
            children: _linkRows(),
          );
        }),
        if (admin) _section('SHOP & BILL', 'دکان اور بل'),
        if (admin)
          // Ek hi jagah (Dec 2026): naam, malik, phone, pata, account / payment ki tafseel, udhaar muddat, rang aur
          // extra hisse — sab Shop Setup wizard mein. Pehle yahan alag "Shop Information" form bhi tha (dohra).
          _card(Loc.t('Shop information', 'دکان کی معلومات'), Icons.store, [
            Text(_headerShop, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
            const SizedBox(height: 4),
            Text(Loc.t('Name, owner, phone, address, payment account, credit period, colours and extra sections',
                'نام، مالک، فون، پتہ، ادائیگی اکاؤنٹ، ادھار مدت، رنگ اور اضافی حصے')),
            const SizedBox(height: 10),
            FilledButton.icon(
              onPressed: () => Navigator.of(context)
                  .push(MaterialPageRoute(builder: (_) => const ShopSetupScreen()))
                  .then((_) => _load()),
              icon: const Icon(Icons.edit_outlined),
              label: Text(Loc.t('EDIT SHOP INFORMATION', 'دکان کی معلومات بدلیں')),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: () => Navigator.of(context)
                  .push(MaterialPageRoute(builder: (_) => const RoleGuard(allowed: {'admin'}, child: SetupGuideScreen())))
                  .then((_) => _load()),
              icon: const Icon(Icons.checklist_rtl),
              label: Text(Loc.t('SHOP SETUP GUIDE (new shop)', 'دکان سیٹ اپ گائیڈ (نئی دکان)')),
            ),
            TextButton(
              onPressed: () async {
                await TipBanner.resetAll();
                if (mounted) _toast(Loc.t('Tips will show again', 'ٹپس دوبارہ نظر آئیں گی'));
              },
              child: Text(Loc.t('Show tips again', 'ٹپس دوبارہ دکھائیں')),
            ),
          ]),
        if (admin)
          _card(Loc.t('Sale', 'سیل'), Icons.point_of_sale, [
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              value: _allowShort,
              title: Text(Loc.t('Stock kam ho tab bhi sale karne den', 'اسٹاک کم ہو تب بھی سیل کرنے دیں')),
              subtitle: Text(Loc.t(
                  'ON: sale nahi rukegi, stock minus mein jayega aur warning aayegi. OFF: stock kam ho to sale block.',
                  'آن: سیل نہیں رکے گی، اسٹاک مائنس میں جائے گا۔ آف: اسٹاک کم ہو تو سیل بلاک۔')),
              onChanged: (v) async {
                await StockPolicy.save(v);
                if (mounted) setState(() => _allowShort = v);
              },
            ),
          ]),
        _section('LOGIN & SECURITY', 'لاگ اِن اور حفاظت'),
        if (admin)
          _card(Loc.t('Login Method', 'لاگ اِن کا طریقہ'), Icons.security, [
            RadioListTile<String>(
              value: 'password', groupValue: _loginMethod, onChanged: (v) => _setLoginMethod(v!),
              title: Text(Loc.t('Password Only', 'صرف پاس ورڈ')),
            ),
            RadioListTile<String>(
              value: 'fingerprint', groupValue: _loginMethod, onChanged: (v) => _setLoginMethod(v!),
              title: Text(Loc.t('Fingerprint Only', 'صرف فنگر پرنٹ')),
            ),
            RadioListTile<String>(
              value: 'both', groupValue: _loginMethod, onChanged: (v) => _setLoginMethod(v!),
              title: Text(Loc.t('Both (Password + Fingerprint)', 'دونوں (پاس ورڈ + فنگر پرنٹ)')),
            ),
            RadioListTile<String>(
              value: 'none', groupValue: _loginMethod, onChanged: (v) => _setLoginMethod(v!),
              title: Text(Loc.t('No Password', 'بغیر پاس ورڈ')),
              subtitle: Text(Loc.t('App opens directly once signed in', 'ایک بار لاگ اِن کے بعد ایپ سیدھی کھلے گی')),
            ),
            RadioListTile<String>(
              value: 'otp', groupValue: _loginMethod, onChanged: (v) => _setLoginMethod(v!),
              title: Text(Loc.t('OTP (Phone Number)', 'OTP (فون نمبر)')),
              subtitle: Text(Loc.t('Needs Cloud Sync Setup; staff phone in Manage Users', 'Cloud Sync Setup ضروری؛ اسٹاف کا فون Manage Users میں')),
            ),
          ], collapsible: true),
        _card(Loc.t('Secure Cloud Login (staff)', 'سیکیور کلاؤڈ لاگ اِن (اسٹاف)'), Icons.verified_user, [
          FutureBuilder<bool>(
            future: StaffAuth.isEnabled(),
            builder: (context, snap) => SwitchListTile(
              value: snap.data ?? false,
              onChanged: !Session.isAdmin
                  ? null
                  : (v) async {
                      await StaffAuth.setEnabled(v);
                      if (mounted) setState(() {});
                    },
              title: Text(Loc.t('Sign in to cloud with staff account', 'اسٹاف اکاؤنٹ سے کلاؤڈ میں سائن اِن')),
              subtitle: Text(Loc.t(
                  'OFF = current behaviour. ON needs the staff backend + App Check set up (see docs/STAFF_AUTH_BACKEND_SETUP.md); sync never falls back to anonymous.',
                  'آف = موجودہ طریقہ۔ آن کے لیے اسٹاف بیک اینڈ + App Check سیٹ اپ ضروری ہے؛ سنک کبھی anonymous پر واپس نہیں جاتا۔')),
            ),
          ),
        ]),
        _card(Loc.t('Credit limit override', 'کریڈٹ لیمٹ اجازت'), Icons.lock, [
          FutureBuilder<bool>(
            future: CreditOverridePolicy.managersOnly(),
            builder: (context, snap) => SwitchListTile(
              value: snap.data ?? false,
              onChanged: Session.isAdmin
                  ? (v) async {
                      await CreditOverridePolicy.setManagersOnly(v);
                      if (mounted) setState(() {});
                    }
                  : null,
              title: Text(Loc.t('Only admin/manager can "Save Anyway"', 'صرف ایڈمن/منیجر "پھر بھی محفوظ کریں" کر سکتا ہے')),
              subtitle: Text(Loc.t(
                  'OFF = any user can save a bill over the credit limit after confirming (current behaviour). ON = cashier cannot. Only admin can change this.',
                  'آف = کوئی بھی صارف تصدیق کے بعد لیمٹ سے اوپر بل محفوظ کر سکتا ہے (موجودہ طریقہ)۔ آن = کیشیئر نہیں کر سکتا۔ صرف ایڈمن بدل سکتا ہے۔')),
            ),
          ),
        ]),
        _card(Loc.t('Server credit-limit check', 'سرور کریڈٹ لیمٹ چیک'), Icons.shield, [
          FutureBuilder<bool>(
            future: const CreditGuard().isEnabled(),
            builder: (context, snap) => SwitchListTile(
              value: snap.data ?? false,
              onChanged: !Session.isAdmin
                  ? null
                  : (v) async {
                      await const CreditGuard().setEnabled(v);
                      if (mounted) setState(() {});
                    },
              title: Text(Loc.t('Check credit limit with the server (online)', 'کریڈٹ لیمٹ سرور سے چیک کریں (آن لائن)')),
              subtitle: Text(Loc.t(
                  'OFF = current behaviour. ON needs the reserveCredit function deployed (docs/SERVER_CREDIT_CHECK.md). Offline sales still go through and use only the local check.',
                  'آف = موجودہ طریقہ۔ آن کے لیے reserveCredit فنکشن ڈیپلائے ہونا ضروری ہے۔ آف لائن سیل پھر بھی ہوتی ہے اور صرف مقامی چیک چلتا ہے۔')),
            ),
          ),
        ]),
        _card(Loc.t('My Login', 'میرا لاگ اِن'), Icons.person, [
          _tf(TextEditingController(text: Session.username ?? ''), Loc.t('Current Username', 'موجودہ یوزر نیم'), enabled: false),
          _tf(_newUsername, Loc.t('New Username', 'نیا یوزر نیم')),
          _tf(_newPassword, Loc.t('New Password', 'نیا پاس ورڈ'), obscure: true),
          FilledButton(onPressed: _updateLogin, child: Text(Loc.t('UPDATE LOGIN', 'لاگ اِن اپڈیٹ کریں'))),
        ], collapsible: true),
        _section('PRINT, BACKUP & SYNC', 'پرنٹ، بیک اپ اور سنک'),
        _card(
          PrinterService.isDesktop
              ? Loc.t('Printer Setup (Windows / Network)', 'پرنٹر سیٹ اپ (ونڈوز / نیٹ ورک)')
              : Loc.t('Printer Setup (58mm Bluetooth)', 'پرنٹر سیٹ اپ (58mm بلوٹوتھ)'),
          Icons.print,
          [
          Row(children: [
            Icon(Icons.circle, size: 12, color: _printerName.isEmpty ? ThemeManager.palette.red : ThemeManager.palette.teal),
            const SizedBox(width: 8),
            Expanded(
              child: Text(_printerName.isEmpty
                  ? Loc.t('No printer selected', 'کوئی پرنٹر منتخب نہیں')
                  : Loc.t('Selected: $_printerName', 'منتخب: $_printerName')),
            ),
          ]),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(child: OutlinedButton(onPressed: _selectPrinter, child: Text(Loc.t('SELECT PRINTER', 'پرنٹر منتخب کریں')))),
            const SizedBox(width: 10),
            Expanded(child: OutlinedButton(onPressed: _testing ? null : _testPrint, child: Text(Loc.t('TEST PRINT', 'ٹیسٹ پرنٹ')))),
          ]),
          const SizedBox(height: 8),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            dense: true,
            value: _safePrint,
            title: Text(Loc.t('Safe print (slower)', 'محفوظ پرنٹ (آہستہ)')),
            subtitle: Text(Loc.t('ON karein agar print mein Chinese / kachra aaye (aam tor par OFF theek hai)', 'اگر پرنٹ میں چینی جیسا کچرا آئے تو آن رکھیں')),
            onChanged: (v) async {
              await PrinterService.instance.saveSafeMode(v);
              if (mounted) setState(() => _safePrint = v);
            },
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            dense: true,
            value: _compatPrint,
            title: Text(Loc.t('Compatible print mode', 'کمپیٹیبل پرنٹ موڈ')),
            subtitle: Text(Loc.t('Chinese / kachra aaye to ON karke TEST PRINT karein', 'چینی کچرا آئے تو آن کر کے ٹیسٹ پرنٹ کریں')),
            onChanged: (v) async {
              await PrinterService.instance.saveCompatibleMode(v);
              if (mounted) setState(() => _compatPrint = v);
            },
          ),
          OutlinedButton(
            onPressed: _pickWidth,
            child: Text(Loc.t('PRINT WIDTH: $_dots (garbled print? try 384)', 'پرنٹ چوڑائی: $_dots')),
          ),
          const SizedBox(height: 8),
          OutlinedButton(
            onPressed: _testing ? null : _testPrintText,
            child: Text(Loc.t('PLAIN TEXT TEST (English only)', 'سادہ ٹیکسٹ ٹیسٹ (صرف انگریزی)')),
          ),
        ], collapsible: true),
        // Kotlin Settings mein Backup/Export row (BackupExportScreen ka apna RoleGuard admin/manager).
        if (Session.isAdminOrManager)
          _card(Loc.t('Backup & Export', 'بیک اپ اور ایکسپورٹ'), Icons.save_outlined, [
            Text(Loc.t('Encrypted backup, restore, CSV / PDF export', 'انکرپٹڈ بیک اپ، ریسٹور، CSV / PDF ایکسپورٹ')),
            const SizedBox(height: 10),
            OutlinedButton(
              onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const BackupExportScreen())),
              child: Text(Loc.t('OPEN BACKUP & EXPORT', 'بیک اپ اور ایکسپورٹ کھولیں')),
            ),
          ]),
        const SyncSection(),
        _section('APP', 'ایپ'),
        _licenseCard(),
        if (DesktopPrefs.isDesktop) _desktopCard(),
        if (Session.isAdminOrManager) _extraToolsCard(),
        // Windows: har backup ki copy dusri drive (D: …) par — Windows kharab / format hone par bhi bache.
        if (admin && PcBackupMirror.supported) const PcBackupCard(),
        _card(Loc.t('Appearance', 'ظاہری شکل'), Icons.dark_mode, [
          // Sirf Light / Dark — dono Executive Premium (navy + sona). Pehli dafa => Dark.
          ValueListenableBuilder<String>(
            valueListenable: ThemeManager.mode,
            builder: (_, mode, __) => SizedBox(
              width: double.infinity,
              child: SegmentedButton<String>(
                showSelectedIcon: false,
                segments: [
                  ButtonSegment(value: ThemeManager.lightMode, icon: const Icon(Icons.light_mode_outlined, size: 18),
                      label: Text(Loc.t('Light', 'لائٹ'))),
                  ButtonSegment(value: ThemeManager.darkMode, icon: const Icon(Icons.dark_mode_outlined, size: 18),
                      label: Text(Loc.t('Dark', 'ڈارک'))),
                ],
                selected: {mode},
                onSelectionChanged: (s) => ThemeManager.setMode(s.first),
              ),
            ),
          ),
          const SizedBox(height: 14),
          // Rang-scheme (Dec 2026): Navy Gold + 5 premium — har ek Light / Dark dono mein.
          Text(Loc.t('Colour scheme', 'رنگ'), style: const TextStyle(fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          const ThemeSchemePicker(),
          const SizedBox(height: 6),
          // Dashboard par Sale / Munafa / Lene / Dene "Rs ••••" — tap karne par dikhe (gahak ke saamne raqam na dikhe).
          ValueListenableBuilder<bool>(
            valueListenable: DashboardPrefs.hideAmounts,
            builder: (_, hide, __) => SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: hide,
              onChanged: DashboardPrefs.setHideAmounts,
              title: Text(Loc.t('Hide amounts on Dashboard', 'ڈیش بورڈ پر رقم چھپی رہے')),
              subtitle: Text(Loc.t('Tap a card to see it', 'دیکھنے کے لیے کارڈ پر ٹیپ کریں')),
            ),
          ),
        ]),
        _card(Loc.t('Language', 'زبان'), Icons.language, [
          SegmentedButton<String>(
            segments: const [ButtonSegment(value: 'en', label: Text('English')), ButtonSegment(value: 'ur', label: Text('اردو'))],
            selected: {Loc.language.value},
            onSelectionChanged: (s) => Loc.setLanguage(s.first),
          ),
        ]),
        if (admin) _section('ADMIN', 'ایڈمن'),
        if (admin)
          _card(Loc.t('Recycle Bin', 'ری سائیکل بِن'), Icons.restore_from_trash_outlined, [
            Text(Loc.t('Restore deleted bills, expenses, payments, parties, items and workers',
                'حذف کیے گئے بل، خرچے، ادائیگیاں، پارٹیاں، آئٹمز اور ورکرز واپس لائیں')),
            const SizedBox(height: 10),
            OutlinedButton(
              onPressed: () => _open(const RecycleBinScreen()),
              child: Text(Loc.t('OPEN RECYCLE BIN', 'ری سائیکل بن کھولیں')),
            ),
          ]),
        if (admin)
          _card(Loc.t('Close books (day lock)', 'کھاتے بند (دن لاک)'), Icons.lock_clock_outlined, const [BooksLockCard()]),
        if (admin)
          _card(Loc.t('Users', 'یوزرز'), Icons.people, [
            OutlinedButton(
              onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const UserManagementScreen())),
              child: Text(Loc.t('MANAGE USERS', 'یوزرز مینیج کریں')),
            ),
          ]),
        // Hanna Fitness jaisa About card (logo, version, Hanna Solutions · Asam Hameed, WhatsApp support).
        const HannaAboutCard(),
        if (admin) _errorLogButton(),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: _logout,
          icon: Icon(Icons.logout, color: ThemeManager.palette.red),
          label: Text(Loc.t('Logout', 'لاگ آؤٹ'), style: TextStyle(color: ThemeManager.palette.red)),
        ),
      ]),
    );
  }
}
