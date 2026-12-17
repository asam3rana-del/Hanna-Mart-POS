import 'dart:convert';

/// Naam-war khata (customers.subAccounts, DB v40) — sirf chand customers (cook / caterer / thekedar) ke liye jo
/// doosron ke naam par maal le jate hain.
///   ''           => band (aam customer; sale mein "kis ke liye" nahi aata)
///   '[]'         => chalu, abhi koi naam nahi
///   '["Ahmed Shadi","Bilal Walima"]' => chalu + mehfooz naam (naya pehle)
/// PURE — test/sub_accounts_test.dart.

bool subAccountsOn(String raw) => raw.trim().isNotEmpty;

List<String> subAccountNames(String raw) {
  if (raw.trim().isEmpty) return const [];
  try {
    final v = jsonDecode(raw);
    if (v is List) return [for (final x in v) if (x is String && x.trim().isNotEmpty) x.trim()];
  } catch (_) {}
  return const [];
}

String _key(String s) => s.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

/// Naya naam sab se upar (pehle se ho to upar le aao). Chalu karta bhi hai.
String addSubAccount(String raw, String name) {
  final n = name.trim().replaceAll(RegExp(r'\s+'), ' ');
  final list = subAccountNames(raw);
  if (n.isEmpty) return jsonEncode(list);
  return jsonEncode([n, for (final x in list) if (_key(x) != _key(n)) x]);
}

String removeSubAccount(String raw, String name) =>
    jsonEncode([for (final x in subAccountNames(raw)) if (_key(x) != _key(name)) x]);

/// Chalu / band. Band karne par naam bhi hat jate hain (purane bills ka naam bill par rehta hai).
String setSubAccountsOn(String raw, bool on) => on ? (subAccountsOn(raw) ? raw : '[]') : '';

/// Mehfooz naam + pichle bills ke naam (dohraye baghair), mehfooz pehle.
List<String> mergeNames(List<String> saved, List<String> fromBills) {
  final seen = <String>{};
  return [
    for (final x in [...saved, ...fromBills])
      if (x.trim().isNotEmpty && seen.add(_key(x))) x.trim(),
  ];
}
