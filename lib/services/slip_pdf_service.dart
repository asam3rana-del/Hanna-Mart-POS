import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/rendering.dart' show Rect;
import 'package:flutter/services.dart' show rootBundle;
import 'package:open_filex/open_filex.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:share_plus/share_plus.dart';

import '../db/user_repository.dart';
import 'payment_info.dart';
import '../utils/pdf_urdu.dart';
import '../utils/slip_pdf_data.dart';

/// [SlipPdfData] ko PDF bana kar share karta hai. Data/raqam sab `utils/slip_pdf_data.dart` mein pehle se
/// likhe hote hain — yahan sirf layout aur file hai. Urdu text `UrduPdf` (Noto Nastaliq tasveer) se chhapta hai.
class SlipPdfService {
  SlipPdfService._();

  // PREMIUM (Executive) rang: gehra navy, sona, haathi-daant (ivory) zameen. Text ka contrast safed par 4.5:1+.
  static const _navy = PdfColor.fromInt(0xFF0B1426);
  static const _line = PdfColor.fromInt(0xFFE8E1D0);
  static const _ivory = PdfColor.fromInt(0xFFFAF7F0);
  static const _goldLight = PdfColor.fromInt(0xFFE2C27D);
  static const _ink = 0xFF1E2433; // aam likhai
  static const _muted = 0xFF5F6675; // halki likhai (label)
  static const _goldInk = 0xFF8A6A1F; // safed par sunehri likhai (headings)

  static pw.Font? _urduFont;
  static pw.MemoryImage? _logo;
  static String _owner = '';

  /// Settings wali payment maloomat (har build par taza).
  static List<String> _payLines = const [];
  static bool _logoTried = false;

  /// Dukaan ka logo (assets/images/logo.png) — header mein. Na mile to chupchap nahi lagta.
  static Future<void> _loadLogo() async {
    if (_logoTried) return;
    _logoTried = true;
    try {
      _logo = pw.MemoryImage((await rootBundle.load('assets/images/logo.png')).buffer.asUint8List());
    } catch (_) {}
  }

  static Future<pw.Font?> _loadUrduFont() async {
    if (_urduFont != null) return _urduFont;
    for (final path in const [
      'assets/fonts/NotoNaskhArabic-Regular.ttf',
      'assets/fonts/UrduFallback.ttf',
    ]) {
      try {
        _urduFont = pw.Font.ttf(await rootBundle.load(path));
        return _urduFont;
      } catch (_) {}
    }
    return null;
  }

  /// Urdu ho to tasveer, warna aam pw.Text.
  static pw.Widget _text(String t, {double size = 10, bool bold = false, int argb = _ink, pw.TextAlign? align}) {
    final img = UrduPdf.widget(t, fontSize: size, argb: argb, bold: bold);
    if (img != null) return img;
    return pw.Text(
      t,
      textAlign: align,
      style: pw.TextStyle(fontSize: size, fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal, color: PdfColor.fromInt(argb)),
    );
  }

