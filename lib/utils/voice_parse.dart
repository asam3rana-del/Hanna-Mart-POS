import 'dart:math' as math;

/// AWAZ SE ITEM (Dec 2026) — PURE hissa (test ho sakta hai; mic / plugin alag: services/voice_input.dart).
///
/// "cheeni do kilo" / "2 kg sugar" / "rice paanch" / "چینی دو کلو" => item = "cheeni", qty = 2.
/// Miqdaar ke lafz (Roman Urdu, English, Urdu) aur hindse pehchante hain; unit ke lafz (kilo, gram, packet…)
/// nikal dete hain; "dozen / darjan" => x12. Baqi lafz = item ka naam.
class VoiceItem {
  final String query;
  final double? qty;
  const VoiceItem(this.query, this.qty);
}

const Map<String, double> _numberWords = {
  // Roman Urdu
  'ek': 1, 'aik': 1, 'do': 2, 'teen': 3, 'char': 4, 'chaar': 4, 'chār': 4, 'panch': 5, 'paanch': 5,
  'panj': 5, 'chhe': 6, 'chhay': 6, 'saat': 7, 'sat': 7, 'aath': 8, 'ath': 8, 'nau': 9,
  'no': 9, 'das': 10, 'dus': 10, 'gyarah': 11, 'barah': 12, 'baara': 12, 'bees': 20, 'pachas': 50,
  'aadha': 0.5, 'adha': 0.5, 'aadhi': 0.5, 'adhi': 0.5, 'pao': 0.25, 'paav': 0.25, 'pau': 0.25,
  'derh': 1.5, 'dedh': 1.5, 'dhai': 2.5, 'dhaai': 2.5, 'adhai': 2.5,
  // English
  'one': 1, 'two': 2, 'three': 3, 'four': 4, 'five': 5, 'six': 6, 'seven': 7, 'eight': 8, 'nine': 9,
  'ten': 10, 'eleven': 11, 'twelve': 12, 'fifteen': 15, 'twenty': 20, 'half': 0.5, 'quarter': 0.25,
  // Urdu
  'ایک': 1, 'دو': 2, 'تین': 3, 'چار': 4, 'پانچ': 5, 'چھ': 6, 'سات': 7, 'آٹھ': 8, 'نو': 9, 'دس': 10,
  'بارہ': 12, 'بیس': 20, 'آدھا': 0.5, 'آدھی': 0.5, 'پاؤ': 0.25, 'ڈیڑھ': 1.5, 'ڈھائی': 2.5,
};

const Set<String> _unitWords = {
  'kilo', 'kg', 'kgs', 'kilogram', 'kilograms', 'gram', 'grams', 'gm', 'g', 'litre', 'liter', 'litres', 'liters',
  'ltr', 'l', 'packet', 'packets', 'pack', 'packs', 'pc', 'pcs', 'piece', 'pieces', 'peti', 'carton', 'box',
  'bottle', 'bottles', 'bag', 'bags', 'bori', 'tin', 'dabba', 'adad', 'number', 'wala', 'wali', 'wale',
  'کلو', 'گرام', 'لیٹر', 'پیکٹ', 'ڈبہ', 'بوری', 'عدد', 'بوتل', 'پیٹی', 'والا', 'والی',
};

const Set<String> _dozenWords = {'dozen', 'darjan', 'darjen', 'درجن'};

/// Bolne mein aane wale bekaar lafz ("add karo", "please", "aur").
const Set<String> _fillerWords = {
  'add', 'karo', 'kar', 'please', 'plz', 'aur', 'and', 'de', 'dein', 'dena', 'chahiye', 'chaiye',
  'شامل', 'کرو', 'کریں', 'اور', 'دیں', 'چاہیے', 'دے', 'کر',
};

