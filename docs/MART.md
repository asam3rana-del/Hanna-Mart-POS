# Hanna Mart — kya naya hai (Hanna POS ke code par)

App: **Hanna Mart** · App ID `com.hannasolutions.mart` (Hanna POS ke saath alag install hoti hai) · Amber icon (shopping cart).
Windows: alag AppId + alag data folder (`%APPDATA%\Hanna Solutions\Hanna Mart`). Update file: `hanna-updates/hanna-mart.json`.

Dashboard > **Mart Tools**:

| Cheez | Kaun | Kya karti hai |
|---|---|---|
| Counter & Shift Close | sab | Is device (counter) ka naam; shift band karte waqt galla gin kar farq; admin/manager ko aaj ke sab counters |
| Offers & Schemes | admin/manager | % off (item / category / sab), Buy X get Y, bill par Rs off; tarikh ke saath. Retail bill par khud lagti hain |
| Loyalty Points | admin/manager (settings: admin) | Har Rs X par 1 point; Sale screen par "Use" se bill mein chhoot |
| Scale Items (kanda) | admin/manager | Khule items ko PLU number (Search Tag mein `plu12`) |
| Category Sale & Profit | admin/manager | Shoba-war sale, munafa, margin |
| Mart Settings | admin | Tez scan ON/OFF, kanda barcode ka format (prefix, PLU hindse, wazan / qiymat) |

Sale screen:
- **Tez scan** (default ON): barcode scan hote hi item 1 qty bill mein (dobara = +1), cursor wapas item par.
- **Kanda barcode** (EAN-13, `21 PPPPP VVVVV C`): PLU wala item apne wazan (kg) ya qiymat ke saath.
- Offers aur points Billing card mein alag line mein dikhte hain; save par bill ke Discount mein jud jate hain.

Sync: sab Mart data `app_settings` ki `mart:` keys mein (SyncQueueHelper.martKeyPrefix) — naya collection / rules nahi.
Counter = device (bill number ke aakhir ka tag). Loyalty points bills se hisaab hote hain (edit / wapsi par khud theek).

Tests: `test/mart_test.dart`, `test/mart_db_test.dart`, smoke: `test/smoke/screens_smoke_test.dart` (Mart screens).

Naye repo mein pehli dafa: Settings > Secrets mein `KEYSTORE_BASE64`, `KEYSTORE_PASSWORD`, `KEY_PASSWORD` (aur update publish ke liye
jo token Hanna POS repo mein hai) daalein — warna APK sign nahi hoga.