  static pw.Widget _kv(SlipKv k) {
    final argb = k.argb ?? _ink;
    return pw.Padding(
      padding: const pw.EdgeInsets.symmetric(vertical: 2.2),
      child: pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
        pw.Expanded(child: _text(k.label, size: 10.5, bold: k.bold, argb: k.bold ? argb : (k.argb ?? _muted))),
        pw.SizedBox(width: 8),
        _text(k.value, size: 10.5, bold: k.bold, argb: argb, align: pw.TextAlign.right),
      ]),
    );
  }

  /// Block ki AAKHRI bold line (jaise Net Balance / Total) — navy patti, safed label, sunehri raqam.
  static pw.Widget _grandKv(SlipKv k) {
    return pw.Container(
      margin: const pw.EdgeInsets.only(top: 5),
      padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: const pw.BoxDecoration(color: _navy, borderRadius: pw.BorderRadius.all(pw.Radius.circular(5))),
      child: pw.Row(children: [
        pw.Expanded(child: _text(k.label, size: 11.5, bold: true, argb: 0xFFFFFFFF)),
        pw.SizedBox(width: 8),
        _text(k.value, size: 12.5, bold: true, argb: 0xFFE2C27D, align: pw.TextAlign.right),
      ]),
    );
  }

  static pw.Widget _cell(String t, {required bool header, required bool right}) {
    final child = _text(t,
        size: header ? 9 : 9.5,
        bold: header,
        argb: header ? 0xFFE2C27D : _ink,
        align: right ? pw.TextAlign.right : pw.TextAlign.left);
    return pw.Padding(
      padding: pw.EdgeInsets.symmetric(horizontal: 5, vertical: header ? 5 : 3.5),
      child: pw.Align(alignment: right ? pw.Alignment.centerRight : pw.Alignment.centerLeft, child: child),
    );
  }

  /// Block ke hisse ALAG alag top-level widgets hain (Column mein nahi): MultiPage sirf `pw.Table` jaise spanning
  /// widgets ko page par tod sakta hai. Column mein lamba bill ek page mein nahi samata tha, MultiPage 500 page
  /// banane ki koshish karta raha aur RAM khatam ("Out of Memory").
  static List<pw.Widget> _block(SlipBlock b) {
    // Aakhri bold line (agar ho) => navy patti; baqi aam.
    final lastBold = b.lines.lastIndexWhere((k) => k.bold);
    return [
      pw.SizedBox(height: 12),
      if (b.heading != null && b.heading!.isNotEmpty)
        pw.Padding(
          padding: const pw.EdgeInsets.only(bottom: 5),
          child: pw.Row(children: [
            pw.Container(width: 3, height: 12, color: _gold),
            pw.SizedBox(width: 6),
            _text(b.heading!, size: 11.5, bold: true, argb: _goldInk),
          ]),
        ),
      if (b.hasTable)
        pw.Table(
          columnWidths: {
            for (var i = 0; i < b.headers.length; i++)
              i: pw.FlexColumnWidth(i < b.weights.length ? b.weights[i] : 1),
          },
          border: const pw.TableBorder(
            horizontalInside: pw.BorderSide(color: _line, width: 0.6),
            bottom: pw.BorderSide(color: _gold, width: 0.8),
          ),
          children: [
            pw.TableRow(
              repeat: true,
              decoration: const pw.BoxDecoration(color: _navy),
              children: [for (var i = 0; i < b.headers.length; i++) _cell(b.headers[i], header: true, right: i >= b.rightFrom)],
            ),
            for (var r = 0; r < b.rows.length; r++)
              pw.TableRow(
                // Zebra: har doosri line halki ivory — lamba bill aankh se aasani se parha jaye.
                decoration: r.isOdd ? const pw.BoxDecoration(color: _ivory) : null,
                children: [
                  for (var i = 0; i < b.headers.length; i++)
                    _cell(i < b.rows[r].length ? b.rows[r][i] : '', header: false, right: i >= b.rightFrom)
                ],
              ),
          ],
        ),
      if (b.lines.isNotEmpty) ...[
        if (b.hasTable) pw.SizedBox(height: 6),
        for (var i = 0; i < b.lines.length; i++) i == lastBold ? _grandKv(b.lines[i]) : _kv(b.lines[i]),
      ],
    ];
  }

  static const _gold = PdfColor.fromInt(0xFFC9A24A);

  /// PREMIUM header: navy patti (gol kone) — baayen dukaan (naam, malik sunehra, phone), daayen slip ka title
  /// sunehre harfon mein; neeche sunehri + navy patli lakeerein. Logo header mein NAHI (sirf watermark).
  static pw.Widget _header(SlipPdfData d) {
    final name = d.shopName.trim();
    final phone = d.shopPhone.trim();
    return pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: [
      pw.Container(
        padding: const pw.EdgeInsets.fromLTRB(14, 12, 14, 12),
        decoration: const pw.BoxDecoration(color: _navy, borderRadius: pw.BorderRadius.all(pw.Radius.circular(6))),
        child: pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.center, children: [
          pw.Expanded(
            child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
              if (name.isNotEmpty) _text(name, size: 16, bold: true, argb: 0xFFFFFFFF),
              if (_owner.isNotEmpty)
                pw.Padding(padding: const pw.EdgeInsets.only(top: 3), child: _text(_owner, size: 11, bold: true, argb: 0xFFE2C27D)),
              if (phone.isNotEmpty)
                pw.Padding(padding: const pw.EdgeInsets.only(top: 3), child: _text(phone, size: 10.5, argb: 0xFFD5DAE5)),
            ]),
          ),
          if (!slipHiddenTitles.contains(d.title)) ...[
          pw.SizedBox(width: 10),
          pw.Container(
            padding: const pw.EdgeInsets.symmetric(horizontal: 9, vertical: 5),
            decoration: pw.BoxDecoration(
              border: pw.Border.all(color: _goldLight, width: 0.8),
              borderRadius: const pw.BorderRadius.all(pw.Radius.circular(4)),
            ),
            child: pw.Text(d.title,
                style: pw.TextStyle(fontSize: 10.5, fontWeight: pw.FontWeight.bold, color: _goldLight, letterSpacing: 1.2)),
          ),
          ],
        ]),
      ),
      pw.SizedBox(height: 4),
      pw.Container(height: 1.4, color: _gold),
      pw.SizedBox(height: 1.2),
      pw.Container(height: 0.5, color: _navy),
    ]);
  }

  /// Party + meta (tareekh, bill no …) ek ivory card mein, sunehri patli lakeer ke saath.
  static pw.Widget _partyCard(SlipPdfData d) {
    final party = d.partyName.trim();
    return pw.Container(
      margin: const pw.EdgeInsets.only(top: 10),
      padding: const pw.EdgeInsets.fromLTRB(12, 9, 12, 9),
      decoration: pw.BoxDecoration(
        color: _ivory,
        border: pw.Border.all(color: _line, width: 0.8),
        borderRadius: const pw.BorderRadius.all(pw.Radius.circular(6)),
      ),
      child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: [
        if (party.isNotEmpty) ...[
          pw.Text('BILL TO', style: pw.TextStyle(fontSize: 8, color: PdfColor.fromInt(_muted), letterSpacing: 1.4)),
          pw.SizedBox(height: 2),
          _text(party, size: 13.5, bold: true, argb: 0xFF0B1426),
          if (d.meta.isNotEmpty) pw.Padding(padding: const pw.EdgeInsets.symmetric(vertical: 6), child: pw.Container(height: 0.6, color: _line)),
        ],
        for (final k in d.meta) _kv(k),
      ]),
    );
  }

  /// Har page: sunehri patla frame + beech mein logo ka bohat halka watermark — bill "asli / dukaan ka chhapa" lage.
  static pw.Widget _watermark(pw.Context ctx) {
    final logo = _logo;
    return pw.FullPage(
      ignoreMargins: true,
      child: pw.Container(
        margin: const pw.EdgeInsets.all(12),
        decoration: pw.BoxDecoration(border: pw.Border.all(color: _gold, width: 0.7)),
        child: logo == null
            ? null
            : pw.Center(child: pw.Opacity(opacity: 0.06, child: pw.Image(logo, width: 280, height: 280))),
      ),
    );
  }

  /// Supplier ki taraf ki slips par apni payment ki maloomat nahi chhapti.
  static const _noPayInfo = {'PURCHASE BILL', 'PAYMENT MADE', 'SUPPLIER STATEMENT'};

  static List<pw.Widget> _widgets(SlipPdfData d) => [
        _header(d),
        if (d.partyName.trim().isNotEmpty || d.meta.isNotEmpty) _partyCard(d),
        for (final b in d.blocks) ..._block(b),
        pw.SizedBox(height: 16),
        if (!_noPayInfo.contains(d.title) && _payLines.isNotEmpty)
          pw.Container(
            margin: const pw.EdgeInsets.only(bottom: 10),
            padding: const pw.EdgeInsets.symmetric(vertical: 6, horizontal: 10),
            decoration: pw.BoxDecoration(
              color: _ivory,
              border: pw.Border.all(color: _gold, width: 0.8),
              borderRadius: const pw.BorderRadius.all(pw.Radius.circular(6)),
            ),
            child: pw.Column(children: [
              for (var i = 0; i < _payLines.length; i++)
                pw.Padding(
                  padding: pw.EdgeInsets.only(top: i == 0 ? 0 : 3),
                  child: pw.Center(
                      child: _text(_payLines[i], size: i == 0 ? 12 : 11, bold: true, argb: i == 0 ? 0xFF0B1426 : _goldInk)),
                ),
            ]),
          ),
        pw.Container(height: 0.6, color: _line),
        pw.SizedBox(height: 6),
        if (d.footer.isNotEmpty) pw.Center(child: _text(d.footer, size: 11, bold: true, argb: _goldInk)),
        pw.SizedBox(height: 3),
        pw.Center(
          child: pw.Text(slipPoweredBy,
              style: pw.TextStyle(fontSize: 7.5, color: PdfColor.fromInt(_muted), letterSpacing: 1.6)),
        ),
      ];

  /// PDF bytes. RAM kam padne (ya koi bhi masla) par ek baar 2x chhoti Urdu tasveeron ke saath dobara koshish.
  static Future<Uint8List> build(SlipPdfData d) => buildMany([d]);

  /// Kai slips ek PDF mein (har slip nayi page se shuru).
  static Future<Uint8List> buildMany(List<SlipPdfData> ds) async {
    try {
      return await _build(ds);
    } catch (_) {
      UrduPdf.setLean(true);
      try {
        return await _build(ds);
      } finally {
        UrduPdf.setLean(false);
        UrduPdf.clearCache();
      }
    }
  }

  static Future<Uint8List> _build(List<SlipPdfData> ds) async {
    final urdu = await _loadUrduFont();
    await _loadLogo();
    try {
      _owner = (await UserRepository.instance.getSetting('shop_owner'))?.trim() ?? '';
    } catch (_) {
      _owner = '';
    }
    _payLines = slipPayInfoLinesFrom(await PaymentInfo.load());
    final doc = pw.Document(
      theme: pw.ThemeData.withFont(
        base: pw.Font.helvetica(),
        bold: pw.Font.helveticaBold(),
        fontFallback: urdu == null ? const [] : [urdu],
      ),
    );
    // Pass 1: Urdu text yaad karo -> tasveerein -> Pass 2: asli widgets.
    for (final d in ds) {
      _widgets(d);
    }
    await UrduPdf.flush();
    for (final d in ds) {
      final widgets = _widgets(d);
      doc.addPage(pw.MultiPage(
        pageTheme: pw.PageTheme(
          pageFormat: PdfPageFormat.a5,
          margin: const pw.EdgeInsets.fromLTRB(28, 30, 28, 30),
          buildBackground: _watermark,
        ),
        maxPages: 80, // bahut zyada page ban rahe hon to RAM khatam hone se pehle saaf error
        build: (ctx) => widgets,
      ));
    }
    final bytes = await doc.save();
    UrduPdf.clearCache(); // is slip ki tasveerein ab nahi chahiye
    return bytes;
  }

  /// PDF temp folder mein likh kar share sheet kholta hai. File ka path lautata hai.
  static Future<File> save(SlipPdfData d, {String? fileBase, String? fileName, DateTime? now}) =>
      _write(() => build(d), fileBase ?? (d.partyName.isNotEmpty ? '${d.title}_${d.partyName}' : d.title), now, fileName);

  /// Kai slips ek PDF file mein.
  static Future<File> saveMany(List<SlipPdfData> ds, {required String fileBase, String? fileName, DateTime? now}) =>
      _write(() => buildMany(ds), fileBase, now, fileName);

  /// [exactName] diya ho to wahi naam (waqt ke bina), warna `fileBase_tareekh_waqt.pdf`.
  static Future<File> _write(Future<Uint8List> Function() make, String base, DateTime? now, [String? exactName]) async {
    final bytes = await make();
    final dir = Directory(p.join((await getTemporaryDirectory()).path, 'slips'));
    if (!await dir.exists()) await dir.create(recursive: true);
    final name = exactName ?? slipFileName(base, now ?? DateTime.now());
    final f = File(p.join(dir.path, name));
    await f.writeAsBytes(bytes, flush: true);
    return f;
  }

  /// PDF ban chuki file ko share sheet mein kholta hai. [origin]: iPad par sheet kahan se khule.
  static Future<void> shareFile(File f, {String? subject, Rect? origin}) async {
    try {
      await Share.shareXFiles([XFile(f.path, mimeType: 'application/pdf')], subject: subject, sharePositionOrigin: origin);
    } catch (_) {
      // Share sheet na khule to PDF viewer mein kholo (wahan se save/share ho sakta hai).
      final r = await OpenFilex.open(f.path, type: 'application/pdf');
      if (r.type != ResultType.done) rethrow;
    }
  }

  static Future<void> share(SlipPdfData d, {String? fileBase}) async {
    final f = await save(d, fileBase: fileBase);
    await shareFile(f, subject: d.title);
  }
}