VoiceItem parseVoiceItem(String spoken) {
  final words = spoken
      .toLowerCase()
      .replaceAll(RegExp(r'[,.!?،۔]'), ' ')
      .split(RegExp(r'\s+'))
      .where((w) => w.isNotEmpty)
      .toList();
  double? qty;
  var dozen = false;
  final rest = <String>[];
  String prev = '';
  for (var k = 0; k < words.length; k++) {
    final w = words[k];
    final before = prev;
    prev = w;
    final next = k + 1 < words.length ? words[k + 1] : '';
    // "daal do" = hukm (daal / dal sirf tab hata'o jab baad mein "do" ho — warna "daal" item hai).
    if (const {'dal', 'daal', 'ڈال'}.contains(w) && (next == 'do' || next == 'دو')) continue;
    // "de do" / "kar do" / "dal do" = hukm, miqdaar nahi.
    if ((w == 'do' || w == 'دو') && const {'de', 'kar', 'dal', 'daal', 'دے', 'کر', 'ڈال'}.contains(before)) continue;
    final digits = double.tryParse(_toWesternDigits(w));
    if (digits != null && digits.isFinite && digits > 0 && qty == null) {
      qty = digits;
      continue;
    }
    // "2kg" / "5kilo"
    final m = RegExp(r'^(\d+(?:\.\d+)?)([a-z]+)$').firstMatch(_toWesternDigits(w));
    if (m != null && qty == null && _unitWords.contains(m.group(2))) {
      qty = double.parse(m.group(1)!);
      continue;
    }
    if (_numberWords.containsKey(w) && qty == null) {
      qty = _numberWords[w];
      continue;
    }
    if (_dozenWords.contains(w)) {
      dozen = true;
      continue;
    }
    if (_unitWords.contains(w) || _fillerWords.contains(w)) continue;
    rest.add(w);
  }
  if (dozen) qty = (qty ?? 1) * 12;
  return VoiceItem(rest.join(' '), qty);
}

/// Search ke liye: "cheeni do kilo" => "cheeni" (sirf naam). Kuch na bache to poori baat.
String voiceSearchText(String spoken) {
  final q = parseVoiceItem(spoken).query.trim();
  return q.isEmpty ? spoken.trim() : q;
}

String _toWesternDigits(String s) {
  const eastern = '۰۱۲۳۴۵۶۷۸۹';
  const arabic = '٠١٢٣٤٥٦٧٨٩';
  final b = StringBuffer();
  for (final ch in s.split('')) {
    final i = eastern.indexOf(ch);
    final j = arabic.indexOf(ch);
    b.write(i >= 0 ? '$i' : (j >= 0 ? '$j' : ch));
  }
  return b.toString();
}

/// Roman Urdu ki mukhtalif spelling ek jaisi: "cheeni" = "chini", "doodh" = "dudh", "aata" = "ata".
String normalizeForVoice(String s) => s
    .toLowerCase()
    .replaceAll(RegExp(r'[^a-z0-9؀-ۿ ]'), ' ')
    .replaceAll('ee', 'i')
    .replaceAll('oo', 'u')
    .replaceAll('aa', 'a')
    .replaceAll('ph', 'f')
    .replaceAll('kh', 'k')
    .replaceAll('gh', 'g')
    .replaceAll('w', 'v')
    .replaceAllMapped(RegExp(r'(.)\1+'), (m) => m.group(1)!) // "cheeni" => "cheni" (replaceAll mein \$1 nahi chalta)
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();

int _lev(String a, String b) {
  if (a == b) return 0;
  if (a.isEmpty) return b.length;
  if (b.isEmpty) return a.length;
  var prev = List<int>.generate(b.length + 1, (i) => i);
  for (var i = 1; i <= a.length; i++) {
    final cur = List<int>.filled(b.length + 1, 0)..[0] = i;
    for (var j = 1; j <= b.length; j++) {
      final cost = a[i - 1] == b[j - 1] ? 0 : 1;
      cur[j] = math.min(math.min(cur[j - 1] + 1, prev[j] + 1), prev[j - 1] + cost);
    }
    prev = cur;
  }
  return prev[b.length];
}

double _sim(String a, String b) {
  if (a.isEmpty || b.isEmpty) return 0;
  return 1 - _lev(a, b) / math.max(a.length, b.length);
}

