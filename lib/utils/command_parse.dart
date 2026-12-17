import 'dart:math' as math;

import '../models/product.dart';
import 'rate_mode.dart';
import 'voice_parse.dart';

/// HANNA AI (offline, Dec 2026) — PURE hissa: bola / likha hukam => kya karna hai.
///
/// Internet ya API ke baghair, dukaan ke apne items / customers / suppliers ke naam se milata hai:
///  * "Qasir ko 2 kilo pan pattay aur 1 kilo cheeni shopkeeper rate"  => sale bill (save nahi, sirf tayyar)
///  * "Haji Adnan se 8 kilo pan pattay 3535"                         => purchase (8 kg @ 3535)
///  * "aaj ki sale" / "kal ki sale" / "is mahine ki sale"            => sale ka hisaab
///  * "udhaar" / "Qasir ka udhaar"                                   => baqaya
///  * "kam stock" / "cheeni ka stock" / "cheeni ka rate"             => stock / rate
/// Screen: screens/ai_assistant_screen.dart. Test: test/command_parse_test.dart.

enum CmdKind { sale, purchase, todaySale, yesterdaySale, monthSale, dues, partyDue, lowStock, stock, rate, help, unknown }

class CmdItem {
  final Product product;
  final double qty;

  /// Product ki ladder ki unit (null = item ki default unit).
  final String? unit;

  /// Bola gaya rate (chosen unit ke hisaab se); null = app khud bhare.
  final double? rate;

  /// Jo naam suna gaya (product se milane se pehle).
  final String heard;

  /// Naam ka milan pakka nahi — card par "check karein".
  final bool unsure;

  /// Jo unit bola gaya (kilo / quarter ...) — doosra item chunne par dobara milane ke liye.
  final String? spokenUnit;

  /// Pakka na ho to qareeb ke doosre items (card par chips — tap se badlo).
  final List<Product> alternatives;
  const CmdItem(this.product, this.qty, this.unit, this.rate, this.heard,
      {this.unsure = false, this.spokenUnit, this.alternatives = const []});

  /// Dukandar ne chip se doosra item chuna.
  CmdItem withProduct(Product p) =>
      CmdItem(p, qty, resolveUnit(p, spokenUnit), rate, heard, spokenUnit: spokenUnit);
}

class Command {
  final CmdKind kind;

  /// Customer / supplier — list ka asli naam agar mil gaya, warna jo suna (khali = walk-in).
  final String party;
  final bool partyKnown;
  final RateMode? rateMode;
  final List<CmdItem> items;

  /// Jo item naam list mein nahi mile.
  final List<String> missing;

  /// stock / rate sawal ka item.
  final Product? product;

  /// Party pakki na ho to qareeb ke naam (card par chips).
  final List<String> partyAlternatives;
  const Command(this.kind,
      {this.party = '',
      this.partyKnown = false,
      this.rateMode,
      this.items = const [],
      this.missing = const [],
      this.product,
      this.partyAlternatives = const []});

  Command withParty(String name) =>
      Command(kind, party: name, partyKnown: true, rateMode: rateMode, items: items, missing: missing, product: product);

  Command withItem(int index, Product p) => Command(kind,
      party: party,
      partyKnown: partyKnown,
      rateMode: rateMode,
      items: [for (var i = 0; i < items.length; i++) i == index ? items[i].withProduct(p) : items[i]],
      missing: missing,
      product: product,
      partyAlternatives: partyAlternatives);

  /// Kai andaazon mein se behtar chunne ke liye.
  int get score {
    if (kind == CmdKind.unknown) return 0;
    if (kind == CmdKind.sale || kind == CmdKind.purchase) {
      return 10 + items.length * 5 - missing.length * 4 + (partyKnown ? 3 : 0) - items.where((i) => i.unsure).length;
    }
    return 8 + (product != null || partyKnown ? 2 : 0);
  }
}

// ------------------------------------------------------------------ words

