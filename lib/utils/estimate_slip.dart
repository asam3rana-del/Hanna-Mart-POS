import '../db/estimate_repository.dart';
import '../models/customer_order.dart';
import 'slip_pdf_data.dart';

/// Estimate ka PDF (wahi premium slip jo bill / payment ke liye) — PURE, test ho sakta hai.
/// Upar "ESTIMATE", neeche saaf likha ke ye bill nahi: rate badal sakte hain, stock / khata par asar nahi.
const String estimateFooter = 'یہ صرف تخمینہ ہے، بل نہیں۔ ریٹ بدل سکتے ہیں۔';

SlipPdfData estimateSlipData(Estimate e, {String shopName = '', String shopPhone = ''}) {
  final t = e.totals;
  return SlipPdfData(
    title: 'ESTIMATE',
    shopName: shopName,
    shopPhone: shopPhone,
    partyName: e.customerName,
    meta: [
      SlipKv('Estimate no', e.number, bold: true),
      SlipKv('Date', slipDateTime(DateTime.fromMillisecondsSinceEpoch(e.createdAt))),
    ],
    blocks: [
      SlipBlock(
        headers: const ['Item', 'Qty', 'Rate', 'Amount'],
        weights: const [3.2, 1.3, 1.1, 1.3],
        rows: [
          for (final l in e.draft.lines)
            [l.itemName, '${slipQty(l.qty)}${l.unit.isEmpty ? '' : ' ${l.unit}'}', slipRate(l.unitPrice), slipMoney(l.amount)],
        ],
        lines: [
          if (t.discount > 0.009) ...[
            SlipKv('Subtotal', slipMoney(t.subtotal)),
            SlipKv('Discount', '- ${slipMoney(t.discount)}'),
          ],
          SlipKv('Estimated total', slipMoney(t.total), bold: true),
        ],
      ),
    ],
    footer: estimateFooter,
  );
}

/// PDF na ban sake to WhatsApp ke liye saada text (clipboard).
String estimateText(Estimate e, {String shopName = ''}) {
  final t = e.totals;
  final b = StringBuffer()
    ..writeln(shopName.trim().isEmpty ? 'ESTIMATE' : '${shopName.trim()} — ESTIMATE')
    ..writeln('${e.number} · ${slipDate(DateTime.fromMillisecondsSinceEpoch(e.createdAt))}');
  if (e.customerName.trim().isNotEmpty) b.writeln(e.customerName.trim());
  b.writeln();
  for (final l in e.draft.lines) {
    b.writeln('${l.itemName}  ${slipQty(l.qty)}${l.unit.isEmpty ? '' : ' ${l.unit}'} × ${slipRate(l.unitPrice)} = ${slipMoney(l.amount)}');
  }
  b.writeln();
  if (t.discount > 0.009) b.writeln('Discount: - ${slipMoney(t.discount)}');
  b
    ..writeln('Estimated total: ${slipMoney(t.total)}')
    ..write(estimateFooter);
  return b.toString();
}

// ---------------------------------------------------------------- ORDER (advance ke saath)

const String orderFooter = 'آرڈر کی رسید۔ سامان ملنے پر باقی رقم ادا کریں۔';

/// Order ki raseed: items, total, advance mila, baqi. PURE.
SlipPdfData orderSlipData(CustomerOrder o, {String shopName = '', String shopPhone = ''}) => SlipPdfData(
      title: 'ORDER',
      shopName: shopName,
      shopPhone: shopPhone,
      partyName: o.customerName,
      meta: [
        SlipKv('Order no', o.number, bold: true),
        SlipKv('Date', slipDateTime(DateTime.fromMillisecondsSinceEpoch(o.createdAt))),
        if (o.deliveryDate > 0) SlipKv('Delivery', slipDate(DateTime.fromMillisecondsSinceEpoch(o.deliveryDate))),
        if (o.note.isNotEmpty) SlipKv('Note', o.note),
      ],
      blocks: [
        SlipBlock(
          headers: const ['Item', 'Qty', 'Rate', 'Amount'],
          weights: const [3.2, 1.3, 1.1, 1.3],
          rows: [
            for (final l in o.draft.lines)
              [l.itemName, '${slipQty(l.qty)}${l.unit.isEmpty ? '' : ' ${l.unit}'}', slipRate(l.unitPrice), slipMoney(l.amount)],
          ],
          lines: [
            if (o.discount > 0.009) SlipKv('Discount', '- ${slipMoney(o.discount)}'),
            SlipKv('Order total', slipMoney(o.total)),
            SlipKv('Advance received', slipMoney(o.advance)),
            SlipKv('Remaining', slipMoney(o.remaining), bold: true),
          ],
        ),
      ],
      footer: orderFooter,
    );

String orderText(CustomerOrder o, {String shopName = ''}) {
  final b = StringBuffer()
    ..writeln(shopName.trim().isEmpty ? 'ORDER' : '${shopName.trim()} — ORDER')
    ..writeln('${o.number} · ${slipDate(DateTime.fromMillisecondsSinceEpoch(o.createdAt))}')
    ..writeln(o.customerName);
  if (o.deliveryDate > 0) b.writeln('Delivery: ${slipDate(DateTime.fromMillisecondsSinceEpoch(o.deliveryDate))}');
  b.writeln();
  for (final l in o.draft.lines) {
    b.writeln('${l.itemName}  ${slipQty(l.qty)}${l.unit.isEmpty ? '' : ' ${l.unit}'} × ${slipRate(l.unitPrice)} = ${slipMoney(l.amount)}');
  }
  b
    ..writeln()
    ..writeln('Order total: ${slipMoney(o.total)}')
    ..writeln('Advance received: ${slipMoney(o.advance)}')
    ..writeln('Remaining: ${slipMoney(o.remaining)}')
    ..write(orderFooter);
  return b.toString();
}
