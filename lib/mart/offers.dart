import 'dart:convert';

/// Mart ki schemes / offers. Har offer `app_settings` key `mart:offer:<id>` (JSON) — sab counters par sync.
/// Delete = `deleted: true` (app_settings ka cloud delete nahi hota), list mein nahi aata.
///
/// Qisam ([kind]):
///  * `percent` — item / category / sab items par % chhoot.
///  * `bxgy`    — ek item: [buyQty] lo, [freeQty] muft (jaise 2 lo 1 muft => buy 2, free 1).
///  * `billoff` — bill [minBill] ya zyada ho to Rs [amountOff] chhoot.
class MartOffer {
  static const keyPrefix = 'mart:offer:';

  final String id;
  final String name;
  final String kind; // percent | bxgy | billoff
  final String scope; // item | category | all  (percent ke liye; bxgy hamesha item)
  final String target; // item barcode ya category ka naam
  final String targetLabel; // item ka naam (dikhane ke liye)
  final double percent;
  final int buyQty;
  final int freeQty;
  final double minBill;
  final double amountOff;
  final int from; // ms, 0 = koi had nahi
  final int to; // ms (din ke aakhir tak), 0 = koi had nahi
  final bool active;
  final bool deleted;
  final int updatedAt;

  const MartOffer({
    required this.id,
    required this.name,
    required this.kind,
    this.scope = 'item',
    this.target = '',
    this.targetLabel = '',
    this.percent = 0,
    this.buyQty = 0,
    this.freeQty = 0,
    this.minBill = 0,
    this.amountOff = 0,
    this.from = 0,
    this.to = 0,
    this.active = true,
    this.deleted = false,
    this.updatedAt = 0,
  });

  String get key => '$keyPrefix$id';

  /// Is waqt chal raha hai?
  bool liveAt(int nowMs) => active && !deleted && (from <= 0 || nowMs >= from) && (to <= 0 || nowMs <= to) && isValid;

  bool get isValid {
    switch (kind) {
      case 'percent':
        return percent > 0 && percent <= 100 && (scope == 'all' || target.trim().isNotEmpty);
      case 'bxgy':
        return buyQty > 0 && freeQty > 0 && target.trim().isNotEmpty;
      case 'billoff':
        return amountOff > 0 && minBill >= 0;
    }
    return false;
  }

  MartOffer copyWith({bool? active, bool? deleted, int? updatedAt}) => MartOffer(
        id: id,
        name: name,
        kind: kind,
        scope: scope,
        target: target,
        targetLabel: targetLabel,
        percent: percent,
        buyQty: buyQty,
        freeQty: freeQty,
        minBill: minBill,
        amountOff: amountOff,
        from: from,
        to: to,
        active: active ?? this.active,
        deleted: deleted ?? this.deleted,
        updatedAt: updatedAt ?? this.updatedAt,
      );

  Map<String, Object?> toJson() => {
        'id': id,
        'name': name,
        'kind': kind,
        'scope': scope,
        'target': target,
        'targetLabel': targetLabel,
        'percent': percent,
        'buyQty': buyQty,
        'freeQty': freeQty,
        'minBill': minBill,
        'amountOff': amountOff,
        'from': from,
        'to': to,
        'active': active,
        'deleted': deleted,
        'updatedAt': updatedAt,
      };

  String encode() => jsonEncode(toJson());

  static double _d(Object? v) => v is num ? v.toDouble() : (double.tryParse('$v') ?? 0);
  static int _i(Object? v) => v is num ? v.toInt() : (int.tryParse('$v') ?? 0);
  static String _s(Object? v) => v is String ? v : '';

  static MartOffer? tryDecode(String s) {
    try {
      final m = jsonDecode(s);
      if (m is! Map || _s(m['id']).isEmpty) return null;
      return MartOffer(
        id: _s(m['id']),
        name: _s(m['name']),
        kind: _s(m['kind']),
        scope: _s(m['scope']).isEmpty ? 'item' : _s(m['scope']),
        target: _s(m['target']),
        targetLabel: _s(m['targetLabel']),
        percent: _d(m['percent']),
        buyQty: _i(m['buyQty']),
        freeQty: _i(m['freeQty']),
        minBill: _d(m['minBill']),
        amountOff: _d(m['amountOff']),
        from: _i(m['from']),
        to: _i(m['to']),
        active: m['active'] != false,
        deleted: m['deleted'] == true,
        updatedAt: _i(m['updatedAt']),
      );
    } catch (_) {
      return null;
    }
  }