const _koWords = {'ko', 'kou', 'کو'};
const _seWords = {'se', 'say', 'sy', 'سے'};
const _andWords = {'aur', 'or', 'and', 'اور', ','};
const _saleWords = {'sale', 'sales', 'sell', 'bikri', 'bechi', 'becha', 'biki', 'bika', 'سیل', 'فروخت', 'بکری', 'بکا', 'بکی'};
const _yesterdayWords = {'kal', 'yesterday', 'کل'};
const _monthWords = {'mahine', 'mahina', 'mahinay', 'month', 'monthly', 'مہینے', 'مہینہ', 'ماہ'};
const _dueWords = {'udhaar', 'udhar', 'udhaarr', 'baqaya', 'baqiya', 'balance', 'khata', 'ادھار', 'بقایا', 'بیلنس', 'کھاتہ', 'کھاتا'};
const _stockWords = {'stock', 'stok', 'maal', 'سٹاک', 'اسٹاک', 'مال'};
const _lowWords = {'kam', 'khatam', 'low', 'short', 'کم', 'ختم'};
const _rateWords = {'rate', 'qeemat', 'keemat', 'price', 'ریٹ', 'قیمت'};
const _helpWords = {'help', 'madad', 'مدد', 'ہیلپ'};
const _purchaseWords = {'purchase', 'khareed', 'kharid', 'khareedi', 'liya', 'liye', 'aaya', 'aya', 'mangwaya', 'خریداری', 'خریدا', 'لیا', 'آیا'};
const _rupeeWords = {'rs', 'rupay', 'rupaye', 'rupee', 'rupees', 'rupe', 'روپے', 'روپیہ'};
const _glueWords = {'ka', 'ke', 'ki', 'ky', 'kay', 'wala', 'wali', 'wale', 'par', 'pe', 'per', 'pr', 'kitna', 'kitni', 'kitne', 'hai', 'he', 'ha', 'hain', 'batao', 'bata', 'dikhao', 'kya', 'kia', 'is', 'iss', 'ye', 'yeh', 'sab', 'list', 'کا', 'کے', 'کی', 'والا', 'والی', 'پر', 'کتنا', 'کتنی', 'ہے', 'ہیں', 'بتاؤ', 'دکھاؤ', 'کیا', 'اس', 'یہ', 'سب', 'لسٹ', 'bill', 'bana', 'banao', 'بل', 'بناؤ'};

/// Bolte hue aane wale fazool lafz — naam / item mein na milen ("sahi mein 2 kilo patte add karo").
const _fillerWords = {
  'sahi', 'sahih', 'mein', 'main', 'add', 'karo', 'kro', 'kardo', 'krdo', 'kar', 'kr', 'karna', 'krna', 'karein',
  'dena', 'dedo', 'de', 'daal', 'dal', 'dalo', 'daalo', 'likho', 'likh', 'bhai', 'bhaijan', 'yaar', 'yar',
  'please', 'plz', 'zara', 'ji', 'jee', 'acha', 'achha', 'bas', 'mujhe', 'humen', 'chahiye', 'chahye', 'chaiye',
  'میں', 'صحیح', 'کرو', 'کر', 'کریں', 'دے', 'دینا', 'ڈالو', 'ڈال', 'لکھو', 'بھائی', 'جی', 'ذرا', 'بس', 'مجھے',
  'چاہیے', 'ایڈ',
};
const _doAfter = {'de', 'kar', 'kr', 'karo', 'دے', 'کر'};

const Map<String, RateMode> _rateModeWords = {
  'shopkeeper': RateMode.shopkeeper, 'dukandar': RateMode.shopkeeper, 'dukaandar': RateMode.shopkeeper,
  'دکاندار': RateMode.shopkeeper, 'wholesale': RateMode.wholesale, 'thok': RateMode.wholesale,
  'تھوک': RateMode.wholesale, 'retail': RateMode.retail, 'parchoon': RateMode.retail, 'پرچون': RateMode.retail,
};

