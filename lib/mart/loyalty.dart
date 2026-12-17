import 'dart:convert';

import 'mart_config.dart';

/// Loyalty points. Kamaye hue points kabhi alag likhe nahi jate — gahak ki (loyalty shuru hone ke baad ki)
/// khareed se banti hain: `floor(khareed ÷ Rs-per-point)`. Is liye bill edit / wapsi par points khud theek.
/// Sirf istemal (redeem) alag record hota hai: `mart:redeem:<id>`.

/// Khareed [spent] par kitne points.
int pointsFor(double spent, MartConfig cfg) {
  if (spent <= 0 || cfg.loyaltyRsPerPoint <= 0) return 0;
  return (spent / cfg.loyaltyRsPerPoint + 1e-9).floor();
}

/// [points] ki chhoot (Rs), poore rupay.
double redeemValue(int points, MartConfig cfg) => (points * cfg.loyaltyPointValue).floorToDouble();

/// Bill [billAfterOtherDiscounts] par zyada se zyada kitne points lag sakte hain (bill se zyada chhoot nahi).
int maxRedeemable(int balance, double billAfterOtherDiscounts, MartConfig cfg) {
  if (balance < cfg.loyaltyMinRedeem || balance <= 0 || cfg.loyaltyPointValue <= 0) return 0;
  final byBill = (billAfterOtherDiscounts / cfg.loyaltyPointValue + 1e-9).floor();
  return balance < byBill ? balance : (byBill < 0 ? 0 : byBill);
}

class LoyaltyBalance {
  final int earned;
  final int used;
  final double spent;
  const LoyaltyBalance({required this.earned, required this.used, required this.spent});
  int get balance => earned - used < 0 ? 0 : earned - used;
}

class LoyaltyRedeem {
  static const keyPrefix = 'mart:redeem:';
  final String id;
  final String customerKey;
  final int points;
  final double value;
  final String invoice;
  final int at;
  final String by;
  final bool cancelled;

  const LoyaltyRedeem({
    required this.id,
    required this.customerKey,
    required this.points,
    required this.value,
    required this.invoice,
    required this.at,
    this.by = '',
    this.cancelled = false,
  });

  String get key => '$keyPrefix$id';

  String encode() => jsonEncode({
        'id': id,
        'customerKey': customerKey,
        'points': points,
        'value': value,
        'invoice': invoice,
        'at': at,
        'by': by,
        'cancelled': cancelled,
      });

  static LoyaltyRedeem? tryDecode(String s) {
    try {
      final m = jsonDecode(s);
      if (m is! Map || m['id'] is! String || m['customerKey'] is! String) return null;
      return LoyaltyRedeem(
        id: m['id'] as String,
        customerKey: m['customerKey'] as String,
        points: (m['points'] is num) ? (m['points'] as num).toInt() : 0,
        value: (m['value'] is num) ? (m['value'] as num).toDouble() : 0,
        invoice: m['invoice'] is String ? m['invoice'] as String : '',
        at: (m['at'] is num) ? (m['at'] as num).toInt() : 0,
        by: m['by'] is String ? m['by'] as String : '',
        cancelled: m['cancelled'] == true,
      );
    } catch (_) {
      return null;
    }
  }
}
