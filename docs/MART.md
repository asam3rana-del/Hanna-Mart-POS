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

## WiFi Server (counters dukaan ke WiFi par)

Mart Tools > **WiFi Server** (admin). Ek PC "main server", baqi counters isi se sync — internet ke baghair bhi.

1. Main PC (jo sara din on rahe): Branch Code set ho > **Make this PC the main server**. Windows "Allow access" poochhe to Allow.
   Screen par **Server IP** aur **Password** aate hain.
2. Har counter (PC ya phone, usi WiFi par): **Find server on this WiFi** (ya IP likhein) + Password > **Connect**.
   Counter ko Firebase / Device ID approval nahi chahiye; Branch Code server se khud aata hai.
3. Counters har 20 second sync karte hain (naya bill / stock foran doosre counter par).
4. Main PC par internet ho aur Cloud Sync Setup bhi ho to **Relay** har minute sab kuch cloud par bhejta hai aur cloud par
   kisi aur ne (malik ka phone) badla ho to wapas le aata hai. Internet na ho to baad mein.

Kaise: main PC Firestore REST ka chhota sa hissa khud chalata hai (`lib/lan/lan_server.dart`, data `hanna_lan_store.db`).
Counters ka sync code wahi `RestSyncApi` / `FirestoreRest` hai, bas pata `http://<main PC>:8787`. Is liye stock increment,
last-write-wins, tombstone sab cloud jaisa. Tests: `test/lan_sync_test.dart` (do counters + nakli cloud).

Hadd: main PC band ho to counters apna kaam save karte rehte hain aur PC on hote hi mila dete hain. Cloud aur WiFi dono par
ek hi cheez ek saath badli ho to jis ka waqt (updatedAt) naya wo rehta hai.