/// Unit ke lafz => ek hi "khandan" (kilo = kg = کلو).
const Map<String, String> _unitGroup = {
  'kilo': 'kg', 'kila': 'kg', 'killo': 'kg', 'killa': 'kg', 'keelo': 'kg', 'kelo': 'kg', 'kg': 'kg', 'kgs': 'kg', 'kilogram': 'kg', 'kilograms': 'kg', 'کلو': 'kg', 'کلوگرام': 'kg',
  'gram': 'g', 'grams': 'g', 'gm': 'g', 'gms': 'g', 'g': 'g', 'گرام': 'g',
  'litre': 'l', 'liter': 'l', 'litres': 'l', 'liters': 'l', 'ltr': 'l', 'لیٹر': 'l',
  'ml': 'ml',
  'pc': 'pcs', 'pcs': 'pcs', 'piece': 'pcs', 'pieces': 'pcs', 'adad': 'pcs', 'dana': 'pcs', 'عدد': 'pcs', 'دانہ': 'pcs',
  'packet': 'pkt', 'packets': 'pkt', 'pack': 'pkt', 'packs': 'pkt', 'pkt': 'pkt', 'پیکٹ': 'pkt',
  'carton': 'ctn', 'cartons': 'ctn', 'ctn': 'ctn', 'peti': 'ctn', 'پیٹی': 'ctn', 'کارٹن': 'ctn',
  'box': 'box', 'dabba': 'box', 'dibba': 'box', 'ڈبہ': 'box', 'ڈبا': 'box',
  'bori': 'bag', 'bag': 'bag', 'bags': 'bag', 'بوری': 'bag', 'thaila': 'bag',
  'bottle': 'btl', 'bottles': 'btl', 'botal': 'btl', 'بوتل': 'btl',
  'dozen': 'dz', 'darjan': 'dz', 'درجن': 'dz',
  'quarter': 'qtr', 'کوارٹر': 'qtr',
};

String _westernDigits(String s) {
  const urdu = '۰۱۲۳۴۵۶۷۸۹', arabic = '٠١٢٣٤٥٦٧٨٩';
  final b = StringBuffer();
  for (final ch in s.split('')) {
    final u = urdu.indexOf(ch), a = arabic.indexOf(ch);
    b.write(u >= 0 ? '$u' : (a >= 0 ? '$a' : ch));
  }
  return b.toString();
}

/// Awaz-pehchaan ki bigri hui shaklein => ek pehchani hui ("adda kila" = aadha kilo).
const _aliases = {
  'adda': 'aadha', 'ada': 'aadha', 'addha': 'aadha', 'adha': 'aadha', 'آدھا': 'aadha', 'ادھا': 'aadha',
  'آدھی': 'aadha', 'aadhi': 'aadha', 'paaw': 'pao', 'pav': 'pao', 'paao': 'pao', 'پاؤ': 'pao', 'پاو': 'pao',
};

/// "2kg" => "2 kg", "3,535" => "3535", Urdu hindse => 0-9, raqam ke nishan alag.
List<String> commandWords(String text) {
  var s = _westernDigits(text.toLowerCase());
  s = s.replaceAllMapped(RegExp(r'(\d),(\d{3})'), (m) => '${m[1]}${m[2]}');
  s = s.replaceAllMapped(RegExp(r'(\d)([a-z؀-ۿ]+)'), (m) => '${m[1]} ${m[2]}');
  s = s.replaceAll(RegExp(r'[،,]'), ' , ').replaceAll(RegExp(r'[.!?۔؟]'), ' ');
  return s.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).map((w) => _aliases[w] ?? w).toList();
}

double _simple(String a, String b) {
  if (a.isEmpty || b.isEmpty) return 0;
  var prev = List<int>.generate(b.length + 1, (i) => i);
  for (var i = 1; i <= a.length; i++) {
    final cur = List<int>.filled(b.length + 1, 0)..[0] = i;
    for (var j = 1; j <= b.length; j++) {
      cur[j] = math.min(math.min(cur[j - 1] + 1, prev[j] + 1), prev[j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1));
    }
    prev = cur;
  }
  return 1 - prev[b.length] / math.max(a.length, b.length);
}

String _skel(String w) => voiceSkeleton(romanizeUrdu(w));

