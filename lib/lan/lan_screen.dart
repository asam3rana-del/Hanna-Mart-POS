import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/session.dart';
import '../sync/branch_config_store.dart';
import '../theme/theme_manager.dart';
import '../utils/loc.dart';
import 'lan_boot.dart';
import 'lan_config.dart';
import 'lan_discovery.dart';
import 'lan_relay.dart';
import 'lan_server.dart';

/// Settings > WiFi Server: is device ko dukaan ka main PC (server) banao, ya counter ko main PC se jodo.
class LanScreen extends StatefulWidget {
  const LanScreen({super.key});

  @override
  State<LanScreen> createState() => _LanScreenState();
}

class _LanScreenState extends State<LanScreen> {
  List<String> _ips = const [];
  List<FoundServer>? _found;
  bool _busy = false;
  final _host = TextEditingController();
  final _key = TextEditingController();
  final _port = TextEditingController(text: '${LanConfig.defaultPort}');
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    _host.text = LanConfig.savedHost;
    if (LanConfig.mode == 'client') {
      _key.text = LanConfig.key;
      _port.text = '${LanConfig.port}';
    }
    LanServer.localIps().then((v) {
      if (mounted) setState(() => _ips = v);
    });
    _tick = Timer.periodic(const Duration(seconds: 5), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    _host.dispose();
    _key.dispose();
    _port.dispose();
    super.dispose();
  }

