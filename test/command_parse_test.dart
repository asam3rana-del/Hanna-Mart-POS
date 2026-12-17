import 'package:flutter_test/flutter_test.dart';
import 'package:ah_developer_kiryana_store/models/product.dart';
import 'package:ah_developer_kiryana_store/utils/command_parse.dart';
import 'package:ah_developer_kiryana_store/utils/rate_mode.dart';

// Hanna AI (offline) — bola / likha hukam samajhna.
const _pan = Product(
  barcode: 'pan',
  name: 'پان پتے',
  unit: 'Kg',
  secondaryUnit: 'Quarter',
  secondaryUnitQty: 4,
  tertiaryUnit: 'Gram',
  tertiaryUnitQty: 250,
  stock: 1500,
  salePrice: 3785,
  shopkeeperPrice: 3585,
);
const _cheeni = Product(barcode: 'ch', name: 'Cheeni', unit: 'Kg', stock: 50, salePrice: 140, wholesalePrice: 130);
const _chaat = Product(barcode: 'ct', name: 'Chahat', unit: 'pcs', stock: 20, salePrice: 90);
const _all = [_pan, _cheeni, _chaat];
const _customers = ['Qasir Pan Shop', 'Ali Store'];
const _suppliers = ['Haji Adnan'];

Command _p(String s) => parseCommand(s, _all, customers: _customers, suppliers: _suppliers);