/// "ko" sunai na diya ("Hafiz banshup supari aadha kilo"): shuru ke lafz kisi customer ke naam jaise hon to
/// utne lafz party. Pehla lafz naam ke pehle lafz jaisa; agle lafz naam ke baqi hisse jaise (dhaancha) —
/// "banshup" ~ "Pan Shop". Item ke taur par zyada milta ho to party nahi. Wapas: party ke lafzon ki ginti.
int leadingPartyWords(List<String> words, List<String> names, List<Product> products) {
  if (names.isEmpty || words.length < 2) return 0;
  final first = words.first;
  if (double.tryParse(first) != null || _unitGroup.containsKey(first)) return 0;
  final fs = _skel(first);
  List<String> parts(String n) => n.trim().split(RegExp(r'\s+'));
  final cands = names.where((n) {
    final nf = parts(n).first;
    return (fs.length >= 3 && fs == _skel(nf)) || voiceScore(first, nf) >= 0.9;
  }).toList();
  if (cands.isEmpty) return 0;
  var asItem = 0.0;
  for (final p in products) {
    asItem = math.max(asItem, voiceScore(first, p.name, p.searchTag));
  }
  if (asItem >= 0.9) return 0;
  var n = 1;
  while (n < words.length - 1) {
    final w = words[n];
    if (double.tryParse(w) != null || _unitGroup.containsKey(w) || _aliases.containsValue(w)) break;
    final spoken = words.sublist(1, n + 1).map(_skel).join();
    var ok = false;
    for (final c in cands) {
      final rest = parts(c).skip(1).map(_skel).join();
      if (rest.isEmpty || spoken.length < 2) continue;
      final cut = rest.length > spoken.length + 1 ? rest.substring(0, spoken.length + 1) : rest;
      if (_simple(spoken, cut) >= 0.6) {
        ok = true;
        break;
      }
    }
    if (!ok) break;
    n++;
  }
  return n;
}

bool _any(List<String> words, Set<String> set) => words.any(set.contains);

/// Sab se qareeb naam (score ke saath), na mile to null.
(T, double)? _best<T>(String query, Iterable<T> items, String Function(T) name, {String Function(T)? extra, double min = 0.62}) {
  if (query.trim().isEmpty) return null;
  (T, double)? best;
  for (final it in items) {
    final s = voiceScore(query, name(it), extra?.call(it) ?? '');
    if (s >= min && (best == null || s > best.$2)) best = (it, s);
  }
  return best;
}

/// Party (customer / supplier) ka milan: aam milan, ya pehle lafz ka dhaancha (awaz ne "Qasir Pan Shop" ko
/// "Kesar Panchal" suna — "ksr" == "ksr").
double partyScore(String spoken, String name) {
  var s = voiceScore(spoken, name);
  final a = spoken.trim().split(RegExp(r'\s+')), b = name.trim().split(RegExp(r'\s+'));
  if (a.isNotEmpty && b.isNotEmpty) {
    final x = voiceSkeleton(romanizeUrdu(a.first)), y = voiceSkeleton(romanizeUrdu(b.first));
    if (x.length >= 3 && x == y) s = s < 0.78 ? 0.78 : s;
    // Poore naam ka jura hua dhaancha: "hafiz banshup" ~ "Hafiz Pan Shop" (hfzbnshp ~ hfzpnshp).
    final ca = a.map(_skel).join(), cb = b.map(_skel).join();
    if (ca.length >= 4) {
      final j = _simple(ca, cb);
      if (j >= 0.75 && j > s) s = j;
    }
  }
  return s;
}

/// Sab se qareeb party + doosre andaaze (pakka na ho to chips ke liye).
(String?, List<String>) _matchParty(String spoken, List<String> names, [Map<String, String> learned = const {}]) {
  if (spoken.trim().isEmpty || names.isEmpty) return (null, const []);
  final taught = learned['p:${learnKey(spoken)}'];
  if (taught != null && names.contains(taught)) return (taught, const []);
  final scored = [for (final n in names) (n, partyScore(spoken, n))]..sort((a, b) => b.$2.compareTo(a.$2));
  final top = scored.first;
  final second = scored.length > 1 ? scored[1].$2 : 0.0;
  // Pakka: achha milan aur doosra naam bohat peeche.
  if (top.$2 >= 0.7 && (top.$2 >= 0.9 || top.$2 - second >= 0.08)) return (top.$1, const []);
  return (null, [for (final x in scored.take(3)) if (x.$2 >= 0.45) x.$1]);
}

/// Product ki ladder mein bola hua unit dhoondo (naam seedha, phir khandan se). Na mile => null.
String? resolveUnit(Product p, String? spoken) {
  if (spoken == null || spoken.isEmpty) return null;
  final ladder = p.unitLadder();
  for (final t in ladder) {
    if (t.unit.trim().toLowerCase() == spoken) return t.unit;
  }
  final g = _unitGroup[spoken];
  if (g == null) return null;
  for (final t in ladder) {
    if (_unitGroup[t.unit.trim().toLowerCase()] == g) return t.unit;
  }
  return null;
}

