import 'package:ah_developer_kiryana_store/models/product.dart';
import 'package:ah_developer_kiryana_store/utils/barcode_match.dart';
import 'package:flutter_test/flutter_test.dart';

Product _p(String barcode, String name, {String tag = ''}) =>
    Product(barcode: barcode, name: name, category: 'General', searchTag: tag);

void main() {
  final items = [
    _p('P1001', 'Sugar 1kg', tag: 'cheeni 8964000123456'),
    _p('P1002', 'Ghee', tag: 'dalda,8961234567890'),
    _p('P1003', 'Soap 896'),
  ];

  test('sticker ka andruni ID', () {
    expect(findProductByScan(items, 'P1002')?.name, 'Ghee');
    expect(findProductByScan(items, '  P1001 ')?.name, 'Sugar 1kg');
  });

  test('Search Tag ka asal barcode (space / comma)', () {
    expect(findProductByScan(items, '8964000123456')?.name, 'Sugar 1kg');
    expect(findProductByScan(items, '8961234567890')?.name, 'Ghee');
  });

  test('adhoora ya naam ka hissa match nahi (ghalat item na aaye)', () {
    expect(findProductByScan(items, '896'), isNull);
    expect(findProductByScan(items, '89640001'), isNull);
    expect(findProductByScan(items, ''), isNull);
  });

  test('tag mein code jodna — dobara nahi', () {
    expect(addCodeToTag('', '123'), '123');
    expect(addCodeToTag('cheeni', '123'), 'cheeni 123');
    expect(addCodeToTag('cheeni 123', '123'), 'cheeni 123');
  });
}