  void _toast(String m) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  Future<void> _run(Future<void> Function() f) async {
    setState(() => _busy = true);
    try {
      await f();
    } catch (e) {
      _toast('$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<bool> _confirm(String title, String body) async =>
      await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(title),
          content: Text(body),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(Loc.t('Cancel', 'منسوخ'))),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(Loc.t('Yes', 'ہاں'))),
          ],
        ),
      ) ==
      true;

  Future<void> _makeServer() async {
    if (!BranchConfigStore.isConfigured()) {
      _toast(Loc.t('Save a Branch Code first (Settings > Cloud Sync Setup)', 'پہلے برانچ کوڈ محفوظ کریں (Settings > Cloud Sync Setup)'));
      return;
    }
    if (!await _confirm(
      Loc.t('Make this PC the main server?', 'یہ PC مین سرور بنائیں؟'),
      Loc.t('Counters will sync with this PC over WiFi. Keep this PC ON and Hanna Mart open while the shop is open. '
          'If Windows asks, tap "Allow access".',
          'کاؤنٹر WiFi پر اسی PC سے سنک کریں گے۔ دکان کھلی ہو تو یہ PC آن اور Hanna Mart کھلی رکھیں۔ '
          'Windows پوچھے تو "Allow access" دبائیں۔'),
    )) {
      return;
    }
    await _run(() async {
      await LanBoot.becomeServer();
      _toast(Loc.t('Server started', 'سرور چل گیا'));
    });
  }

  Future<void> _find() async {
    setState(() => _found = null);
    final f = await LanDiscovery.find();
    if (!mounted) return;
    setState(() => _found = f);
    if (f.length == 1) _host.text = f.first.ip;
    if (f.isEmpty) {
      _toast(Loc.t('No server found on this WiFi — type the IP shown on the main PC', 'اس WiFi پر سرور نہیں ملا — مین PC پر لکھا IP ٹائپ کریں'));
    }
  }

  Future<void> _connect() async {
    final host = _host.text.trim();
    final port = int.tryParse(_port.text.trim()) ?? LanConfig.defaultPort;
    final key = _key.text.trim().toUpperCase();
    if (host.isEmpty || key.isEmpty) {
      _toast(Loc.t('Enter server IP and password', 'سرور کا IP اور پاس ورڈ لکھیں'));
      return;
    }
    await _run(() async {
      final info = await LanDiscovery.info(host, port, key);
      if (info == null) {
        _toast(Loc.t('Server not reachable — same WiFi? main PC on?', 'سرور تک رسائی نہیں — ایک ہی WiFi؟ مین PC آن ہے؟'));
        return;
      }
      if (info['error'] == 'password') {
        _toast(Loc.t('Wrong password', 'غلط پاس ورڈ'));
        return;
      }
      final branch = (info['branch'] ?? '').toString();
      final shop = (info['shop'] ?? '').toString();
      if (!mounted) return;
      final ok = await _confirm(
        Loc.t('Connect to ${shop.isEmpty ? host : shop}?', '${shop.isEmpty ? host : shop} سے جوڑیں؟'),
        Loc.t('Branch: $branch\nThis device will sync with the main PC over WiFi (not the cloud). '
            'All shop data will be loaded from the server.',
            'برانچ: $branch\nیہ ڈیوائس کلاؤڈ کی بجائے WiFi پر مین PC سے سنک کرے گی۔ دکان کا سارا ڈیٹا سرور سے آئے گا۔'),
      );
      if (!ok) return;
      if (branch.isNotEmpty && branch != BranchConfigStore.current) await BranchConfigStore.set(branch);
      await LanBoot.becomeClient(host: host, port: port, key: key, shop: shop);
      _toast(Loc.t('Connected — syncing…', 'جڑ گیا — سنک ہو رہا ہے…'));
    });
  }

  Future<void> _off() async {
    if (!await _confirm(
      Loc.t('Turn off WiFi sync?', 'WiFi سنک بند کریں؟'),
      Loc.t('This device will sync directly with the cloud again (needs internet + Cloud Sync Setup).',
          'یہ ڈیوائس دوبارہ سیدھا کلاؤڈ سے سنک کرے گی (انٹرنیٹ + Cloud Sync Setup ضروری)۔'),
    )) {
      return;
    }
    await _run(() async {
      await LanBoot.turnOff();
      _toast(Loc.t('WiFi sync off', 'WiFi سنک بند'));
    });
  }

  Widget _card(AppPalette p, List<Widget> children) => Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: p.cardWhite, borderRadius: BorderRadius.circular(16), border: Border.all(color: p.border)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
      );

  Widget _copyRow(AppPalette p, String label, String value) => Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label, style: TextStyle(color: p.textMuted, fontSize: 12)),
            SelectableText(value, style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: p.navyInk, letterSpacing: 1)),
          ]),
        ),
        IconButton(
          icon: const Icon(Icons.copy),
          onPressed: () {
            Clipboard.setData(ClipboardData(text: value));
            _toast(Loc.t('Copied', 'کاپی ہو گیا'));
          },
        ),
      ]);

  @override
  Widget build(BuildContext context) {
    final p = ThemeManager.palette;
    final admin = Session.isAdmin;
    final mode = LanConfig.mode;
    final canServe = Platform.isWindows || Platform.isLinux || Platform.isMacOS;
    return Scaffold(
      backgroundColor: p.bg,
      appBar: AppBar(title: Text(Loc.t('WiFi Server (shop network)', 'WiFi سرور (دکان کا نیٹ ورک)'))),
      body: ListView(padding: const EdgeInsets.all(12), children: [
        Text(
          Loc.t('One PC in the shop becomes the main server; all counters sync with it over the same WiFi — fast, and '
              'works even when the internet is down. When internet is on, the main PC also sends everything to the cloud.',
              'دکان کا ایک PC مین سرور بنتا ہے؛ سب کاؤنٹر اسی WiFi پر اس سے سنک کرتے ہیں — تیز، اور انٹرنیٹ بند ہو تو بھی چلتا ہے۔ '
              'انٹرنیٹ ہو تو مین PC سب کچھ کلاؤڈ پر بھی بھیجتا ہے۔'),
          style: TextStyle(color: p.textMuted, fontSize: 12.5),
        ),
        const SizedBox(height: 12),
        if (mode == 'server') ...[
          _card(p, [
            Row(children: [
              Icon(LanServer.instance.running ? Icons.wifi_tethering : Icons.wifi_tethering_off,
                  color: LanServer.instance.running ? p.flatTealFg : p.red),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  LanServer.instance.running
                      ? Loc.t('This PC is the main server', 'یہ PC مین سرور ہے')
                      : Loc.t('Server not running: ${LanServer.instance.status.value}', 'سرور نہیں چل رہا: ${LanServer.instance.status.value}'),
                  style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
                ),
              ),
            ]),
            const Divider(height: 22),
            Text(Loc.t('On each counter enter:', 'ہر کاؤنٹر پر لکھیں:'), style: const TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(height: 6),
            if (_ips.isEmpty)
              Text(Loc.t('No WiFi / network found on this PC', 'اس PC پر WiFi / نیٹ ورک نہیں ملا'), style: TextStyle(color: p.red))
            else
              for (final ip in _ips.take(2)) _copyRow(p, Loc.t('Server IP', 'سرور IP'), ip),
            _copyRow(p, Loc.t('Password', 'پاس ورڈ'), LanConfig.key),
            Text('Port ${LanConfig.port}', style: TextStyle(color: p.textMuted, fontSize: 12)),
            const Divider(height: 22),
            Text(
              '${Loc.t('Counters connected (last 2 min)', 'جڑے کاؤنٹر (پچھلے 2 منٹ)')}: '
              '${LanServer.instance.recentClients.where((c) => c != '127.0.0.1').length}',
            ),
            ValueListenableBuilder<String>(
              valueListenable: LanRelay.instance.status,
              builder: (_, s, __) => Text(
                '${Loc.t('Cloud', 'کلاؤڈ')}: ${s.isEmpty ? '…' : s == 'cloud-off' ? Loc.t('not set (WiFi only)', 'سیٹ نہیں (صرف WiFi)') : s == 'offline' ? Loc.t('no internet — will send later', 'انٹرنیٹ نہیں — بعد میں بھیجے گا') : s}',
                style: TextStyle(color: p.textMuted, fontSize: 12.5),
              ),
            ),
            const SizedBox(height: 8),
            Wrap(spacing: 8, runSpacing: 8, children: [
              OutlinedButton.icon(
                onPressed: () => LanRelay.instance.runOnce(),
                icon: const Icon(Icons.cloud_sync_outlined),
                label: Text(Loc.t('Send to cloud now', 'ابھی کلاؤڈ پر بھیجیں')),
              ),
              if (admin)
                OutlinedButton.icon(
                  onPressed: _busy
                      ? null
                      : () async {
                          if (!await _confirm(Loc.t('New password?', 'نیا پاس ورڈ؟'),
                              Loc.t('All counters must be connected again with the new password.', 'سب کاؤنٹر نئے پاس ورڈ سے دوبارہ جوڑنے ہوں گے۔'))) {
                            return;
                          }
                          await LanConfig.regenerateKey();
                          setState(() {});
                        },
                  icon: const Icon(Icons.key),
                  label: Text(Loc.t('New password', 'نیا پاس ورڈ')),
                ),
            ]),
          ]),
        ],
        if (mode == 'client')
          _card(p, [
            Row(children: [
              Icon(Icons.point_of_sale, color: p.flatTealFg),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  Loc.t('Counter — syncing with ${LanConfig.serverShop.isEmpty ? LanConfig.savedHost : LanConfig.serverShop}',
                      'کاؤنٹر — ${LanConfig.serverShop.isEmpty ? LanConfig.savedHost : LanConfig.serverShop} سے سنک'),
                  style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
                ),
              ),
            ]),
            const SizedBox(height: 4),
            Text('${LanConfig.savedHost}:${LanConfig.port}', style: TextStyle(color: p.textMuted)),
          ]),
        if (!admin)
          Text(Loc.t('Only Admin can change WiFi server settings.', 'WiFi سرور کی سیٹنگ صرف ایڈمن بدل سکتا ہے۔'),
              style: TextStyle(color: p.textMuted))
        else ...[
          if (mode != 'server' && canServe)
            _card(p, [
              Text(Loc.t('Main PC (server)', 'مین PC (سرور)'), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
              const SizedBox(height: 4),
              Text(Loc.t('Do this on the ONE PC that stays on all day (usually the owner / main counter PC).',
                  'یہ صرف اس ایک PC پر کریں جو سارا دن آن رہتا ہے (عموماً مالک / مین کاؤنٹر کا PC)۔'),
                  style: TextStyle(color: p.textMuted, fontSize: 12.5)),
              const SizedBox(height: 10),
              FilledButton.icon(
                onPressed: _busy ? null : _makeServer,
                icon: const Icon(Icons.dns_rounded),
                label: Text(Loc.t('Make this PC the main server', 'یہ PC مین سرور بنائیں')),
              ),
            ]),
          if (mode != 'server')
            _card(p, [
              Text(mode == 'client' ? Loc.t('Change server', 'سرور بدلیں') : Loc.t('Counter: connect to main PC', 'کاؤنٹر: مین PC سے جوڑیں'),
                  style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: _busy ? null : _find,
                icon: const Icon(Icons.wifi_find),
                label: Text(Loc.t('Find server on this WiFi', 'اس WiFi پر سرور ڈھونڈیں')),
              ),
              if (_found != null && _found!.isNotEmpty)
                for (final s in _found!)
                  ListTile(
                    dense: true,
                    leading: const Icon(Icons.dns_outlined),
                    title: Text(s.shop.isEmpty ? s.ip : s.shop),
                    subtitle: Text('${s.ip}:${s.port}'),
                    onTap: () => setState(() {
                      _host.text = s.ip;
                      _port.text = '${s.port}';
                    }),
                  ),
              const SizedBox(height: 10),
              TextField(
                controller: _host,
                keyboardType: TextInputType.url,
                decoration: InputDecoration(labelText: Loc.t('Server IP (e.g. 192.168.1.10)', 'سرور IP (مثلاً 192.168.1.10)'), border: const OutlineInputBorder()),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _key,
                textCapitalization: TextCapitalization.characters,
                decoration: InputDecoration(labelText: Loc.t('Server password', 'سرور پاس ورڈ'), border: const OutlineInputBorder()),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _port,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Port', border: OutlineInputBorder(), isDense: true),
              ),
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed: _busy ? null : _connect,
                icon: const Icon(Icons.link),
                label: Text(Loc.t('Connect', 'جوڑیں')),
              ),
            ]),
          if (mode != 'off')
            TextButton.icon(
              onPressed: _busy ? null : _off,
              icon: Icon(Icons.cloud_outlined, color: p.red),
              label: Text(Loc.t('Turn off WiFi sync (use cloud directly)', 'WiFi سنک بند (سیدھا کلاؤڈ)'), style: TextStyle(color: p.red)),
            ),
        ],
        if (_busy) const Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator())),
      ]),
    );
  }
}