/// Ek item ka hissa: "2 kilo pan pattay 3535" => naam, qty, unit, rate.
/// Ek item ki awaz ka andaza: naam, miqdaar, bola hua unit / rate + milte julte items (behtar pehle).
class ItemGuess {
  final String query;
  final double? qtySaid;
  final String? spokenUnit;
  final double? rate;
  final List<(Product, double)> ranked;
  const ItemGuess(this.query, this.qtySaid, this.spokenUnit, this.rate, this.ranked);

  double get topScore => ranked.isEmpty ? 0 : ranked.first.$2;

  /// Pakka: seekha hua / bilkul saaf, ya doosra bohat peeche.
  bool get confident {
    if (ranked.isEmpty) return false;
    final second = ranked.length > 1 ? ranked[1].$2 : 0.0;
    return topScore >= 0.95 || (topScore >= 0.8 && topScore - second >= 0.1);
  }

  /// Chuna gaya item => bill ki line (unit ladder se; kilo bola aur item gram mein ho to miqdaar badli).
  CmdItem pick(Product p, {bool unsure = false, List<Product> alternatives = const []}) {
    var qty = qtySaid ?? 1;
    var r = rate;
    var chosen = resolveUnit(p, spokenUnit);
    if (spokenUnit == null && qtySaid != null && qtySaid! < 1) chosen = resolveUnit(p, 'kg');
    if (chosen == null && spokenUnit != null) {
      final g = _unitGroup[spokenUnit];
      if (g == 'kg' && resolveUnit(p, 'gram') != null) {
        chosen = resolveUnit(p, 'gram');
        qty = qty * 1000;
        if (r != null) r = r / 1000;
      } else if (g == 'g' && resolveUnit(p, 'kg') != null) {
        chosen = resolveUnit(p, 'kg');
        qty = qty / 1000;
        if (r != null) r = r * 1000;
      }
    }
    return CmdItem(p, qty, chosen, r, query,
        unsure: unsure, spokenUnit: spokenUnit, alternatives: alternatives);
  }
}

/// Seekhi hui yaadein ki chabi (heard => chuna gaya): "Kesar  Panchal" = "kesar panchal".
String learnKey(String heard) => normalizeForVoice(heard);

ItemGuess? _guessItem(List<String> words, List<Product> products, Set<String> knownUnits, Map<String, String> learned) {
  String? unit;
  double? rate;
  final rest = <String>[];
  var numbers = 0;
  for (var i = 0; i < words.length; i++) {
    final w = words[i];
    if (_rupeeWords.contains(w)) continue;
    if (_rateWords.contains(w) || _glueWords.contains(w)) continue;
    if (unit == null && (knownUnits.contains(w) || _unitGroup.containsKey(w)) && !_isNumberWord(w)) {
      unit = w;
      continue;
    }
    final n = double.tryParse(w);
    if (n != null) {
      numbers++;
      // Pehla hindsa miqdaar (parseVoiceItem lega), doosra rate.
      if (numbers >= 2) {
        rate = n;
        continue;
      }
    }
    rest.add(w);
  }
  final v = parseVoiceItem(rest.join(' '));
  final query = v.query.trim();
  if (query.isEmpty) return null;
  // Unit bola ho to wahi items aage jo us unit mein bikte hain ("2 kilo patte" => tissue ka dabba nahi).
  final g = unit == null ? null : _unitGroup[unit];
  bool fits(Product p) =>
      resolveUnit(p, unit) != null ||
      (g == 'kg' && resolveUnit(p, 'gram') != null) ||
      (g == 'g' && resolveUnit(p, 'kg') != null);
  final taught = learned['i:${learnKey(query)}'];
  final ranked = <(Product, double)>[];
  for (final p in products) {
    if (taught != null && p.barcode == taught) {
      ranked.add((p, 1.5)); // dukandar ne khud sikhaya
      continue;
    }
    var s = voiceScore(query, p.name, p.searchTag);
    if (s < 0.5) continue;
    if (unit != null) s += fits(p) ? 0.06 : -0.12;
    if (s >= 0.62) ranked.add((p, s));
  }
  ranked.sort((a, b) => b.$2.compareTo(a.$2));
  return ItemGuess(query, v.qty, unit, rate, ranked);
}

