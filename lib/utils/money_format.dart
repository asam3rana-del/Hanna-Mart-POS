/// App bhar mein raqam ka EK format: "Rs 1,210" (hazaar ke comma, poora rupya). Manfi: "Rs -1,210".
/// Screens par yahi; printer / WhatsApp text apni jagah (chaurai ki pabandi).
/// PURE — test/money_format_test.dart.

/// 1210 => "1,210" (round, sign ke saath).
String groupedInt(num v) {
  final r = v.round();
  final s = r.abs().toString();
  final b = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) b.write(',');
    b.write(s[i]);
  }
  return r < 0 ? '-$b' : b.toString();
}

/// 1210 => "Rs 1,210".
String rsText(num v) => 'Rs ${groupedInt(v)}';
