import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../utils/loc.dart';

/// Phone / tablet ke camera se barcode scan (Sale, Purchase, Item form).
/// PC par camera scan nahi — wahan USB / Bluetooth scanner seedha search box mein likh deta hai.
class BarcodeScan {
  BarcodeScan._();

  static bool get supported => !kIsWeb && (Platform.isAndroid || Platform.isIOS);

  /// Scanner kholo; pehla code mile to wapas (cancel => null).
  static Future<String?> scan(BuildContext context) {
    if (!supported) return Future.value(null);
    return Navigator.of(context).push<String>(MaterialPageRoute(builder: (_) => const _ScannerPage()));
  }

  /// Search box ke andar lagane wala camera button.
  static Widget? button(BuildContext context, void Function(String code) onCode) {
    if (!supported) return null;
    return IconButton(
      tooltip: Loc.t('Scan barcode', 'بارکوڈ اسکین'),
      icon: const Icon(Icons.qr_code_scanner),
      onPressed: () async {
        final code = await scan(context);
        if (code != null && code.trim().isNotEmpty) onCode(code.trim());
      },
    );
  }
}

class _ScannerPage extends StatefulWidget {
  const _ScannerPage();

  @override
  State<_ScannerPage> createState() => _ScannerPageState();
}

class _ScannerPageState extends State<_ScannerPage> {
  final _ctrl = MobileScannerController(detectionSpeed: DetectionSpeed.noDuplicates);
  bool _done = false;

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _onDetect(BarcodeCapture capture) {
    if (_done) return;
    for (final b in capture.barcodes) {
      final v = b.rawValue?.trim() ?? '';
      if (v.isNotEmpty) {
        _done = true;
        Navigator.of(context).pop(v);
        return;
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Text(Loc.t('Scan barcode', 'بارکوڈ اسکین کریں')),
        actions: [
          IconButton(
            tooltip: Loc.t('Light', 'لائٹ'),
            icon: const Icon(Icons.flashlight_on_outlined),
            onPressed: () => _ctrl.toggleTorch(),
          ),
        ],
      ),
      body: Stack(fit: StackFit.expand, children: [
        MobileScanner(
          controller: _ctrl,
          onDetect: _onDetect,
        ),
        Center(
          child: Container(
            width: 260,
            height: 150,
            decoration: BoxDecoration(
              border: Border.all(color: Colors.white, width: 2.5),
              borderRadius: BorderRadius.circular(14),
            ),
          ),
        ),
        Positioned(
          left: 16,
          right: 16,
          bottom: 32,
          child: Text(
            Loc.t('Hold the barcode inside the box', 'بارکوڈ کو ڈبے کے اندر رکھیں'),
            textAlign: TextAlign.center,
            style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w600),
          ),
        ),
      ]),
    );
  }
}