CmdItem? _parseItem(
    List<String> words, List<Product> products, Set<String> knownUnits, List<String> missing, Map<String, String> learned) {
  final g = _guessItem(words, products, knownUnits, learned);
  if (g == null) return null;
  if (g.ranked.isEmpty) {
    missing.add(g.query);
    return null;
  }
  final ok = g.confident;
  return g.pick(g.ranked.first.$1,
      unsure: !ok, alternatives: ok ? const [] : [for (final x in g.ranked.skip(1).take(3)) x.$1]);
}

Set<String> _knownUnits(List<Product> products) => <String>{
      for (final p in products)
        for (final t in p.unitLadder()) t.unit.trim().toLowerCase(),
    }..removeWhere((u) => u.isEmpty);

/// Fazool lafz / rate-mode nikal kar saaf lafz (qadam ba qadam ke liye).
List<String> _cleanWords(String text) {
  final all = commandWords(text);
  final out = <String>[];
  for (var i = 0; i < all.length; i++) {
    final w = all[i];
    if (_rateModeWords.containsKey(w) || _fillerWords.contains(w) || _koWords.contains(w)) continue;
    if (w == 'do' && i > 0 && _doAfter.contains(all[i - 1])) continue;
    out.add(w);
  }
  return out;
}

/// QADAM BA QADAM: sirf ek item bola ("supari aadha kilo") — phone ke sab andaazon mein se behtar.
ItemGuess? guessItemText(List<String> heard, List<Product> products, {Map<String, String> learned = const {}}) {
  final units = _knownUnits(products);
  ItemGuess? best;
  for (final h in heard) {
    final g = _guessItem(_cleanWords(h), products, units, learned);
    if (g == null) continue;
    if (best == null || g.topScore > best.topScore) best = g;
  }
  return best;
}

/// QADAM BA QADAM: customer ka naam bola — seekha hua pehle, phir qareeb ke (zyada se zyada [max]).
List<String> rankPartyNames(List<String> heard, List<String> names,
    {Map<String, String> learned = const {}, int max = 4}) {
  final best = <String, double>{};
  for (final h in heard) {
    final spoken = _cleanWords(h).where((w) => !_glueWords.contains(w) && !_saleWords.contains(w)).join(' ');
    if (spoken.isEmpty) continue;
    final taught = learned['p:${learnKey(spoken)}'];
    if (taught != null && names.contains(taught)) best[taught] = 2;
    for (final n in names) {
      final sc = partyScore(spoken, n);
      if (sc >= 0.45 && sc > (best[n] ?? 0)) best[n] = sc;
    }
  }
  final list = best.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
  return [for (final e in list.take(max)) e.key];
}

/// Party ke lafz (saaf) — seekhne ki chabi ke liye.
String spokenPartyText(String heard) =>
    _cleanWords(heard).where((w) => !_glueWords.contains(w) && !_saleWords.contains(w)).join(' ');

bool _isNumberWord(String w) => double.tryParse(w) != null;

List<List<String>> _splitItems(List<String> words) {
  final out = <List<String>>[];
  var cur = <String>[];
  for (final w in words) {
    if (_andWords.contains(w)) {
      if (cur.isNotEmpty) out.add(cur);
      cur = <String>[];
    } else {
      cur.add(w);
    }
  }
  if (cur.isNotEmpty) out.add(cur);
  return out;
}

