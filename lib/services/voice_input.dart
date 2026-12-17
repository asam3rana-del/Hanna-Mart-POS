import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:speech_to_text/speech_recognition_error.dart';
import 'package:speech_to_text/speech_recognition_result.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:speech_to_text/speech_to_text.dart';

import '../db/product_repository.dart';

import '../theme/theme_manager.dart';
import 'error_log.dart';
import '../utils/loc.dart';
import '../utils/voice_parse.dart';

/// AWAZ SE ITEM (Dec 2026): Sale / Purchase / Products ke search mein mic. Phone ki apni awaz-pehchaan
/// (Android: Google; iPhone: Apple) — `speech_to_text`. Pehle sirf Android / iPhone; PC par mic button nahi dikhta.
///
/// * Dukaan ke zyada tar naam Urdu likhai mein => Urdu (ur_PK) mein suno; warna English (Pakistan / India) — Roman
///   naam ("cheeni", "rice") sab se achhe milte hain.
/// * Internet aam taur par chahiye; phone mein language offline download ho to bina internet bhi.
/// * Koi ghalti app nahi rokti — mic na chale to paigham, baqi sab wese hi.
class VoiceInput {
  VoiceInput._();

  static final SpeechToText _stt = SpeechToText();
  static bool _inited = false;
  static bool _available = false;
  static String? _enLocale, _urLocale;

  static bool get supported => !kIsWeb && (Platform.isAndroid || Platform.isIOS);

  static Future<bool> _init() async {
    if (!_inited) {
      _inited = true;
      try {
        _available = await _stt.initialize(onError: (_) {}, onStatus: (_) {});
      } catch (e) {
        ErrorLog.note('voice init', e);
        _available = false;
      }
    }
    if (_available) await _loadLocales();
    return _available;
  }

  /// Har dafa naye siray se: dukandar ne phone ki settings mein Urdu abhi add ki ho to bhi foran mile.
  /// Kai Android phone poori list nahi batate — tab bhi Urdu / English dono ke button (ur-PK / phone ki apni).
  static Future<void> _loadLocales() async {
    try {
      {
        final ids = (await _stt.locales()).map((l) => l.localeId).toList();
        String? pick(List<String> prefs) {
          for (final p in prefs) {
            for (final id in ids) {
              if (id.replaceAll('-', '_').toLowerCase() == p.toLowerCase()) return id;
            }
          }
          return null;
        }

        _enLocale = pick(['en_PK', 'en_IN', 'en_GB', 'en_US']) ?? 'en-US';
        _urLocale = pick(['ur_PK', 'ur_IN']) ?? 'ur-PK';
      }
    } catch (e) {
      ErrorLog.note('voice locales', e);
      _enLocale ??= 'en-US';
      _urLocale ??= 'ur-PK';
    }
  }

  /// Zuban ki pasand (sheet ke button se): 'ur' / 'en'; khali = khud (dukaan ke naam dekh kar).
  static const keyLang = 'voice_lang';