/// 0..1: boli hui baat [query] product ke naam (+ search tag) se kitni milti hai.
/// * Seedha milan (Roman ya Urdu likhai dono taraf ek jaisi ho).
/// * Urdu likhai => Roman ("چینی" => "chini") phir milan — Urdu mein suna, naam Roman mein likha ho tab bhi.
/// * Hurf-e-sahih ka dhaancha ("chini" => "chn") — awaz-pehchaan ne vowel bigaar diye hon tab bhi; thora kam wazan.
double voiceScore(String query, String name, [String extra = '']) {
  final direct = _directScore(query, name, extra);
  final rq = romanizeUrdu(query), rn = romanizeUrdu(name), rx = romanizeUrdu(extra);
  final roman = (rq != query || rn != name || rx != extra) ? _directScore(rq, rn, rx) : 0.0;
  final skel = _skeletonScore(rq, rn, rx) * 0.85;
  return math.max(direct, math.max(roman, skel));
}

/// "chini" => "chn", "doodh" => "ddh": pehla hurf rakh kar vowel (a e i o u y) nikal do; q = k.
String voiceSkeleton(String word) {
  final w = normalizeForVoice(word).replaceAll(' ', '').replaceAll('q', 'k');
  if (w.isEmpty) return '';
  return w[0] + w.substring(1).replaceAll(RegExp('[aeiouy]'), '');
}

double _skeletonScore(String query, String name, String extra) {
  final qWords = normalizeForVoice(query).split(' ').where((w) => w.isNotEmpty).toList();
  final nWords = normalizeForVoice('$name $extra').split(' ').where((w) => w.isNotEmpty).toList();
  if (qWords.isEmpty || nWords.isEmpty) return 0;
  var total = 0.0;
  for (final w in qWords) {
    final a = voiceSkeleton(w);
    if (a.length < 2) return 0; // "do", "ek" jaise chhote lafz se dhaancha bekaar (ghalat milan)
    var best = 0.0;
    for (final x in nWords) {
      final b = voiceSkeleton(x);
      if (b.length < 2) continue;
      final s = _sim(a, b);
      if (s > best) best = s;
    }
    total += best;
  }
  return total / qWords.length;
}

/// Urdu likhai => andaazan Roman (awaz-pehchaan Urdu mein ho aur product ke naam Roman mein). Baqi likhai wese hi.
String romanizeUrdu(String s) {
  if (!RegExp(r'[\u0600-\u06FF]').hasMatch(s)) return s;
  const m = {
    'ا': 'a', 'آ': 'a', 'أ': 'a', 'ب': 'b', 'پ': 'p', 'ت': 't', 'ٹ': 't', 'ث': 's', 'ج': 'j', 'چ': 'ch',
    'ح': 'h', 'خ': 'kh', 'د': 'd', 'ڈ': 'd', 'ذ': 'z', 'ر': 'r', 'ڑ': 'r', 'ز': 'z', 'ژ': 'zh', 'س': 's',
    'ش': 'sh', 'ص': 's', 'ض': 'z', 'ط': 't', 'ظ': 'z', 'ع': 'a', 'غ': 'gh', 'ف': 'f', 'ق': 'k', 'ک': 'k',
    'ك': 'k', 'گ': 'g', 'ل': 'l', 'م': 'm', 'ن': 'n', 'ں': 'n', 'و': 'o', 'ہ': 'h', 'ھ': 'h', 'ۃ': 'h',
    'ة': 'h', 'ء': '', 'ی': 'i', 'ي': 'i', 'ى': 'i', 'ے': 'e', 'ۓ': 'e', 'ئ': 'i', 'ؤ': 'o',
  };
  final b = StringBuffer();
  for (final ch in s.split('')) {
    if (m.containsKey(ch)) {
      b.write(m[ch]);
    } else if (RegExp(r'[\u064B-\u065F\u0670]').hasMatch(ch)) {
      // zer / zabar / pesh wagera — chhor do
    } else {
      b.write(ch);
    }
  }
  return b.toString();
}