/// Bola / likha hukam samjho. [customers] / [suppliers]: list ke naam (party milane ke liye).
Command parseCommand(String text, List<Product> products,
    {List<String> customers = const [], List<String> suppliers = const [], Map<String, String> learned = const {}}) {
  final all = commandWords(text);
  if (all.isEmpty) return const Command(CmdKind.unknown);

  RateMode? mode;
  final words = <String>[];
  for (var i = 0; i < all.length; i++) {
    final w = all[i];
    final m = _rateModeWords[w];
    if (m != null) {
      mode = m;
      continue;
    }
    if (_fillerWords.contains(w)) continue;
    // "de do" / "kar do" — yahan "do" 2 nahi.
    if (w == 'do' && i > 0 && _doAfter.contains(all[i - 1])) continue;
    words.add(w);
  }
  final knownUnits = _knownUnits(products);
  final hasDigits = words.any((w) => double.tryParse(w) != null);
  final koAt = words.indexWhere(_koWords.contains);
  final seAt = words.indexWhere(_seWords.contains);

  String clean(List<String> ws) =>
      ws.where((w) => !_glueWords.contains(w) && !_dueWords.contains(w) && !_purchaseWords.contains(w)).join(' ').trim();

  // ---- sawal (pehle) ----
  if (_any(words, _helpWords) && words.length <= 3) return const Command(CmdKind.help);

  if (_any(words, _dueWords)) {
    final names = [...customers, ...suppliers];
    final rest = clean(words.where((w) => !_koWords.contains(w) && !_seWords.contains(w)).toList());
    final (name, alts) = _matchParty(rest, names, learned);
    if (name != null) return Command(CmdKind.partyDue, party: name, partyKnown: true);
    if (alts.isNotEmpty) return Command(CmdKind.partyDue, party: rest, partyAlternatives: alts);
    return const Command(CmdKind.dues);
  }

  if (_any(words, _saleWords) && koAt < 0 && !hasDigits) {
    if (_any(words, _yesterdayWords)) return const Command(CmdKind.yesterdaySale);
    if (_any(words, _monthWords)) return const Command(CmdKind.monthSale);
    return const Command(CmdKind.todaySale);
  }

  if (_any(words, _stockWords) && !hasDigits && koAt < 0 && seAt < 0) {
    final rest = clean(words.where((w) => !_stockWords.contains(w) && !_lowWords.contains(w)).toList());
    final hit = _best<Product>(rest, products, (p) => p.name, extra: (p) => p.searchTag);
    if (hit != null) return Command(CmdKind.stock, product: hit.$1);
    if (_any(words, _lowWords) || rest.isEmpty) return const Command(CmdKind.lowStock);
    return Command(CmdKind.stock, missing: [rest]);
  }

  if (_any(words, _rateWords) && !hasDigits && koAt < 0 && seAt < 0) {
    final rest = clean(words.where((w) => !_rateWords.contains(w)).toList());
    final hit = _best<Product>(rest, products, (p) => p.name, extra: (p) => p.searchTag);
    if (hit != null) return Command(CmdKind.rate, product: hit.$1);
    return Command(CmdKind.rate, missing: [if (rest.isNotEmpty) rest]);
  }

  // ---- bill ----
  CmdKind kind;
  List<String> partyWords;
  List<String> itemWords;
  if (koAt >= 0 && (seAt < 0 || koAt < seAt)) {
    kind = CmdKind.sale;
    partyWords = words.sublist(0, koAt);
    itemWords = words.sublist(koAt + 1);
  } else if (seAt >= 0) {
    kind = CmdKind.purchase;
    partyWords = words.sublist(0, seAt);
    itemWords = words.sublist(seAt + 1);
  } else {
    kind = _any(words, _purchaseWords) ? CmdKind.purchase : CmdKind.sale;
    final n = leadingPartyWords(words, kind == CmdKind.sale ? customers : suppliers, products);
    partyWords = words.sublist(0, n);
    itemWords = words.sublist(n);
  }
  itemWords = itemWords.where((w) => !_purchaseWords.contains(w) && !_saleWords.contains(w)).toList();
  final partyText = clean(partyWords.where((w) => !_saleWords.contains(w)).toList());

  final missing = <String>[];
  final items = <CmdItem>[];
  for (final seg in _splitItems(itemWords)) {
    final it = _parseItem(seg, products, knownUnits, missing, learned);
    if (it != null) items.add(it);
  }
  if (items.isEmpty && missing.isEmpty) return const Command(CmdKind.unknown);

  final (name, alts) = _matchParty(partyText, kind == CmdKind.sale ? customers : suppliers, learned);
  return Command(kind,
      party: name ?? partyText,
      partyKnown: name != null,
      rateMode: mode,
      items: items,
      missing: missing,
      partyAlternatives: alts);
}

/// Phone ke kai andaaze — jo sab se zyada samajh aaye wahi.
Command bestCommand(List<String> heard, List<Product> products,
    {List<String> customers = const [], List<String> suppliers = const [], Map<String, String> learned = const {}}) {
  Command? best;
  for (var i = 0; i < heard.length; i++) {
    final c = parseCommand(heard[i], products, customers: customers, suppliers: suppliers, learned: learned);
    if (best == null || c.score > best.score) best = c;
  }
  return best ?? const Command(CmdKind.unknown);
}
