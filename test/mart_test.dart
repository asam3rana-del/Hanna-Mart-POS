import 'package:ah_developer_kiryana_store/mart/loyalty.dart';
import 'package:ah_developer_kiryana_store/mart/mart_config.dart';
import 'package:ah_developer_kiryana_store/mart/mart_repository.dart';
import 'package:ah_developer_kiryana_store/mart/offers.dart';
import 'package:ah_developer_kiryana_store/mart/scale_barcode.dart';
import 'package:ah_developer_kiryana_store/models/product.dart';
import 'package:ah_developer_kiryana_store/sync/sync_queue_helper.dart';
import 'package:flutter_test/flutter_test.dart';

String _withCheck(String twelve) {
  var sum = 0;
  for (var i = 0; i < 12; i++) {
    final d = twelve.codeUnitAt(i) - 48;
    sum += i.isOdd ? d * 3 : d;
  }
  return '$twelve${(10 - sum % 10) % 10}';
}

OfferLine _l(String bc, double qty, double rate, {String cat = '', String unit = 'pcs'}) =>
    OfferLine(barcode: bc, category: cat, unit: unit, qty: qty, unitPrice: rate, amount: qty * rate);

void main() {
  group('MartConfig', () {
    test('kharab JSON => default', () {
      expect(MartConfig.decode('xyz').quickScanAdd, isTrue);
      expect(MartConfig.decode(null).scalePrefixes, '21');
    });
    test('encode / decode', () {
      final c = const MartConfig(loyaltyOn: true, loyaltyRsPerPoint: 200, scalePrefixes: '21,22', scaleIsWeight: false);
      final d = MartConfig.decode(c.encode());
      expect(d.loyaltyOn, isTrue);
      expect(d.loyaltyRsPerPoint, 200);
      expect(d.prefixes, ['21', '22']);
      expect(d.scaleIsWeight, isFalse);
    });
  });

  group('kanda barcode', () {
    const cfg = MartConfig();
    test('EAN-13 check digit', () {
      expect(ean13Valid('4006381333931'), isTrue);
      expect(ean13Valid('4006381333932'), isFalse);
      expect(ean13Valid(_withCheck('210001201250')), isTrue);
    });
    test('wazan: 21 00012 01250 => PLU 00012, 1.25 kg', () {
      final r = parseScaleBarcode(_withCheck('210001201250'), cfg)!;
      expect(r.plu, '00012');
      expect(r.value, closeTo(1.25, 1e-9));
      expect(r.isWeight, isTrue);
    });
    test('qiymat mode', () {
      final r = parseScaleBarcode(_withCheck('210001200450'), cfg.copyWith(scaleIsWeight: false))!;
      expect(r.value, 450);
    });
    test('ghalat check digit / doosra prefix / aam barcode => null', () {
      final good = _withCheck('210001201250');
      final bad = '${good.substring(0, 12)}${(int.parse(good[12]) + 1) % 10}';
      expect(parseScaleBarcode(bad, cfg), isNull);
      expect(parseScaleBarcode(_withCheck('896400012345'), cfg), isNull);
      expect(parseScaleBarcode('P1733000', cfg), isNull);
      expect(parseScaleBarcode(good, cfg.copyWith(scalePrefixes: '')), isNull);
    });
    test('PLU Search Tag se', () {
      const ps = [
        Product(barcode: 'P1', name: 'Aloo', searchTag: 'potato plu12'),
        Product(barcode: 'P2', name: 'Pyaz', searchTag: 'plu:7'),
      ];
      expect(findProductByPlu(ps, '00012')?.name, 'Aloo');
      expect(findProductByPlu(ps, '00007')?.name, 'Pyaz');
      expect(findProductByPlu(ps, '00099'), isNull);
      expect(setPluInTag('potato plu12', 15), 'potato plu15');
      expect(setPluInTag('potato plu12', null), 'potato');
      expect(setPluInTag('', 3), 'plu3');
    });
  });

  group('offers', () {
    const now = 1000;
    MartOffer pct(String id, String scope, String target, double p) =>
        MartOffer(id: id, name: id, kind: 'percent', scope: scope, target: target, percent: p);

    test('2 lo 1 muft: 7 qty => 2 muft, sasti line ke rate par', () {
      const o = MartOffer(id: 'b', name: 'b', kind: 'bxgy', target: 'A', buyQty: 2, freeQty: 1);
      final hits = computeOffers([_l('A', 4, 100), _l('A', 3, 90)], [o], now);
      expect(offersTotal(hits), 180);
    });
    test('% offer: line par behtareen ek, dohra nahi', () {
      final hits = computeOffers(
        [_l('A', 1, 1000, cat: 'Soap'), _l('B', 1, 500, cat: 'Oil')],
        [pct('all', 'all', '', 5), pct('soap', 'category', 'soap', 10)],
        now,
      );
      expect(offersTotal(hits), 100 + 25);
    });
    test('bxgy wale item par % nahi', () {
      const b = MartOffer(id: 'b', name: 'b', kind: 'bxgy', target: 'A', buyQty: 1, freeQty: 1);
      final hits = computeOffers([_l('A', 2, 100)], [b, pct('all', 'all', '', 10)], now);
      expect(offersTotal(hits), 100);
    });
    test('bill offer had ke baad; sab se bara ek', () {
      const o1 = MartOffer(id: '1', name: '1', kind: 'billoff', minBill: 1000, amountOff: 50);
      const o2 = MartOffer(id: '2', name: '2', kind: 'billoff', minBill: 2000, amountOff: 150);
      expect(offersTotal(computeOffers([_l('A', 1, 999)], [o1, o2], now)), 0);
      expect(offersTotal(computeOffers([_l('A', 1, 1500)], [o1, o2], now)), 50);
      expect(offersTotal(computeOffers([_l('A', 1, 2500)], [o1, o2], now)), 150);
    });
    test('tarikh / band / deleted offer nahi lagta', () {
      final off = pct('x', 'all', '', 10);
      expect(computeOffers([_l('A', 1, 100)], [off.copyWith(active: false)], now), isEmpty);
      expect(computeOffers([_l('A', 1, 100)], [off.copyWith(deleted: true)], now), isEmpty);
      const later = MartOffer(id: 'l', name: 'l', kind: 'percent', scope: 'all', percent: 10, from: 5000);
      expect(computeOffers([_l('A', 1, 100)], [later], now), isEmpty);
      const ended = MartOffer(id: 'e', name: 'e', kind: 'percent', scope: 'all', percent: 10, to: 500);
      expect(computeOffers([_l('A', 1, 100)], [ended], now), isEmpty);
    });
    test('chhoot bill se zyada kabhi nahi', () {
      const o = MartOffer(id: 'z', name: 'z', kind: 'billoff', minBill: 0, amountOff: 500);
      expect(offersTotal(computeOffers([_l('A', 1, 200)], [o], now)), 200);
    });
    test('encode / decode', () {
      const o = MartOffer(id: 'q', name: 'Eid', kind: 'bxgy', target: 'A', targetLabel: 'Ariel', buyQty: 2, freeQty: 1, to: 99);
      final d = MartOffer.tryDecode(o.encode())!;
      expect(d.targetLabel, 'Ariel');
      expect(d.buyQty, 2);
      expect(d.to, 99);
      expect(MartOffer.tryDecode('nope'), isNull);
    });
  });

  group('loyalty', () {
    const cfg = MartConfig(loyaltyOn: true, loyaltyRsPerPoint: 100, loyaltyPointValue: 1, loyaltyMinRedeem: 50);
    test('points', () {
      expect(pointsFor(9999, cfg), 99);
      expect(pointsFor(-5, cfg), 0);
      expect(redeemValue(75, cfg), 75);
    });
    test('kam points / bill se zyada nahi', () {
      expect(maxRedeemable(40, 1000, cfg), 0);
      expect(maxRedeemable(120, 1000, cfg), 120);
      expect(maxRedeemable(120, 80, cfg), 80);
    });
    test('redeem record', () {
      const r = LoyaltyRedeem(id: 'A-1', customerKey: 'customer:A-3', points: 60, value: 60, invoice: 'x-A', at: 5);
      final d = LoyaltyRedeem.tryDecode(r.encode())!;
      expect(d.customerKey, 'customer:A-3');
      expect(d.points, 60);
    });
  });

  test('mart: keys sync hoti hain', () {
    expect(SyncQueueHelper.isSyncedAppSettingKey('mart:offer:A-1'), isTrue);
    expect(SyncQueueHelper.isSyncedAppSettingKey('mart:'), isFalse);
    expect(SyncQueueHelper.isSyncedAppSettingKey('printer_mac'), isFalse);
  });

  test('invoice se counter tag', () {
    expect(MartRepository.counterTagOf('122612345678-AB3F'), 'AB3F');
    expect(MartRepository.counterTagOf('nodash'), '');
  });

  test('shift: farq', () {
    const s = ShiftClose(
        id: 'x', tag: 'A', counter: 'C1', cashier: 'Ali', openedAt: 0, closedAt: 1, bills: 3,
        sale: 900, cash: 700, bank: 200, credit: 0, opening: 1000, counted: 1650);
    expect(s.expected, 1700);
    expect(s.difference, -50);
    expect(ShiftClose.tryDecode(s.encode())!.counted, 1650);
  });
}
