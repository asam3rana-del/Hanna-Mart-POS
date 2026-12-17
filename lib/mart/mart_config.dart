import 'dart:convert';

/// Hanna Mart ki dukaan-war settings (sab counters par ek jaisi). `app_settings` key [MartConfig.key] mein JSON —
/// `mart:` wali keys sync hoti hain (SyncQueueHelper.martKeyPrefix), is liye ek counter par badli to sab par.
class MartConfig {
  static const key = 'mart:config';

  /// Barcode scan (USB / Bluetooth / camera) hote hi item 1 qty seedha bill mein (Qty par rukna nahi).
  final bool quickScanAdd;

  // ---- Kanda (weighing scale) barcode: prefix + PLU + qiymat + check digit (13 hindse, EAN-13).
  /// Kanda barcode ka shuru (jaise "21"). Khali = kanda barcode band. Kai ho sakte hain: "21,22".
  final String scalePrefixes;

  /// Item code (PLU) ke hindse — kanda par jo item number diya (aksar 5).
  final int scalePluDigits;

  /// true = barcode mein wazan (gram), false = barcode mein qiymat (Rs).
  final bool scaleIsWeight;

  // ---- Loyalty (gahak points)
  final bool loyaltyOn;

  /// Har itne rupay ki khareed par 1 point (jaise 100 => Rs 1000 ki khareed = 10 points).
  final double loyaltyRsPerPoint;

  /// 1 point = itne rupay ki chhoot (jaise 1).
  final double loyaltyPointValue;

  /// Kam az kam itne points hon to istemal ho saken.
  final int loyaltyMinRedeem;

  /// Loyalty kab se shuru (ms) — is se pehle ke bills par points nahi.
  final int loyaltyStart;

  const MartConfig({
    this.quickScanAdd = true,
    this.scalePrefixes = '21',
    this.scalePluDigits = 5,
    this.scaleIsWeight = true,
    this.loyaltyOn = false,
    this.loyaltyRsPerPoint = 100,
    this.loyaltyPointValue = 1,
    this.loyaltyMinRedeem = 50,
    this.loyaltyStart = 0,
  });

  List<String> get prefixes => scalePrefixes
      .split(RegExp(r'[\s,;]+'))
      .map((s) => s.trim())
      .where((s) => s.isNotEmpty && RegExp(r'^\d{1,3}$').hasMatch(s))
      .toList();

  MartConfig copyWith({
    bool? quickScanAdd,
    String? scalePrefixes,
    int? scalePluDigits,
    bool? scaleIsWeight,
    bool? loyaltyOn,
    double? loyaltyRsPerPoint,
    double? loyaltyPointValue,
    int? loyaltyMinRedeem,
    int? loyaltyStart,
  }) =>
      MartConfig(
        quickScanAdd: quickScanAdd ?? this.quickScanAdd,
        scalePrefixes: scalePrefixes ?? this.scalePrefixes,
        scalePluDigits: scalePluDigits ?? this.scalePluDigits,
        scaleIsWeight: scaleIsWeight ?? this.scaleIsWeight,
        loyaltyOn: loyaltyOn ?? this.loyaltyOn,
        loyaltyRsPerPoint: loyaltyRsPerPoint ?? this.loyaltyRsPerPoint,
        loyaltyPointValue: loyaltyPointValue ?? this.loyaltyPointValue,
        loyaltyMinRedeem: loyaltyMinRedeem ?? this.loyaltyMinRedeem,
        loyaltyStart: loyaltyStart ?? this.loyaltyStart,
      );

  Map<String, Object?> toJson() => {
        'quickScanAdd': quickScanAdd,
        'scalePrefixes': scalePrefixes,
        'scalePluDigits': scalePluDigits,
        'scaleIsWeight': scaleIsWeight,
        'loyaltyOn': loyaltyOn,
        'loyaltyRsPerPoint': loyaltyRsPerPoint,
        'loyaltyPointValue': loyaltyPointValue,
        'loyaltyMinRedeem': loyaltyMinRedeem,
        'loyaltyStart': loyaltyStart,
      };

  String encode() => jsonEncode(toJson());

  static double _d(Object? v, double def) {
    final d = v is num ? v.toDouble() : double.tryParse('$v');
    return d == null || !d.isFinite || d <= 0 ? def : d;
  }

  static int _i(Object? v, int def) {
    final i = v is num ? v.toInt() : int.tryParse('$v');
    return i == null || i < 0 ? def : i;
  }

  /// Kharab / khali JSON => default (app kabhi na ruke).
  static MartConfig decode(String? s) {
    if (s == null || s.trim().isEmpty) return const MartConfig();
    try {
      final m = jsonDecode(s);
      if (m is! Map) return const MartConfig();
      const d = MartConfig();
      final plu = _i(m['scalePluDigits'], d.scalePluDigits);
      return MartConfig(
        quickScanAdd: m['quickScanAdd'] is bool ? m['quickScanAdd'] as bool : d.quickScanAdd,
        scalePrefixes: m['scalePrefixes'] is String ? m['scalePrefixes'] as String : d.scalePrefixes,
        scalePluDigits: plu < 1 || plu > 7 ? d.scalePluDigits : plu,
        scaleIsWeight: m['scaleIsWeight'] is bool ? m['scaleIsWeight'] as bool : d.scaleIsWeight,
        loyaltyOn: m['loyaltyOn'] == true,
        loyaltyRsPerPoint: _d(m['loyaltyRsPerPoint'], d.loyaltyRsPerPoint),
        loyaltyPointValue: _d(m['loyaltyPointValue'], d.loyaltyPointValue),
        loyaltyMinRedeem: _i(m['loyaltyMinRedeem'], d.loyaltyMinRedeem),
        loyaltyStart: _i(m['loyaltyStart'], 0),
      );
    } catch (_) {
      return const MartConfig();
    }
  }
}
