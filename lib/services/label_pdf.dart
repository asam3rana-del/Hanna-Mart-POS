import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../models/product.dart';
import '../utils/pdf_urdu.dart';

/// Barcode / price sticker ka size.
enum LabelSize {
  /// Label printer ka roll, 50 x 25 mm (sab se aam).
  roll50x25,

  /// Chhota roll, 38 x 25 mm.
  roll38x25,

  /// A4 sticker sheet, 3 x 8 = 24 sticker (aam printer).
  a4Sheet,
}

class LabelJob {
  const LabelJob(this.product, this.copies, this.price);
  final Product product;
  final int copies;

  /// Sticker par likha rate (0 => rate nahi chhapta).
  final double price;
}

/// Kitne sticker banenge (copies jama). PURE — test mein.
int labelCount(List<LabelJob> jobs) => jobs.fold(0, (a, j) => a + (j.copies < 0 ? 0 : j.copies));

String labelPrice(double v) => v <= 0 ? '' : 'Rs ${v == v.roundToDouble() ? v.toInt() : v.toStringAsFixed(2)}';

/// Stickers ki PDF: Code-128 barcode (product ka andruni ID — Sale / Purchase mein scan karte hi wahi item),
/// naam (Urdu bhi), rate aur dukaan ka naam. Label printer ya A4 sheet dono.
Future<Uint8List> buildLabelsPdf(List<LabelJob> jobs, LabelSize size, {String shopName = ''}) async {
  final flat = <LabelJob>[for (final j in jobs) for (var i = 0; i < j.copies; i++) j];
  final small = size != LabelSize.a4Sheet; // 25mm roll
  final nameSize = small ? 7.5 : 9.0;

  pw.Widget sticker(LabelJob j, double w, double h) {
    final name = j.product.name.trim();
    final urdu = UrduPdf.widget(name, fontSize: nameSize, argb: 0xFF000000, bold: true);
    final price = labelPrice(j.price);
    return pw.Container(
      width: w,
      height: h,
      padding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 2),
      child: pw.Column(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        crossAxisAlignment: pw.CrossAxisAlignment.stretch,
        children: [
          if (shopName.trim().isNotEmpty)
            pw.Text(shopName.trim(),
                maxLines: 1, textAlign: pw.TextAlign.center, style: const pw.TextStyle(fontSize: 5.5)),
          pw.SizedBox(
            height: nameSize + 3,
            child: urdu ??
                pw.Text(name,
                    maxLines: 1,
                    textAlign: pw.TextAlign.center,
                    style: pw.TextStyle(fontSize: nameSize, fontWeight: pw.FontWeight.bold)),
          ),
          pw.Expanded(
            child: pw.Padding(
              padding: const pw.EdgeInsets.symmetric(vertical: 1),
              child: pw.BarcodeWidget(
                barcode: pw.Barcode.code128(),
                data: j.product.barcode,
                drawText: true,
                textStyle: const pw.TextStyle(fontSize: 5.5),
              ),
            ),
          ),
          if (price.isNotEmpty)
            pw.Text(price,
                textAlign: pw.TextAlign.center,
                style: pw.TextStyle(fontSize: small ? 9 : 11, fontWeight: pw.FontWeight.bold)),
        ],
      ),
    );
  }

  pw.Document build() {
    final doc = pw.Document(title: 'Hanna Mart stickers');
    if (size == LabelSize.a4Sheet) {
      const cols = 3, rows = 8;
      final margin = 8 * PdfPageFormat.mm;
      final w = (PdfPageFormat.a4.width - 2 * margin) / cols;
      final h = (PdfPageFormat.a4.height - 2 * margin) / rows;
      for (var start = 0; start < flat.length; start += cols * rows) {
        final page = flat.skip(start).take(cols * rows).toList();
        doc.addPage(pw.Page(
          pageFormat: PdfPageFormat.a4.copyWith(
              marginLeft: margin, marginRight: margin, marginTop: margin, marginBottom: margin),
          build: (_) => pw.Wrap(children: [
            for (final j in page)
              pw.Container(
                decoration: pw.BoxDecoration(border: pw.Border.all(color: PdfColors.grey400, width: 0.3)),
                child: sticker(j, w, h),
              ),
          ]),
        ));
      }
    } else {
      final w = (size == LabelSize.roll50x25 ? 50 : 38) * PdfPageFormat.mm;
      final h = 25 * PdfPageFormat.mm;
      final fmt = PdfPageFormat(w, h, marginAll: 0);
      for (final j in flat) {
        doc.addPage(pw.Page(pageFormat: fmt, build: (_) => sticker(j, w, h)));
      }
    }
    return doc;
  }

  // Do pass: pehle Urdu naam yaad karo, tasveer banao, phir asal PDF (lib/utils/pdf_urdu.dart).
  for (final j in jobs) {
    UrduPdf.widget(j.product.name.trim(), fontSize: nameSize, argb: 0xFF000000, bold: true);
  }
  await UrduPdf.flush();
  return build().save();
}