  /// Sheet khol kar suno. Phone ke sab andaaze wapas (behtar pehle) — cancel / na samjha => khali list.
  static Future<List<String>> listen(BuildContext context, {bool urdu = false}) async {
    if (!supported) return const [];
    final ok = await _init();
    if (!context.mounted) return const [];
    if (!ok) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(Loc.t('Voice is not available on this phone (allow the microphone / install Google app).',
              'اس فون پر آواز دستیاب نہیں (مائیک کی اجازت دیں / گوگل ایپ انسٹال کریں)۔'))));
      return const [];
    }
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString(keyLang) ?? '';
    final useUrdu = saved.isEmpty ? urdu : saved == 'ur';
    if (!context.mounted) return const [];
    final heard = await showModalBottomSheet<List<String>>(
      context: context,
      showDragHandle: true,
      builder: (_) => _ListenSheet(
        stt: _stt,
        enLocale: _enLocale,
        urLocale: _urLocale,
        startUrdu: useUrdu && _urLocale != null,
        onLangChanged: (ur) => prefs.setString(keyLang, ur ? 'ur' : 'en'),
      ),
    );
    return heard ?? const [];
  }

  /// Search ke dabbe mein lagne wala chhota mic (PC par null). [onHeard] ko phone ke sab andaaze milte hain.
  /// [urdu]: dabane par poocha jata hai (har rebuild par nahi) — dukaan ke naam Urdu likhai mein hon to true.
  static Widget? button(BuildContext context, void Function(List<String> heard) onHeard, {bool Function()? urdu}) {
    if (!supported) return null;
    return IconButton(
      tooltip: Loc.t('Speak item name', 'آئٹم کا نام بولیں'),
      icon: const Icon(Icons.mic_none_rounded),
      onPressed: () async {
        final heard = await listen(context, urdu: urdu?.call() ?? false);
        if (heard.isNotEmpty) onHeard(heard);
      },
    );
  }

  static List<(String, String)>? _namesCache;
  static DateTime? _namesAt;

  /// Products ke (naam, search tag) — aam search dabbon mein bola hua naam asli product naam par "jama" ho.
  static Future<List<(String, String)>> _productNames() async {
    final at = _namesAt;
    final cached = _namesCache;
    if (cached != null && at != null && DateTime.now().difference(at).inSeconds <= 60) return cached;
    final all = await ProductRepository.instance.listAll();
    final names = [for (final p in all) (p.name, p.searchTag)];
    _namesCache = names;
    _namesAt = DateTime.now();
    return names;
  }

  /// Aam search dabba (Stock, Label, Rates, Dashboard…): sab andaaze product naamon se milao; saaf mile to asli
  /// product ka naam search mein (ghalat suna hua lafz nahi), warna bola hua naam (miqdaar / "kilo" nikal kar).
  /// [focus] = autocomplete ki list khul jaye. PC par null.
  static Widget? searchMic(BuildContext context, TextEditingController ctrl,
      {ValueChanged<String>? onChanged, FocusNode? focus}) {
    return button(context, (heard) async {
      var q = voiceSearchText(heard.first);
      try {
        final names = await _productNames();
        final (ranked, query, _) = rankHeard<(String, String)>(heard, names, (n) => n.$1, extra: (n) => n.$2);
        if (ranked.isNotEmpty && voiceScore(query, ranked.first.$1, ranked.first.$2) >= 0.85) q = ranked.first.$1;
      } catch (e, st) {
        ErrorLog.note('voice search names', e, st); // products na mil sakein to bola hua naam hi
      }
      if (!context.mounted) return; // screen band ho chuki
      ctrl.value = TextEditingValue(text: q, selection: TextSelection.collapsed(offset: q.length));
      onChanged?.call(q);
      focus?.requestFocus();
    });
  }

  /// Barcode aur mic dono ek saath (jo jo is phone par ho).
  static Widget? withScan(Widget? scan, Widget? mic) {
    if (scan == null) return mic;
    if (mic == null) return scan;
    return Row(mainAxisSize: MainAxisSize.min, children: [mic, scan]);
  }

  /// Kai milte julte items => ek tap se chunao. Sirf ek / saaf pehla => seedha wahi (sheet nahi).
  static Future<T?> pickMatch<T>(BuildContext context, String query, List<T> ranked, String Function(T) name) async {
    if (ranked.isEmpty) return null;
    if (voiceIsConfident(query, ranked.map(name).toList())) return ranked.first;
    return showModalBottomSheet<T>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: Text('"$query" — ${Loc.t('which one?', 'کون سا؟')}',
                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
          ),
          for (final r in ranked)
            ListTile(
              leading: const Icon(Icons.inventory_2_outlined),
              title: Text(name(r)),
              onTap: () => Navigator.pop(ctx, r),
            ),
          const SizedBox(height: 8),
        ]),
      ),
    );
  }
}

class _ListenSheet extends StatefulWidget {
  final SpeechToText stt;
  final String? enLocale, urLocale;
  final bool startUrdu;
  final ValueChanged<bool> onLangChanged;
  const _ListenSheet({
    required this.stt,
    required this.enLocale,
    required this.urLocale,
    required this.startUrdu,
    required this.onLangChanged,
  });

  @override
  State<_ListenSheet> createState() => _ListenSheetState();
}

class _ListenSheetState extends State<_ListenSheet> {
  String _words = '';
  List<String> _all = const [];
  bool _listening = false;
  String? _error;
  bool _closed = false;
  late bool _urdu = widget.startUrdu;

  String? get _locale => _urdu ? (widget.urLocale ?? widget.enLocale) : (widget.enLocale ?? widget.urLocale);

  @override
  void initState() {
    super.initState();
    widget.stt.errorListener = _onError;
    _start();
  }