double _directScore(String query, String name, [String extra = '']) {
  final q = normalizeForVoice(query);
  final n = normalizeForVoice('$name $extra');
  if (q.isEmpty || n.isEmpty) return 0;
  final nameOnly = normalizeForVoice(name);
  if (nameOnly == q) return 1;
  if (n.contains(q)) return nameOnly.startsWith(q) ? 0.97 : 0.93;
  final qWords = q.split(' ');
  final nWords = n.split(' ');
  var total = 0.0, strongest = 0.0;
  for (final w in qWords) {
    var best = 0.0;
    for (final x in nWords) {
      final s = x.startsWith(w) && w.length >= 3 ? 0.95 : _sim(w, x);
      if (s > best) best = s;
    }
    total += best;
    if (best > strongest) strongest = best;
  }
  final perWord = total / qWords.length;
  final whole = _sim(q, nameOnly);
  // "olpers milk": ek lafz naam se poora mila, doosra nahi => phir bhi list mein (chunne ke liye).
  final oneStrong = strongest >= 0.9 ? strongest * 0.8 : 0.0;
  return math.max(math.max(perWord * 0.92, whole), oneStrong);
}

/// Phone ke kai andaaze ([heard], behtar pehle) — har item ka sab se achha milan; miqdaar pehle andaaze se jis mein ho.
/// Natija: (items behtar pehle, jis andaaze se pehla item mila wo item-naam [query], miqdaar).
(List<T>, String, double?) rankHeard<T>(List<String> heard, Iterable<T> items, String Function(T) name,
    {String Function(T)? extra, double minScore = 0.62, int top = 5}) {
  final parsed = [for (final h in heard) parseVoiceItem(h)];
  final queries = [for (var i = 0; i < heard.length; i++) parsed[i].query.isEmpty ? heard[i].trim() : parsed[i].query];
  double? qty;
  for (final p in parsed) {
    if (p.qty != null) {
      qty = p.qty;
      break;
    }
  }
  final scored = <(T, double, String)>[];
  for (final it in items) {
    var best = 0.0;
    var bestQ = queries.isEmpty ? '' : queries.first;
    for (var i = 0; i < queries.length; i++) {
      // pehla andaaza zara behtar maana jaye (phone ka sab se pakka)
      final s = voiceScore(queries[i], name(it), extra?.call(it) ?? '') * (i == 0 ? 1.0 : 0.97);
      if (s > best) {
        best = s;
        bestQ = queries[i];
      }
    }
    if (best >= minScore) scored.add((it, best, bestQ));
  }
  scored.sort((a, b) => b.$2.compareTo(a.$2));
  final list = [for (final e in scored.take(top)) e.$1];
  final q = scored.isEmpty ? (queries.isEmpty ? '' : queries.first) : scored.first.$3;
  return (list, q, qty);
}

/// Sab se qareeb items (behtar pehle), [minScore] se kam wale bahar. [top] tak.
List<T> rankByVoice<T>(String query, Iterable<T> items, String Function(T) name,
    {String Function(T)? extra, double minScore = 0.62, int top = 5}) {
  final scored = <(T, double)>[];
  for (final it in items) {
    final s = voiceScore(query, name(it), extra?.call(it) ?? '');
    if (s >= minScore) scored.add((it, s));
  }
  scored.sort((a, b) => b.$2.compareTo(a.$2));
  return [for (final e in scored.take(top)) e.$1];
}

/// Pehla nateeja itna saaf hai ke seedha chun lein (doosra kaafi peeche)? Warna list dikhao.
bool voiceIsConfident(String query, List<String> rankedNames) {
  if (rankedNames.isEmpty) return false;
  final s1 = voiceScore(query, rankedNames.first);
  if (s1 >= 1) return true; // naam hoo-ba-hoo
  if (rankedNames.length == 1) return s1 >= 0.9; // sirf ek hi milta julta — phir bhi pakka ho tab
  if (s1 < 0.9) return false;
  return s1 - voiceScore(query, rankedNames[1]) >= 0.08;
}

/// Dukaan ke zyada tar naam Urdu likhai mein hon to awaz bhi Urdu mein suno.
bool mostlyUrduNames(Iterable<String> names) {
  var urdu = 0, all = 0;
  for (final n in names) {
    if (n.trim().isEmpty) continue;
    all++;
    if (RegExp(r'[؀-ۿ]').hasMatch(n)) urdu++;
  }
  return all > 0 && urdu * 2 > all;
}
