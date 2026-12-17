import 'package:ah_developer_kiryana_store/models/product.dart';
import 'package:ah_developer_kiryana_store/services/label_pdf.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const a = Product(barcode: 'P1733000000001', name: 'Sugar 1kg', salePrice: 150);
  const b = Product(barcode: 'P1733000000002', name: 'Ghee', salePrice: 520.5);

  test('sticker ginti aur rate', () {
    expect(labelCount(const [LabelJob(a, 3, 150), LabelJob(b, 2, 0), LabelJob(b, -1, 0)]), 5);
    expect(labelPrice(150), 'Rs 150');
    expect(labelPrice(520.5), 'Rs 520.50');
    expect(labelPrice(0), '');
  });

  for (final size in LabelSize.values) {
    test('PDF banti hai: $size', () async {
      final bytes = await buildLabelsPdf(const [LabelJob(a, 2, 150), LabelJob(b, 1, 520.5)], size, shopName: 'Test Store');
      expect(bytes.length, greaterThan(500));
      expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
    });
  }
}