  Future<void> _start() async {
    setState(() {
      _words = '';
      _all = const [];
      _error = null;
      _listening = true;
    });
    try {
      if (widget.stt.isListening) await widget.stt.cancel();
      await widget.stt.listen(
        onResult: _onResult,
        localeId: _locale,
        listenFor: const Duration(seconds: 10),
        pauseFor: const Duration(seconds: 3),
      );
    } catch (e) {
      _onError(SpeechRecognitionError('$e', true));
    }
  }

  Future<void> _switchLang(bool urdu) async {
    if (urdu == _urdu) return;
    setState(() => _urdu = urdu);
    widget.onLangChanged(urdu);
    await _start();
  }

  void _onResult(SpeechRecognitionResult r) {
    if (!mounted || _closed) return;
    // Phone ke sab andaaze (pehla sab se pakka) — product list se milan mein sab kaam aate hain.
    final all = <String>[];
    for (final a in [r.recognizedWords, ...r.alternates.map((x) => x.recognizedWords)]) {
      final t = a.trim();
      if (t.isNotEmpty && !all.contains(t)) all.add(t);
    }
    setState(() {
      _words = r.recognizedWords;
      _all = all;
    });
    if (r.finalResult) {
      _listening = false;
      if (all.isNotEmpty) {
        _closed = true;
        Navigator.of(context).pop(all);
      } else {
        setState(() => _error = Loc.t('Did not catch that — tap the mic and speak again.', 'سمجھ نہیں آیا — مائیک دبا کر دوبارہ بولیں۔'));
      }
    }
  }

  void _onError(SpeechRecognitionError e) {
    if (!mounted || _closed) return;
    setState(() {
      _listening = false;
      _error = e.errorMsg.contains('no_match') || e.errorMsg.contains('speech_timeout')
          ? Loc.t('Did not catch that — tap the mic and speak again.', 'سمجھ نہیں آیا — مائیک دبا کر دوبارہ بولیں۔')
          : e.errorMsg.contains('network')
              ? Loc.t('Voice service could not connect — check internet and tap the mic again (or try the other language).',
                  'آواز کی سروس نہیں جڑی — انٹرنیٹ چیک کر کے دوبارہ مائیک دبائیں (یا دوسری زبان آزمائیں)۔')
              : e.errorMsg.contains('language')
                  ? Loc.t('This language is not available on the phone — try the other one.',
                      'یہ زبان فون پر دستیاب نہیں — دوسری آزمائیں۔')
                  : Loc.t('Microphone problem: ${e.errorMsg}', 'مائیک کا مسئلہ: ${e.errorMsg}');
    });
  }

  @override
  void dispose() {
    _closed = true;
    widget.stt.cancel().catchError((Object e, StackTrace st) => ErrorLog.note('voice cancel', e, st));
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = ThemeManager.palette;
    final both = widget.urLocale != null && widget.enLocale != null;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          // Zuban: Urdu mein bolein to Urdu, English naam (Surf, Lipton) ke liye English — pasand yaad rehti hai.
          if (both)
            Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: SegmentedButton<bool>(
                segments: const [
                  ButtonSegment(value: true, label: Text('اردو')),
                  ButtonSegment(value: false, label: Text('English')),
                ],
                selected: {_urdu},
                showSelectedIcon: false,
                onSelectionChanged: (v) => _switchLang(v.first),
              ),
            ),
          GestureDetector(
            onTap: _listening ? null : _start,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 300),
              width: _listening ? 92 : 78,
              height: _listening ? 92 : 78,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: _listening ? p.accent : p.accentSoft,
              ),
              child: Icon(_listening ? Icons.mic_rounded : Icons.mic_none_rounded,
                  size: 40, color: _listening ? p.onAccent : p.navyInk),
            ),
          ),
          const SizedBox(height: 16),
          Text(
            _error ??
                (_words.isEmpty
                    ? (_urdu
                        ? 'آئٹم بولیں، مثلاً "چینی دو کلو"'
                        : Loc.t('Speak the item, e.g. "sugar 2 kilo"', 'آئٹم بولیں، مثلاً "sugar 2 kilo"'))
                    : _words),
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: _words.isEmpty || _error != null ? 15 : 20,
              fontWeight: _words.isEmpty ? FontWeight.normal : FontWeight.bold,
              color: _error != null ? p.red : p.textDark,
            ),
          ),
          if (!_listening && _error == null && _all.isNotEmpty) ...[
            const SizedBox(height: 12),
            FilledButton(onPressed: () => Navigator.pop(context, _all), child: Text(Loc.t('Use', 'استعمال کریں'))),
          ],
        ]),
      ),
    );
  }
}