void main() {
  group('sale bill', () {
    test('customer ko do item, shopkeeper rate', () {
      final c = _p('Qasir ko 2 kilo pan pattay aur 1 kilo cheeni shopkeeper rate');
      expect(c.kind, CmdKind.sale);
      expect(c.party, 'Qasir Pan Shop');
      expect(c.partyKnown, isTrue);
      expect(c.rateMode, RateMode.shopkeeper);
      expect(c.items.length, 2);
      expect(c.items[0].product.barcode, 'pan');
      expect(c.items[0].qty, 2);
      expect(c.items[0].unit, 'Kg');
      expect(c.items[1].product.barcode, 'ch');
      expect(c.items[1].qty, 1);
      expect(c.missing, isEmpty);
    });

    test('Urdu mein bola', () {
      final c = _p('قاصر کو دو کلو پان پتے');
      expect(c.kind, CmdKind.sale);
      expect(c.party, 'Qasir Pan Shop');
      expect(c.items.single.product.barcode, 'pan');
      expect(c.items.single.qty, 2);
      expect(c.items.single.unit, 'Kg');
    });

    test('quarter unit aur pao', () {
      expect(_p('Ali ko 3 quarter pan pattay').items.single.unit, 'Quarter');
      final pao = _p('Ali ko pao pan pattay').items.single;
      expect(pao.qty, 0.25);
      expect(pao.unit, 'Kg');
    });

    test('nahi mila item alag', () {
      final c = _p('Ali ko 2 kilo cheeni aur 1 xyzqw');
      expect(c.items.single.product.barcode, 'ch');
      expect(c.missing, ['xyzqw']);
    });

    test('naya customer (list mein nahi)', () {
      final c = _p('Bilal ko 2 chahat');
      expect(c.kind, CmdKind.sale);
      expect(c.party, 'bilal');
      expect(c.partyKnown, isFalse);
      expect(c.items.single.product.barcode, 'ct');
    });

    test('kilo bola, item gram mein => miqdaar badli', () {
      const g = Product(barcode: 'g', name: 'Elaichi', unit: 'gram', stock: 5000, salePrice: 10);
      final c = parseCommand('Ali ko 2 kilo elaichi', [g], customers: _customers);
      expect(c.items.single.unit, 'gram');
      expect(c.items.single.qty, 2000);
    });
  });

  group('purchase', () {
    test('supplier se qty aur rate', () {
      final c = _p('Haji Adnan se 8 kilo pan pattay 3535');
      expect(c.kind, CmdKind.purchase);
      expect(c.party, 'Haji Adnan');
      expect(c.items.single.qty, 8);
      expect(c.items.single.unit, 'Kg');
      expect(c.items.single.rate, 3535);
    });

    test('"3,535 rupay" bhi rate', () {
      expect(_p('Haji Adnan se 8 kilo pan pattay 3,535 rupay').items.single.rate, 3535);
    });
  });

  group('sawal', () {
    test('sale ka hisaab', () {
      expect(_p('aaj ki sale').kind, CmdKind.todaySale);
      expect(_p('aaj kitni sale hui').kind, CmdKind.todaySale);
      expect(_p('kal ki sale').kind, CmdKind.yesterdaySale);
      expect(_p('is mahine ki sale').kind, CmdKind.monthSale);
      expect(_p('آج کی سیل').kind, CmdKind.todaySale);
    });

    test('udhaar', () {
      expect(_p('udhaar').kind, CmdKind.dues);
      final c = _p('Qasir ka udhaar');
      expect(c.kind, CmdKind.partyDue);
      expect(c.party, 'Qasir Pan Shop');
    });

    test('stock aur rate', () {
      expect(_p('kam stock').kind, CmdKind.lowStock);
      final s = _p('cheeni ka stock');
      expect(s.kind, CmdKind.stock);
      expect(s.product?.barcode, 'ch');
      final r = _p('pan pattay ka rate');
      expect(r.kind, CmdKind.rate);
      expect(r.product?.barcode, 'pan');
    });

    test('help aur bekaar baat', () {
      expect(_p('help').kind, CmdKind.help);
      expect(_p('').kind, CmdKind.unknown);
    });
  });

  group('asli dukaan wali galtiyan (Dec 16)', () {
    const tissue = Product(barcode: 'ts', name: 'روز پیٹل ٹشو 450', unit: 'box', stock: 10, salePrice: 450);
    const patti = Product(barcode: 'pt', name: 'پتی 800', unit: 'pcs', stock: 10, salePrice: 200);
    const shop = [_pan, _cheeni, tissue, patti];

    test('"Kesar Panchal ko sahi mein 2 kilo Patte add karo" => Qasir Pan Shop, pan pattay 2 Kg', () {
      final c = parseCommand('Kesar Panchal ko sahi mein 2 kilo Patte add karo', shop,
          customers: _customers, suppliers: _suppliers);
      expect(c.kind, CmdKind.sale);
      expect(c.party, 'Qasir Pan Shop');
      expect(c.partyKnown, isTrue);
      expect(c.items.single.product.barcode, 'pan');
      expect(c.items.single.qty, 2);
      expect(c.items.single.unit, 'Kg');
      expect(c.missing, isEmpty);
    });

    test('do milte julte customer => chips, khud na chuno', () {
      final c = parseCommand('Kesar Panchal ko 2 kilo patte', shop, customers: ['Qasir Pan Shop', 'Kausar Store']);
      expect(c.partyKnown, isFalse);
      expect(c.partyAlternatives, containsAll(['Qasir Pan Shop', 'Kausar Store']));
      expect(c.withParty('Qasir Pan Shop').partyKnown, isTrue);
    });

    test('"ko" sunai na diya: "Hafiz banshup Supari Adda Kila" => Hafiz Pan Shop, supari aadha kilo', () {
      const supari = Product(barcode: 'sp', name: 'Supari', unit: 'Kg', stock: 5, salePrice: 2000);
      const morabba = Product(barcode: 'mb', name: 'اشرفی مربہ آدھا کلو', unit: 'Box', stock: 5, salePrice: 140);
      final c = parseCommand('Hafiz banshup Supari Adda Kila', [supari, morabba, ...shop],
          customers: ['Hafiz Pan Shop', 'Hafiz Karyana', 'Ali Store']);
      expect(c.kind, CmdKind.sale);
      expect(c.party, 'Hafiz Pan Shop');
      expect(c.items.single.product.barcode, 'sp');
      expect(c.items.single.qty, 0.5);
      expect(c.items.single.unit, 'Kg');
    });

    test('walk-in: item pehle bola to party nahi bani', () {
      final c = parseCommand('cheeni 2 kilo', shop, customers: ['Cheema Store']);
      expect(c.party, '');
      expect(c.items.single.product.barcode, 'ch');
    });

    test('"de do" mein do = 2 nahi', () {
      final c = _p('Ali ko cheeni de do');
      expect(c.items.single.product.barcode, 'ch');
      expect(c.items.single.qty, 1);
    });

    test('item badalna (chip) unit dobara milata hai', () {
      final c = _p('Ali ko 2 kilo cheeni');
      final changed = c.withItem(0, _pan);
      expect(changed.items.single.product.barcode, 'pan');
      expect(changed.items.single.unit, 'Kg');
      expect(changed.items.single.qty, 2);
    });
  });

  group('qadam ba qadam + seekhna (Dec 16)', () {
    test('customer: qareeb ke naam, behtar pehle', () {
      final r = rankPartyNames(['Kesar Panchal'], ['Ali Store', 'Qasir Pan Shop', 'Kausar Store']);
      expect(r.first, anyOf('Qasir Pan Shop', 'Kausar Store'));
      expect(r, containsAll(['Qasir Pan Shop', 'Kausar Store']));
      expect(r, isNot(contains('Ali Store')));
    });

    test('customer: seekha hua naam sab se pehle', () {
      final learned = {'p:${learnKey('kesar panchal')}': 'Qasir Pan Shop'};
      final r = rankPartyNames(['Kesar Panchal'], ['Kausar Store', 'Qasir Pan Shop'], learned: learned);
      expect(r.first, 'Qasir Pan Shop');
    });

    test('item: "supari adda kila" => aadha kilo, unit wala pehle', () {
      const supari = Product(barcode: 'sp', name: 'Supari', unit: 'Kg', stock: 5, salePrice: 2000);
      const bombay = Product(barcode: 'bs', name: 'Bombay Supari', unit: 'pcs', stock: 5, salePrice: 20);
      final g = guessItemText(['supari adda kila'], [bombay, supari, _cheeni])!;
      expect(g.ranked.first.$1.barcode, 'sp');
      final it = g.pick(g.ranked.first.$1);
      expect(it.qty, 0.5);
      expect(it.unit, 'Kg');
    });

    test('item: seekha hua barcode pakka', () {
      final learned = {'i:${learnKey('patte')}': 'pan'};
      final g = guessItemText(['2 kilo patte'], _all, learned: learned)!;
      expect(g.ranked.first.$1.barcode, 'pan');
      expect(g.confident, isTrue);
    });

    test('jumla: seekha hua customer seedha pakka', () {
      final learned = {'p:${learnKey('kesar panchal')}': 'Qasir Pan Shop'};
      final c = parseCommand('Kesar Panchal ko 2 kilo patte', _all,
          customers: ['Qasir Pan Shop', 'Kausar Store'], learned: learned);
      expect(c.party, 'Qasir Pan Shop');
      expect(c.partyKnown, isTrue);
    });
  });

  test('kai andaaze: jo sab se zyada samjha wahi', () {
    final c = bestCommand(['kasir ko do kilo pan patty', 'Qasir ko 2 kilo pan pattay'], _all,
        customers: _customers, suppliers: _suppliers);
    expect(c.kind, CmdKind.sale);
    expect(c.items.single.qty, 2);
  });

  test('commandWords: 2kg aur Urdu hindse', () {
    expect(commandWords('2kg cheeni'), ['2', 'kg', 'cheeni']);
    expect(commandWords('۳ کلو'), ['3', 'کلو']);
  });
}
