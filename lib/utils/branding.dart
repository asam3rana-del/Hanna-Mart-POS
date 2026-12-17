import '../app_info.dart';

/// Har bahar jaane wali cheez (bill text, thermal receipt, PDF, slip, daily bill, daily report) ke AAKHIR mein
/// ek hi branding: "Powered by Hanna Solutions" + 03006296815 (AppInfo se — ek jagah badlo, sab jagah badle).
const String poweredByText = 'Powered by ${AppInfo.business}';
const String poweredByPhone = AppInfo.supportPhone;

/// Ek line (PDF / WhatsApp report). `|` — PDF ke default font mein har harf maujood.
const String poweredByLine = '$poweredByText  |  $poweredByPhone';