  /// Chhota bayan (list / bill par).
  String describe() {
    String what() => scope == 'all'
        ? 'all items'
        : scope == 'category'
            ? 'category $target'
            : (targetLabel.isEmpty ? target : targetLabel);
    switch (kind) {
      case 'percent':
        return '${_n(percent)}% off ${what()}';
      case 'bxgy':
        return 'Buy $buyQty get $freeQty free — ${targetLabel.isEmpty ? target : targetLabel}';
      case 'billoff':
        return 'Rs ${_n(amountOff)} off on bill Rs ${_n(minBill)}+';
    }
    return name;
  }

  static String _n(double v) => v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(1);
}

/// Bill ki ek line (offer hisaab ke liye itna kaafi).
class OfferLine {
  final String barcode;
  final String category;
  final String unit;
  final double qty;
  final double unitPrice;
  final double amount;
  const OfferLine({
    required this.barcode,
    required this.category,
    required this.unit,
    required this.qty,
    required this.unitPrice,
    required this.amount,
  });
}

class OfferHit {
  final MartOffer offer;
  final double amount;
  const OfferHit(this.offer, this.amount);
}

double _r2(double v) => (v * 100).roundToDouble() / 100;

/// Bill par kaun se offers lagte hain aur kitni chhoot. PURE — test/mart_test.dart.
///
/// Usool (seedhe aur cashier ko samajh aane wale):
///  1. Buy-X-get-Y: usi item (aur usi unit) ki kul miqdar par; muft = (miqdar ÷ (X+Y)) poore set × Y, sab se
///     sasti line ke rate par. Jis item par ye laga us par % offer nahi.
///  2. % offer: har line par sirf SAB SE BEHTAR ek (item / category / sab) — dohra nahi.
///  3. Bill offer: upar ki chhoot ke baad bill ≥ had ho to; kai hon to sab se bari ek.
List<OfferHit> computeOffers(List<OfferLine> lines, List<MartOffer> offers, int nowMs) {
  final live = offers.where((o) => o.liveAt(nowMs)).toList();
  if (lines.isEmpty || live.isEmpty) return const [];
  final byOffer = <String, double>{};
  final offerById = {for (final o in live) o.id: o};
  void add(MartOffer o, double amt) {
    if (amt <= 0.0001) return;
    byOffer[o.id] = (byOffer[o.id] ?? 0) + amt;
  }

  // 1) Buy X get Y
  final bxgyItems = <String>{};
  for (final o in live.where((o) => o.kind == 'bxgy')) {
    final groups = <String, List<OfferLine>>{};
    for (final l in lines) {
      if (l.barcode == o.target && l.qty > 0) groups.putIfAbsent(l.unit, () => []).add(l);
    }
    var hit = 0.0;
    for (final g in groups.values) {
      final qty = g.fold(0.0, (s, l) => s + l.qty);
      final sets = (qty / (o.buyQty + o.freeQty) + 1e-9).floor();
      if (sets <= 0) continue;
      final cheapest = g.map((l) => l.unitPrice).reduce((a, b) => a < b ? a : b);
      hit += sets * o.freeQty * cheapest;
    }
    if (hit > 0) {
      bxgyItems.add(o.target);
      add(o, hit);
    }
  }

  // 2) % offers — har line par behtareen ek
  final pct = live.where((o) => o.kind == 'percent').toList();
  if (pct.isNotEmpty) {
    for (final l in lines) {
      if (bxgyItems.contains(l.barcode) || l.amount <= 0) continue;
      MartOffer? best;
      for (final o in pct) {
        final applies = o.scope == 'all' ||
            (o.scope == 'item' && o.target == l.barcode) ||
            (o.scope == 'category' && o.target.trim().toLowerCase() == l.category.trim().toLowerCase() && l.category.trim().isNotEmpty);
        if (applies && (best == null || o.percent > best.percent)) best = o;
      }
      if (best != null) add(best, l.amount * best.percent / 100);
    }
  }

  // 3) Bill offer
  final subtotal = lines.fold(0.0, (s, l) => s + l.amount);
  final soFar = byOffer.values.fold(0.0, (s, v) => s + v);
  MartOffer? bestBill;
  for (final o in live.where((o) => o.kind == 'billoff')) {
    if (subtotal - soFar + 1e-9 >= o.minBill && (bestBill == null || o.amountOff > bestBill.amountOff)) bestBill = o;
  }
  if (bestBill != null) add(bestBill, bestBill.amountOff);

  final hits = [
    for (final e in byOffer.entries) OfferHit(offerById[e.key]!, _r2(e.value)),
  ];
  // Kabhi bhi kul chhoot bill se zyada nahi.
  final total = hits.fold(0.0, (s, h) => s + h.amount);
  if (total > subtotal && total > 0) {
    final f = subtotal / total;
    return [for (final h in hits) OfferHit(h.offer, _r2(h.amount * f))];
  }
  return hits;
}

double offersTotal(List<OfferHit> hits) => _r2(hits.fold(0.0, (s, h) => s + h.amount));
