import 'dart:async';

/// Ek "parhne ka daur" (jaise Dashboard refresh) ke ANDAR mehnge hisaab sirf EK dafa.
///
/// Pehle Dashboard ke ek refresh mein saare customers ka poora ledger 4 dafa aur `dueSales` 3 dafa bante the
/// (Wasooli, Aaj ka kaam, party totals — har ek apna). Ab [run] ke andar pehla hisaab bacha liya jata hai, baqi
/// wahi le lete hain. Ye GLOBAL cache NAHI: daur khatam => yaad khatam (Zone ki value), is liye kuch save hone ke
/// baad agla daur hamesha taza parhta hai. Daur ke bahar [memo] seedha hisaab karta hai — purana rawaiya.
class ReadScope {
  ReadScope._();

  static final Object _key = Object();

  /// [body] ko ek daur mein chalao. Pehle se daur ke andar ho to wahi daur.
  static Future<T> run<T>(Future<T> Function() body) {
    if (Zone.current[_key] != null) return body();
    return runZoned(body, zoneValues: {_key: <String, Future<dynamic>>{}});
  }

  static bool get active => Zone.current[_key] != null;

  /// Daur ke andar: [key] ka pehla hisaab sab ko; bahar: har dafa [compute].
  static Future<T> memo<T>(String key, Future<T> Function() compute) {
    final m = Zone.current[_key] as Map<String, Future<dynamic>>?;
    if (m == null) return compute();
    final f = m[key] ??= compute();
    return f.then((v) => v as T);
  }
}
