# December 2026 — assessment ke baad tabdeeliyan

## Hataya
- `month_cleanup_screen`, `stock_rebuild_screen` (+ un ki repositories) — app mein kahin se nahi khulti thin.
- Bill Scan ke bache hue parser / match files aur tests. Sab `.import-delete.txt` mein (Import zip repo se mitata hai).
- Cloud staff login **rakha** gaya.

## Extra tools on / off
Settings → **Extra tools** (Admin / Manager): Qist, Amanat / Qarz, Dukaan Kiraya, Workers, Bijli Bills, Zakat,
Shell Ledger. OFF = sirf menu / button chhupta hai, **data nahi mitta**. Default sab ON. Har device ki apni setting.
File: `lib/services/extra_tools.dart`.

## Camera se barcode scan (phone / tablet)
- Sale, Purchase ke item box mein 📷 button; Item form ke **Search Tag** mein bhi (company ka barcode tag mein jud jata hai).
- Product ka `barcode` app ka andruni ID hai (`P1733…`) — wahi sticker par chhapta hai. Company ka asal barcode
  (EAN) Search Tag mein. Scan: pehle andruni ID, phir Search Tag ka poora lafz (adhoora match nahi).
- USB / Bluetooth scanner (PC bhi): sticker ka ID ya tag wala barcode likh kar Enter — wahi item.
- Package `mobile_scanner`; Android par "unbundled" model (Google Play services) — APK mein ML model nahi
  (`tools/android_fix.sh`). PC par camera button nahi dikhta.

## Barcode / price stickers
Items → **Stickers**: items chuno, copies, size (label 50×25, 38×25 ya A4 sheet 24), rate (sale / wholesale / nahi),
dukaan ka naam. Print / PDF (Windows printer, Android print). File: `lib/services/label_pdf.dart`.

## Expiry / Claim wapsi
Items → **Expiry Claim** (ya Expiry Report → Claims). Admin / Manager (`stock_adjustment` ijazat).
1. **Naya claim**: item, expire miqdaar (sab se chhoti unit), supplier, katoti %. Stock se nikal jata hai
   (Stock Ledger `DAMAGE`, reference `claim:<id>`). Dikhta hai: qeemat, katoti, kitna milna hai.
2. **Settle** jab supplier de:
   - **Maal** — naya maal stock mein wapas (`ADJUSTMENT`).
   - **Paise** — raqam; chahein to Cash & Bank mein "Cash IN" (income nahi, kyun ke expire maal ka nuqsan bhi
     munafa se nahi kata tha).
   - **Kuch nahi** — poori qeemat nuqsan.
3. Upar: baqi claims aur un ki raqam, mukammal claims ka asal nuqsan.
Naya table / migration nahi — sab `stock_movements` mein (pehle se sync hota hai). Supplier ke khate (balance) ko
ye khud nahi chhedta; agar supplier agle bill mein kaat de to wo bill hi kam raqam ka banega.

## Report muqabla
Din / Hafta / Mahina report mein sale, kharcha, munafa ke neeche ▲/▼ % (pichle din / hafte / mahine se),
WhatsApp text mein bhi.

## Tests
`test/extra_tools_test.dart`, `test/barcode_match_test.dart`, `test/label_pdf_test.dart`,
`test/expiry_claim_test.dart`, `test/expiry_claim_integration_test.dart` (asal DB), `test/daily_report_test.dart`.

## Qist hata di
Qist (installment) Hanna POS se poori hata di — party card ka "Qist" button, qist sheet, Wasooli / Collection
Autopilot mein qist ki tareekh. Ye Hanna Installment ka kaam hai. Purane customers ka `qistPlan` data database
mein pada rehta hai (column / sync nahi chheda, koi migration nahi) — kisi screen par istemal nahi hota.

## Sale / Purchase screens chhote hisson mein (sirf jagah badli)
| File | Kya hai |
|---|---|
| `sale_screen.dart` (~1,240 lines) | state, load, draft, item entry, save, build |
| `sale_screen_dialogs.dart` | return / delete / print / credit / quick sale / hold-recall / due date / split payment / naya customer |
| `sale_screen_ui.dart` | header, customer, item entry, lines, totals, save bar |
| `purchase_screen.dart` (~1,060 lines) | state, draft, item entry, save, delete, build |
| `purchase_screen_dialogs.dart` | naya product, split payment, confirm |
| `purchase_screen_ui.dart` | header, cards, supplier, item entry, lines, totals, save bar |

Dart `part` files + private `extension` (ek hi library — private fields wahi). Code **ek lafz nahi badla**,
sirf `setState(` => `_set(` (extension `@protected` setState seedha nahi bula sakti; `_set` wahi setState chalata hai,
sale ka draft-save bhi). Purchase ke `_kBlue` / `_kGreen` rang class se top-level par (extension static nahi dekh sakti).
Script se check kiya: moved code + baqi code = asal file (sirf upar wali tabdeeli).

## Stock nuqsan munafe mein (pehle nahi tha)
- Reports ka P&L, Din / Hafta / Mahina report aur Balance Sheet ka "Net Profit" ab **stock nuqsan** ghatate hain:
  `DAMAGE` (Stock Adjustment "Damage" + Expiry Claim) ki lagat − claim wapsi (wapas maal ki lagat + mile paise).
- Claim ek mahine, wapsi agle mahine => agle mahine "(+) Claim recovery".
- Recount wali "Correction" shamil nahi (ginti ki ghalti, nuqsan nahi).
- File: `lib/db/stock_loss.dart`; `ProfitLoss.stockLoss`. Purana P&L code (`buildProfitLoss` bina stockLoss) waisa hi.
- Balance Sheet ka "Capital" balancing figure hai — is liye totals barabar rehte hain, ab munafa asal hai.

## Khata adjustment (bina cash)
Party ka khata → ⋮ / menu → **Bakaya adjust karein (bina cash)** (sirf Admin).
- **Kam karein**: customer ko rayat / credit note, supplier ne claim ke paise bill mein kaat diye, supplier ki rayat.
- **Barhayein**: purana hisaab ya charge jo kisi bill mein nahi.
- Sirf party ka balance badalta hai — **galla, bank, bill kuch nahi**. `payments` row, `method = 'adjustment'`,
  reference `manual-adj-…` (orphan cleanup nahi chhedta). Sync payment ki tarah.
- Payments Report, aaj ki wasooli (Wasooli / Autopilot) aur Din ki report ki "wasooli" mein **nahi** ginta.
- Edit nahi (delete kar ke nayi) — delete Recycle Bin mein, balance wapas.
- Expiry Claim → Settle → Paise: supplier ne bill mein kaata ho to "Cash & Bank" ka tick hatayein aur supplier ke
  khate mein adjustment karein.

Tests: `test/stock_loss_test.dart`, `test/party_adjustment_test.dart` (asal DB), `test/expiry_claim_integration_test.dart`.

## CI mazbooti (workflows — `.github/workflows/` mein haath se upload)
- **import-zip.yml**: commit GitHub ki asal Actions-bot pehchaan se (`github-actions[bot]`); push 3 dafa koshish
  (15 / 30 sec ruk kar); `pubspec.lock` hamesha artifact "pubspec-lock" mein bhi (push na ho to haath se upload).
- **Node 24**: purane actions naye kiye — checkout v5, setup-java v5, setup-node v6, setup-python v6,
  upload/download-artifact v7 (sab workflows). "Node.js 20 is deprecated" warning khatam.
- **iOS build** ab sirf "Run workflow" mein **build_ios** tick par (Mac ke minute mehnge; push / import par nahi).
- **Smoke tests** (`test/smoke/`, tag `smoke`, `dart_test.yaml`): Sale, Purchase, Expiry Claim, Stickers aur
  Din/Hafta/Mahina report asal DB par khulti hain. Pehle alag na rokne wala qadam tha; ab
  **gate** hai (`continue-on-error` hata diya) — smoke fail => build / release ruk jati hai.

## Mazeed tests (2026-12-01 raat)
- **Update download** ka asal kaam `lib/services/resumable_download.dart` mein alag (UI se azad); `AppUpdate`
  wahi chalata hai — rawaiyya wahi. `test/resumable_download_test.dart` asal local HTTP server par: seedha
  download, net beech mein toote to `.part` bachna aur agli dafa `Range` se aage, redirect ke baad bhi Range,
  server Range na maane, `.part` pehle hi poori (416), poori file pehle se (koi request nahi), ghalat sha, cancel.
- **Smoke** (`test/smoke/screens_smoke_test.dart`) ab 20 screens / sizes: Sale + Purchase chhote phone (360dp)
  aur tablet par bhi; Items, Reports, Parties, Customer ka khata, Cash, Expense, Stock / Low stock / Expiry
  report, Wasooli, Day book, Payments, Amanat.
- Dono `smoke` tag mein — ab build ka **gate** (fail => build rukti hai).

## Baqi assessment items (2026-12-01 raat)
- **Error log** (`lib/services/error_log.dart`): jo ghaltiyan pehle chupke se nigli jati thin ab darj — khud-ba-khud
  backup fail (BackupHelper.lastError), backup scheduler, background (WorkManager) kaam, VACUUM fallback, PC
  backup copy. "App crashed" dialog nahi; Dashboard khulne par Cloud Sync ho to developer ko (crash_reports).
  Settings (Admin) > About ke neeche **Error log** — dekhein / WhatsApp / saaf.
- **CI**: `flutter analyze` ka output save; Summary mein "Analyzer: N warnings" + list (build nahi rukta). Saaf hone
  ke baad `--no-fatal-warnings` hata diya — ab warning bhi build rokti hai (infos theek). (`set -o pipefail` — analyze ka error ab bhi build rokta hai.)
- **Kam stock => order list**: Low Stock / Stock report > "Order list (WhatsApp)" (Admin / Manager). Har item us
  supplier ke paas jis se aakhri dafa liya; mashwara qty = reorder level ka dugna − stock; supplier ka phone ho to
  seedha WhatsApp, warna Share / Copy. `lib/db/reorder_list_repository.dart`.
- **Extra tools pehli dafa**: purani dukaan (koi sale / item) => sab ON (kuch nahi badla); nayi install => sirf jin
  ka data ho (backup restore) ON, baqi OFF. Ek dafa faisla, phir Settings se jaise chahein.
- **Abhi nahi (jaan boojh kar)**: `sqlite3_flutter_libs` ka naya tareeqa (database ki bunyaad — alag, test ke saath);
  batch-wise expiry (DB badalta hai — alag kaam).

## 2026-12-05 tak naye kaam
- **Returns bill par**: pura asal bill, neeche return lines, phir baqaya. Return ki unit / factor ab return ke
  saath save (DB v42 `returns.unit`, `lineFactor`) — "10 ctn" wali ghalti khatam. Print / PDF / WhatsApp sab mein.
- **Barcode**: Sale / Purchase mein lagatar scan (wohi item => qty +1); Add Item mein barcode scan.
- **Zyada raqam purane hisaab mein**: Sale / Purchase par bill se zyada di gayi raqam poochh kar party ke purane
  baqaye mein general payment (usi transaction mein, reference `INV-old`).
- **Naam-war khata** (DB v39 `sales.forWhom`, v40 `customers.subAccounts`): sirf jin customers par ON ho (cook /
  caterer); har bill par "kis ke liye" naam; payment naam-war bill par lagti hai; naam-war statement / receipt.
- **Wasooli**: aaj ki list (baqi / ho gayi / sab), progress, "Shuru karein" ek-ek party, agli tareekh date picker,
  shaam ki report WhatsApp.
- **Payments**: party list baqaye ke hisaab se; "Lene hain / Dene hain" alag filter.
- **Zakat**: Zakat category ke kharche bhi "paid so far" mein.
- **Raqam** har jagah "Rs 1,210" (`lib/utils/money_format.dart`).
- **Speed**: DB v41 — 10 index (sales / payments / stock_movements / sync_queue wagaira).
- **Sync hifazat**: doosre device se DELETE aaye aur yahan edit abhi upload na hua ho => payment, bijli bill aur
  mazdoor ab chupke se nahi mitte; local copy rehti hai + Audit mein `sync_conflict` (sale / purchase jaisa).
- **Stock milan**: pehle se maujood "Stock Taking" (Items) ab Reports mein bhi ("Stock Count (Milan)") — gin kar
  likhein, farq aur raqam ka asar dikhe, save par `STOCK_TAKE` ledger + audit.
- **Stock nuqsan report**: har damage / adjustment par us waqt ka unit factor save (DB v43
  `stock_movements.factor`) — baad mein packing badle to purani report nahi badalti.
- **Privacy policy**: bill scan (OCR) hata diya gaya tha — ab sirf barcode scan aur party photo likha.

## Premium (Executive) look — 2026-12-06
- **Teesri theme "Premium"** (`ThemeManager.premium`): gehra navy-kala zameen, champagne gold (`#E2C27D`)
  lakeerein / icon / filled buttons (gehri likhai), narm chips. Settings > Appearance: Light / Dark / Premium.
  Naye install aur jin ka Dark mode band tha => Premium khud; Dark wale Dark hi rehte hain (`resolveMode`).
  `isDark` ab bhi chalta hai (Dark + Premium = true) — purana code wahi. Contrast test: `test/theme_mode_test.dart`.
- **Naya phone Dashboard** (`lib/screens/dashboard_home.dart`): salaam + dukaan + tareekh; search; "Aaj ka hisaab" —
  Aaj ki kul sale (bills, cash, kal se %), Munafa (sirf Admin), Lene hain, Dene hain. Raqam default **chhupi**
  ("Rs ••••"), card tap => dikhe / phir chhupe, "Sab dikhao". Settings > Appearance > "Dashboard par raqam chhupi
  rahe" (band => sab dikhe, tap => us ki screen). Bara "Nayi Sale" (lamba dabana = Quick Sale); Wasooli chhoti patti
  (tap => poora card); 8 kaam + "Mazeed" sheet (Daily Bills, Amanat, Backup, Day book, Daily Report, Logout).
  Kam stock aur Wasooli par ginti. PC (Windows) layout wahi, sirf naye rang.
- Smoke: Sale / Reports / Customer khata Premium theme mein bhi.
- 2026-12-06 (2): "Aaj ka hisaab" mein Munafa / Lene / Dene ab **upar**, Aaj ki sale neeche. **Daily Report**
  grid mein (9 tiles: Purchase, Raqam mili, Raqam di, Wasooli, Khata, Items, Daily Report, Kam stock, Reports);
  "Mazeed" ab grid ke neeche poori chaurai ka button.
- 2026-12-06 (3): Sale ka % (kal / pichle arse se) ab **nahi** dikhta — Dashboard sale card, Daily Report screen aur
  WhatsApp report; munafa / kharche ka % wese hi. **Customer / Supplier edit ek tap**: Customers & Suppliers list
  mein har card par ✏️ (aur lamba dabana) => seedha poora edit dialog (`editPartyById`, edit_party_dialog.dart).
- 2026-12-06 (4) **Premium receipts**:
  - Text (WhatsApp / Copy, `bill_text.dart`): `✦ Dukaan ✦`, phone, `═` bhaari / `─` halki lakeerein, title
    (SALE INVOICE / PURCHASE BILL / SALE RETURN …) do bhaari lakeeron ke beech, TOTAL / NET BILL apni `═` patti mein
    ("Rs …"), neeche shukriya + "— Hanna POS —". Labels wahi. WhatsApp par POORA bill ``` (monospace) mein
    (`whatsAppMono`) — columns seedhe. Har line 32 harf (test).
  - PDF (`slip_pdf_service.dart`, sab slips): navy header patti (dukaan safed, malik sunehra, title sunehre kinare
    mein), party + meta ivory card ("BILL TO"), table header navy + sunehri likhai, zebra lines, aakhri bold raqam
    (Net Balance / Total) navy patti mein sunehri, payment info ivory + sunehra kinara, page par patla sunehra frame
    + halka logo watermark, neeche "Hanna POS". Data (`slip_pdf_data.dart`) wahi.
- 2026-12-06 (5) **Maal milao + Baad mein dena** (DB v44 `sale_items.laterQty`):
  - `PackCheckScreen` (Bill Preview > "Maal milao", Sale History bill khol kar): har item tick (tap) ya barcode scan;
    "9 / 12", baqi upar laal. Scan: bill mein na ho => "Ye item bill mein nahi!", poori qty ho chuki => "Ziada!".
    Tick is device par yaad (aakhri 30 bills). Logic PURE: `lib/models/pack_check.dart`.
  - Line ko lamba dabayein / ⏱ => "Baad mein dena" (kitni qty abhi nahi di). `LaterGoodsRepository` — sale dobara
    sync; sale edit par yaad rehta hai (barcode|unit), partial return par line se ziada nahi.
  - `LaterGoodsScreen` "Baqi maal — dena hai": customer-war, "De diya" (poora) / lamba daba kar kuch hissa.
    Customer khata par amber tile, Dashboard par amber patti + Mazeed mein "Baqi maal".
- 2026-12-06 (6) "Baad mein dena" **bill par bhi**: `BillDoc.later` (`BillLater`) — WhatsApp text ("BAAD MEIN DENA
  (abhi nahi diya)" + `* item  qty unit`), thermal receipt (footer se pehle), PDF (alag table). Raqam par asar nahi.
  Bill Preview khud load karta hai; "Maal milao" se wapas aane par foran naya. Khata ki slip share mein bhi.
  Test: `test/bill_later_test.dart`.
- 2026-12-06 (7) Bahar se aaye zip (Hanna-POS-Complete_1) ki tabdeeliyan shamil: PDF par payment ki maloomat ab
  Settings > "Payment details" (`payment_info`, sync) se — khali ho to dabba nahi (`slipPayInfoLinesFrom`, max 4
  lines); "DAILY BILL" title header mein nahi (`slipHiddenTitles`); neeche "Powered by Hanna Solutions";
  Dashboard grid mein Reports ki jagah Daily Bills (Reports ab Mazeed mein); `analysis_options` mein `build/**`;
  `pubspec.lock` mein mobile_scanner.
- 2026-12-06 (8):
  - **Zakat**: ek mahine mein kai payments — mahine ke card mein us ki har payment ki line + "Aur ada karein"
    (tareekh usi mahine mein; `zakatPaymentsInMonth`, `zakatMonthPayDate`). "Save & Pay" poora ho chuke mahine par
    raqam khali chhorta hai.
  - **Daily bill text** baqi bills jaisa premium (`dailyBillText` -> `ReceiptFmt`): ✦ dukaan ✦, DAILY BILL, items,
    "Today's balance" `═` patti; WhatsApp par poora monospace.
  - **Branding** (`lib/utils/branding.dart`, AppInfo se): har bahar jaane wali cheez ke aakhir mein "Powered by
    Hanna Solutions" + 03006296815 — sale / purchase / return / daily bill text, payment slip, thermal receipt,
    PDF (`slipPoweredBy`), Daily Report WhatsApp ("— Hanna POS" hata). Reminders mein nahi.
  - **Settings saaf**: upar screens ki lambi list => chhoti grid (4 / 6 khaane); License ke ilawa har card band
    (tap se khule) — Extra tools samet; groups: Dukaan aur Bill / Login aur Hifazat / Print, Backup aur Sync / App
    / Admin.
- 2026-12-06 (9) **Crash fix** (Settings): "type 'bool' is not a subtype of type 'double?'" (ScrollPosition.
  restoreScrollOffset) — band/khulne wale card ki `PageStorageKey` par ExpansionTile bool likhta tha aur andar ka
  TextField ussi chaabi se scroll offset parhta tha. Ab `ValueKey`. App mein koi aur PageStorageKey nahi.
- 2026-12-06 (10) **Return undo hifazat** (bahar ke review ka sahi nukta): return ke FORAN baad bill ka karobari nishan
  (`ReturnUndoRepository.billFingerprint`: bill status / raqam, items, payments — serverId / dirty / updatedAt nahi)
  snapshot mein. Undo par nishan na mile (beech mein payment / edit / doosre device se sync) => `ReturnUndoBlocked`,
  kuch nahi badalta. Purane snapshot (nishan nahi) pehle jaise. Test: `test/return_undo_guard_test.dart`.
- 2026-12-06 (11) **Live Firestore rules check**: live = PURANI device-roles (196 lines). Kami: (1) `branch_sync`
  heartbeat nahi => har sync poori pull (ziada reads), (2) role spelling ("Cashier " / "casher") = poori ijazat.
  Wajah: `tools/deploy_rules_live.sh` mein rules ki purani copy. Ab script == `firebase/firestore.device-roles.rules`
  (test: `test/rules_deploy_script_test.dart`). Dobara publish karna hai.
- 2026-12-06 (12):
  - **Dashboard**: Aaj ki sale ka bara card hata — ab Lene / Dene jaisa chhota card ("Aaj ki sale · bills"); **Munafa
    Dashboard se khatam**.
  - **Daily Report saada** (`dailyReportLines`, screen + WhatsApp dono): Sale, Udhaar diya, Wasooli, (wapsi),
    Khareed, Supplier ko diya, Kharcha, (nuqsan), Cash aaya / gaya / **bacha**, **Munafa** — ek card, % muqabla /
    gross / "sale par cash" / "udhaar khareed" nahi. Top items 5.
  - **Sync fail recovery tests** (`two_device_sync_test`, test_migration copy bhi): pull se pehle net gaya
    (checkpoint wahi, agli sync sab lati hai), beech mein net gaya (baqi retry 0, double nahi), kharab entry baqi ko
    nahi rokti aur 10 ke baad stuck.
  - **Supplier Performance** (Reports > Party, `supplier_performance_repository.dart`): khareed, bills, ausat,
    wapsi %, rate ka rujhan (pehli -> aakhri, chhoti unit par), sasta kitne items par (2+ supplier wale), aakhri
    khareed, dena baqi; 3 / 6 / 12 mahine / sab. Test: `test/supplier_performance_test.dart` + smoke.
- 2026-12-08 **Assessment qadam 1 + 2** (Daily Bill aur customer balance ka hisaab BILKUL wahi — formula nahi chhua):
  - **Raftaar** (`lib/db/read_scope.dart`): `ReadScope.run` — ek "parhne ke daur" mein mehnge hisaab ek dafa
    (Zone value, global cache NAHI — daur khatam => taza). `PartyRepository.ledgers` aur
    `DueRemindersRepository.dueSales` memo. Dashboard refresh: pehle customers ka poora ledger ~4 dafa aur dueSales
    3 dafa, ek ke baad ek => ab ek dafa, sab hisse SATH SATH (`Future`s; har hissa apni ghalti alag, pehle jaisa).
    `loadParties` (Customers & Suppliers) aur `WasooliRepository.load` bhi apne daur mein.
  - **Hisaab cross-check test** (`test/ledger_consistency_test.dart`): khata (live ledger + opening + stuck) ==
    bill ka "pichhla baqaya" + bill == Daily Bill + stuck (Daily Bill mein stuck jaan kar nahi); wapas bill aur
    bill-se-juri payment ka qaida teeno mein. ReadScope ke andar / baad wahi number. `test/read_scope_test.dart`.
  - **Roz ka drift check** (Admin): Dashboard refresh mein `recalculateBalances(dryRun: true)` (isi daur ka ledger,
    muft) — farq ho to coral patti "Hisaab check: N party" + "Theek karein".
  - `lib/db` ke `catch (_) {}`: paisa save karne wala koi nahi (sync trigger / audit / tashkhees). Audit
    (cost check) aur stock milan se pehle ki sync ki ghalti ab `ErrorLog.note`.
  - Jaan kar NAHI kiya: save par paise tak rounding (purane number thore badal sakte the) aur stored balance ko ek
    function (11 files; screens pehle hi ledger se dikhati hain, drift patti kaafi).
- 2026-12-08 **Assessment qadam 3 (saada)**:
  - **Galla** (`lib/screens/galla_screen.dart`): Cash In/Out | Register | Day book ek screen, neeche tab (har tab
    purani PURI screen, tab pehli dafa khulne par banti hai). Ijazat wahi (`cash_register`; Day book sab). Dashboard
    "Day book" => "Galla"; PC sidebar "Day book" + "Cash & Bank" => ek "Galla" (Ctrl+B wahi); Customers "+" menu
    aur Settings ka "Cash & Bank" => Galla (Cash tab).
  - **Items**: upar 11 tak buttons => 4: Rate tools (5), Stickers, Stock theek karein (gin-ti, adjust, expiry
    claim, audit), Cost theek karein (3) — har group neeche chhoti list, har tool ke saath ek line wazahat.
  - Jaan kar rehne diya: `PartyScreen` (sirf "Nayi party" / maintenance, list nahi); Wasooli pehle hi ek page +
    "Mazeed" (Aging / Display / Bill-war).

### 2026-12-08 — Step 3 (b): Reports saaf
- Reports se 3 *tools* hataye (report nahi the, doosri jagah maujood): Stock Audit + Stock Count (Milan) → Items > "Fix stock"; Due Date Reminders → Wasooli.
- Baqi 15 reports lambi list ki jagah group-war **grid** mein (phone 2, tablet 3, bari screen 4 khane): icon + naam + ek line wazahat. Groups: Sale & purchase · Parties · Stock · Financial. Daily report upar wese hi.
- Permission checks wese hi; khali group nazar nahi aata. Unused imports (stock_audit/stock_taking/due_reminders) hataye.

### 2026-12-08 — Step 4 (a): Design system
- Naya `lib/widgets/app_ui.dart`:
  - `AppText` — sirf 6 font size (11.5 / 12.5 / 14 / 16 / 19 / 26).
  - `AppTone` — kaam ke rang (good / bad / warn / info / special / neutral) theme se; `AppTone.whatsApp`, `AppTone.pdf` brand rang.
  - `AppToast.show / success / error` — pichla paigham hata kar, band screen par kuch nahi, error par laal nishan.
  - `AppDialogs.confirm` — ek shakal ka "Pakka?" dialog, khatarnak kaam par laal button, lamba paigham scroll.
- 11 screens ke apne `_toast` ab `AppToast` (later goods, khata ×2, party dashboard, purchase, bill preview, daily bills ×2, stock audit, stock adjustment, parties, workers).
- Parties / Workers / Stock Audit ke `_confirm` ab `AppDialogs.confirm` (delete / undo par laal).
- **Wasooli (3 screens) theme par:** safed card, gehra grey text aur fixed hare/laal/neele rang Premium/Dark theme mein ajeeb lagte the (safed dabbe; search box mein likhai ghaib). Ab sab `AppTone` / palette se. Upar ki navy patti wese hi.
- Bill Preview: column heading ka rang theme se; WhatsApp/PDF rang `AppTone`. Khata ke WhatsApp/PDF icon bhi.
- Test: `test/app_ui_test.dart` — teeno themes mein har tone ka contrast (card par, chip par, bhara button) ≥ 3:1; Wasooli files mein purane fixed rang wapas na aayen; toast aur confirm.
- Daily Bill aur customer balance ke numbers / formulas bilkul nahi chhede.

### 2026-12-08 — Step 4 (b): Sirf 2 theme (dono Premium) + baqi rang + font seerhi
- **Theme:** "Premium" alag option khatam. Settings > Appearance mein sirf **Light** aur **Dark** — dono Executive Premium (navy + sona).
  - Dark = pehle wala Premium palette (navy-kala + champagne sona).
  - Light = naya "Executive Light": halka ivory zameen, safed card, gehra navy header, gehra sona (safed par 4.88:1).
  - Purani saved setting `premium` => Dark; pehli dafa => Dark. Naya rang `accentSoft` (sunehre icon ka dabba) — Dashboard ka fixed `0xFF1A2133` hataya.
  - Navy header / snackbar / desktop sidebar par sona hamesha champagne (`AppTheme.accentGold`).
- **Dark mein ghaib likhai ke bug:** Bulk missing rates ka dabba aur Item search ka "Quick summary" (halka fixed rang + halki likhai) => `fieldFill`. Purchase screen ki neeli / hari likhai => `_kBlueText / _kGreenText` (AppTone); bhare button / header wese hi. Desktop dashboard ke "Lena / Dena" card, WhatsApp gol button ka pas-manzar (`AppTone.whatsAppSoft`), Receivables ka 60+ din rang.
- **Font seerhi:** screens / widgets mein 640 jagah size design system par: 11→11.5, 12 / 13→12.5, 13.5 / 14.5→14, 15–17→16, 18–18.5→19 (har tabdeeli ≤ 1 point). Chhote badge (≤10.5) aur bari raqam (≥20) wese hi. Printer / PDF / receipt ke size NAHI chhede.
- Tests: `theme_mode_test` (dono themes 4.5:1), `theme_and_keypad_test`, `app_ui_test`, smoke (Dark) naye system par.

### 2026-12-08 — Step 5: Bari files hisson mein (code wahi, sirf jagah badli)
Part files (`part of`) — ek hi library, is liye private cheezein wese hi chalti hain; UI builders `extension _X on _State` mein
(`setState` => `_set`, static rang poore naam se). Hisaab / sync / DB files (sale_repository, sync_*) jaan boojh kar NAHI chhedi.

| Pehle | Ab |
|---|---|
| party_transaction_screen (Khata) 1637 | 961 + party_transaction_ui 406 + party_transaction_dialogs 284 |
| sale_screen 1427 | 940 + sale_screen_cart 493 (item / rate / lines) |
| product_screen 1184 | 673 + product_screen_ui 389 + product_card 137 |
| dashboard_screen 1146 | 632 + dashboard_desktop 479 (PC layout) + dashboard_dialogs 47 |
| party_dashboard_screen 1137 | 537 + party_dashboard_ui 532 + party_dashboard_dialogs 81 |
| amanat_loan_screen 1091 | 565 + amanat_loan_sheets 530 |
| settings_screen 1039 | 728 + settings_cards 319 |
| party_screen 1031 | 645 + party_screen_ui 396 |

- Check: har library mein ek hi `_set`, extensions mein koi naam do dafa nahi, braces balanced.
- Naya test `test/file_size_guard_test.dart`: lib/screens + lib/widgets mein koi file 1100 lines se bari na ho.
- Fix (CI): dashboard Quick Actions (Low Stock, Logout) mein hataya hua `_partyRedBg` reh gaya tha => `AppTone.bad.bg`.
- Fix (CI test): `ledger_consistency_test` mein Daily Bill ka data party reports se aata hai jo sirf admin ke liye hai — test ab admin role se chalta hai (app jaisa), baad mein cashier wapas.

### 2026-12-08 — Ultra premium: Sale / Purchase / Khata ek jaise (AppBrand)
- Naya `AppBrand` (widgets/app_ui.dart) — poori app ke liye EK rang-qaida:
  - **Patti** (`AppBrand.header`): navy gradient + bareek sunehra (champagne) kinara + saaya; chhota unwan champagne.
  - **Patti ke button** (`headerChip`): sheesha + sunehra kinara + sunehri likhai (History / Quick Sale).
  - **Asal kaam = SONA** (`primary` / `primaryDeep`): Save Sale, Save Purchase, Add Sale, "Rs" mode, Total.
  - **Doosra kaam = NAVY** (`secondary`): Add item / Add to Bill, Take Payment, naya customer / supplier (+).
  - **Link / heading likhai = sona** (`ink`). Laal / hara sirf paise ke matlab (baqi / mila) ke liye.
  - `onFill()` — bhare rang par likhai khud: halka rang => gehri, gehra => safed (Dark mein sunehre button par gehri likhai).
- **Purchase:** neeli patti => navy-sona patti; Save sona, Add item / gol button navy; heading raqam sunehri.
- **Sale:** Purchase jaisi patti; pehle 4 rang (teal, purple, orange, amber) => sona + navy. Billing card, Discount, Paid, Unit price sab sunehre; Total bara aur sunehra; Save SONA (pehle navy).
- **Khata (Party Details):** halka neela pas-manzar => theme ka; "Add Sale" sona, "Take Payment" navy, + gol button sunehra; Send Reminder / Statement / search sunehre; All / Bills / Payments chip sunehra.
- `GradientButton` ki likhai `AppBrand.onFill` se (Dark mein sunehre button par bhi parhi jaye).
- **Baqi app:** 22 button jo apna teal rang laga kar theme ka sona mita dete the (Workers, Utility bills, Payments, Quick sale, Shop rent, Login, Bulk tools, Product, Rate edit, Unit dialog) => `AppBrand.primary`.
- Hisaab / numbers ka koi code nahi chheda.

### 2026-12-08 — Ultra premium HD app icon + Party Dashboard
- **App icon (naya, HD):** gehra navy-kala gradient, sunehre metal jaisa H (saaya + chamak), ivory-champagne barcode, bareek
  sunehra daira. Pehchan wahi (H + barcode).
  - Android 8+ adaptive: pas-manzar ab gradient PNG (`mipmap-*/ic_launcher_background.png`), H + barcode mehfooz daire mein
    chhota (pehle gol mask mein H ke sire kat jate the). Purane phones, iOS (alpha nahi), Windows .ico (16–256), About card — sab naye.
  - Dobara banana: `tools/app_icon_svg.py` (design) + `bash tools/make_app_icon.sh` (saari sizes). README: `app_icon/README.md`.
- **Party Dashboard:** neeli patti => AppBrand patti (sunehra kinara); Parties / Transactions / Items tab aur filter sunehre
  (pehle laal); "+ New Party" navy; neeche Add Purchase navy, + gol sunehra, Add Sale SONA (pehle neela / laal).
- Sale: "Add Item" card ki patti / heading / Quantity (pehle narangi), bill lines aur doosre cards ki navy patti, edit wali line =>
  sona (AppBrand). Purchase: "Add Item" heading, date ka ›, "Paid Rs" (pehle hara) => sunehri; hara sirf baqaya / zyada raqam par.
- **Emoji => premium icon:** `BadgeIcon` (Quantity, Discount, Paid, Unit price, Billing, Add item … har jagah) ab bhara rangeen
  gola + rangeen emoji NAHI — narm daira (halka rang + bareek kinara) mein EK rang ka saaf icon (`premiumIconFor`: 🔢 => pin,
  ➖ => discount, 💵 => payments, 💰 => wallet, 💾 => save …). `GradientButton` ka emoji bhi icon. Sale ke Hold / Recall par
  ⏸ / ↺ ki jagah sunehre icon. Jo emoji map mein nahi wo wese hi.

### 2026-12-08 — Purchase: "Maal baad mein aayega" (schema v45)
Sale ke "baad mein dena" jaisa, supplier ki taraf: bill poora (raqam / khata / stock pehle jaise), lekin kuch maal abhi nahi mila.
- **DB v45:** `purchase_items.laterQty` (line ki unit mein). Migration tests (test/ + test_migration/) mein `_Step(45)`, schemaVersion 45.
- **Repo** `purchase_later_repository.dart`: pending (supplier-war), pendingCount, billLines, billInfo, setLater (qty ki had mein),
  receive (kuch / poora). Har tabdeeli par purchase dobara sync.
- **Mehfooz:** purchase EDIT ke baad bhi yaad (barcode|unit se nayi lines par wapas, qty ki had mein); purchase RETURN /
  khata se line badalne par laterQty kabhi line ki qty se ziada nahi; sync payload / apply mein key sirf jab > 0
  (purane device / schema wese hi). Returned bill list se bahar.
- **Screens** `purchase_later_screen.dart`: "Goods coming later" (bill ki lines => jis par dabao, "abhi nahi mili" qty) aur
  "Goods to receive" (supplier-war list, "Mil gaya" poora, lamba daba kar kuch hissa).
- **Raaste:** Purchase History > bill kholo > "Goods coming later" (ya ⋮ menu); Dashboard Quick Action "Goods to receive"
  (ginti ke saath) + Home par patti; supplier ke khate mein "Goods to receive: n" tile.
- Test: `test/purchase_later_test.dart` (had, supplier-war, kuch / poora, raqam / balance nahi badalte, returned bahar,
  billLines / billInfo, sync payload); smoke mein dono screens.

### 2026-12-08 — Bill Preview (sale + purchase) premium, buttons ka rush kam
- Dono previews ke neeche ab EK jaisa `_actions`:
  1) **WhatsApp · PDF · Print** ek line mein chhote card-button (icon brand rang mein, naam neeche);
  2) (sirf sale) **Maal milao** — sunehre kinare wala halka button;
  3) **Done** (navy) + **Naya bill** (SONA) ek line mein. Naya bill na ho to Done akela sunehra.
  Pehle 6 alag rang ke poori chaurai wale button the (neela, hara, laal, narangi, teal, purple).
- Purchase Saved: narangi patti => AppBrand navy patti + sunehra ✓ daira.
- Sale Bill Preview ka unwan navy patti par gehri likhai ki wajah se nazar nahi aata tha => theme wali AppBar.

### 2026-12-08 — Commercial: kisi ek dukaan ka naam code se bahar (branding)
- `AppInfo.defaultShopName` (= "Hanna POS"): Settings mein dukaan ka naam khali ho to bill text, receipt, ESC/POS printer,
  test print, Bill Preview, Purchase Saved, Sale / Purchase "Firm name" par yahi — pehle "IBTISAAM Kiryana Store" (8 jagah).
- **Login screen:** pakka "IBTISAAM Kiryana Store" => Settings ka dukaan naam (khali => Hanna POS).
- **Backup:** nayi files `HannaPOS_<device>_backup_<waqt>.ibbackup`; purani `IBTISAAM_…` bhi pehchani jati hain
  (`BackupHelper.isOurBackupName`, PC mirror ki safai). Folder (`IBTISAAM POS Backups`) jaan boojh kar WAHI — badalne
  se purane backups list / restore se gayab hote. File format (IBB1) nahi badla.
- Rate list export ("Hanna POS Rate Lists" / `HannaPOS_Rate_List_…`), crash log, backup share subject, sync notification
  ("Kiryana Store" => Hanna POS), backup error message.
- Test: `test/branding_guard_test.dart` (lib mein naam pakka nahi; khali => Hanna POS; naye + purane backup naam);
  `print_scan_test` naye default par.

### 2026-12-08 — Hisaab ki aakhri mazbooti (numbers / formulas NAHI badle)
- **Balance ka EK darwaza** `lib/db/balance_writer.dart` (`BalanceWriter.add`): customer / supplier ka `balance` pehle 14 jagah
  (11 repositories) apni apni SQL se likhte the — sale, sale edit / quick sale, purchase, purchase history, payment, khata
  (party transaction), return undo, recycle bin (2), rent (2), recalculate, aur purane `addBalance` (2). Ab sab yahin:
  wahi `balance = balance + delta`, wahi `dirty = 1`, `updatedAt` sirf jahan pehle lagta tha, sync `increment_balance`
  jahan pehle jata tha. **Naya:** `NaN` / infinity raqam par transaction ruk jati hai (SQLite NaN ko NULL bana deta — khata kharab).
  Pehra-daar test: lib mein kahin aur `SET balance` nahi.
- **Rounding:** jaan boojh kar NAHI chheda — stored balance ko 2 decimal par katne se bills ke jor (ledger) se chhota farq
  banta aur "Balance check" patti bewajah aati; dikhane mein pehle se Rs (poore) hain. Float ka farq recalc ki 0.009 had
  ke andar rehta hai (ledger_consistency_test).
- **Chupi ghaltiyan zahir:** paise par asar wali jagahen ab Error log mein — Sale History (returns load na hon to bill
  bina returns dikhta tha), payment "kis ke liye", Daily Bills phone, Wasooli ka aaj ka jor, Daily report muqabla,
  cost backfill, PC par purane data ka naye folder mein copy. Rawaiya wahi (app nahi rukti), sirf khabar.
- **Database ki sehat:** `lib/db/db_health.dart` — app khulne ke 6 second baad ek dafa `PRAGMA quick_check(5)` (sirf parhta hai).
  Kharabi => Dashboard par laal patti "Database mein kharabi — abhi backup lein" (tap => tafseel) + Error log.
  Check hi na chale to jhoota alarm nahi, sirf log. Timer screen band hone par cancel.
- Tests: `test/balance_writer_test.dart` (pehra, raqam, updatedAt, sync, NaN par rollback), `test/db_health_test.dart`.

### 2026-12-08 — 10/10 Phase 1: Hisaab (schema v46)
- **Balance audit trail (v46):** nayi table `balance_audit` (`lib/db/balance_audit_repository.dart`). `BalanceWriter.add` har
  tabdeeli par ek line likhta hai: party, delta, baad ka balance, wajah (`BalanceReason`: sale, quick sale, purchase,
  purchase edit / return, payment, khata, return undo, recycle restore, rent, balance check fix, manual), bill / payment
  reference, user, waqt. Audit likhne mein masla => paise ka kaam NAHI rukta (Error log). Local only (har device apni).
  Khata > ⋮ > **Balance history** (`balance_history_screen.dart`) — sirf dekhne ke liye. Migration `_Step(46, tables: ['balance_audit'])`.
- **Hisaab fuzz test** `test/ledger_fuzz_test.dart`: 4 pakke seed × 60 random kaam asal repositories se (sale nayi / edit,
  poori / aadhi return, payment alag / bill se judi / badalna / mitana, purchase, purchase return, supplier payment;
  aashariya raqam). Har qadam par: balance == khata (recalc dry-run 0 farq), balance NULL nahi, stock == movements.
  Mana hua kaam (exception) bhi hisaab na bigare.
- **Din band (books lock)** `lib/db/books_lock.dart`: Admin Settings > Admin > "Close books" se kisi din (shamil) tak band kare.
  Us din tak: nayi sale / purchase / payment us tareekh par, sale / purchase edit, return (poori / aadhi), delete, payment
  badalna / mitana, khata se item edit / delete — sab `BooksClosedException` (saaf Urdu / English paigham). Setting
  `books_closed_until` sab devices par sync (whitelist). Default band nahi. Sirf Admin band / khol sakta hai.
  Doosre device se aaya (sync) data roka nahi jata. Test: `test/books_lock_test.dart`.

### 2026-12-08 — 10/10 Phase 2: Aasaani (nayi dukaan / naya staff)
- **Shop setup wizard** `lib/screens/shop_setup_screen.dart` — 3 qadam: (1) dukaan ka naam (zaroori), malik, phone, pata;
  (2) Light / Dark (foran lagta hai); (3) extra hisse (Amanat, Rent, Workers, Utility bills, Zakat, Shell ledger) on / off.
  Dashboard khud EK dafa kholta hai jab: Admin + dukaan ka naam khali + pehle na dekha ("Baad mein" bhi yaad). Purani
  dukaan (naam maujood) ko kabhi nahi. Settings > Admin > "Shop setup wizard" se dobara.
- **Simple mode:** alag switch nahi banaya — `ExtraTools` pehle se yahi karta hai (nayi install par extra hisse band; wizard ka
  qadam 3 inhein chunwata hai). Dashboard par pehle se 9 tile + "More".
- **Pehli dafa ki tips** `lib/widgets/tip_banner.dart`: Sale, Purchase, Khata ke upar Urdu / English chhoti patti (kya kaise
  karna hai); "OK" ke baad is device par dobara nahi. Settings > "Show tips again".
- Tests: `test/onboarding_test.dart` (wizard kab khule, yaad rakhna, tip dikhe / chhupe / reset); smoke mein wizard.

### 2026-12-08 — 10/10 Phase 3: Saaf code
- Bari files hisson mein (code wahi, sirf jagah; public API wahi — extensions library ke saath export hoti hain):
  | Pehle | Ab |
  |---|---|
  | `sale_repository` 1615 | 738 + `sale_returns` (delete / return, 466) + `sale_quick` (customer rate, quick sale, hold, 269) + `sale_models` (163) |
  | `due_reminders_repository` 1169 | 675 + `due_reminders_models` (pure helpers + models, 498) |
  | `sync_apply_rest` 1220 | 753 + `sync_apply_extras` (workers, rent, utility bills, follow-ups, 472) |
  `sync_queue_helper` (1402) jaan boojh kar wahi — sirf static API; todne se 100+ call sites badalte.
- `lib/db` mein ab EK bhi chupi ghalti (`catch (_) {}`) nahi — aakhri 4 (sync trigger / audit likhai) bhi `ErrorLog.note`.
  Poori lib: 121 => 113.
- Pehra `test/file_size_guard_test.dart`: screens / widgets ≤ 1100, db / sync ≤ 1450 lines; lib/db mein chupi ghalti 0;
  poori lib mein ≤ 113 (sirf ghat sakti hai).

### 2026-12-08 — 10/10 Phase 4: Design safai
- WhatsApp ka hara har jagah `AppTone.whatsApp` (Daily Bills, Daily report, About card) — Daily Bills ke button par likhai
  pakki safed. "Kis ke liye" ka wasooli button theme ke hare (`AppTone.good`) par.
- "Stock kam hai" (purchase delete, khata se purchase item delete) — pakka English / Roman text => `AppDialogs.confirm`
  (Urdu / English, laal "Phir bhi delete"). Purchase payment "Cash / Bank" Urdu mein bhi.
- Jaan boojh kar wese hi: bill ke column (ITEM / QTY / RATE — chhapi receipt jaise), LED ticker ke rang / Roman likhai,
  navy patti par halke rang, dashboard ke khata rang (dono themes mein parhe jate).
- Fix (CI): din band ka check ab har function mein input ki validation ke BAAD aur database ke kaam se PEHLE (sale / purchase / payment / khata item). Pehle shuru mein tha — ghalat input (khali bill, 0 raqam) par bhi pehle DB parhta tha; `sale_save_validation_test` (DB ke baghair ArgumentError) isi se fail hua.

### 2026-12-08 — Fix: auto backup "snapshot integrity check mein fail" (asal phone ka error log, 07/12)
- Pehle: snapshot (VACUUM INTO) ko **read-only** khol kar quick_check; KOI bhi ghalti (sirf file na khulna bhi) `catch (_)`
  mein chhup kar "integrity fail" ban jati aur backup ruk jata. Error log ek jaisi line dobara nahi likhta — is liye
  shayad har auto backup fail ho raha tha. VACUUM fail ki line log mein nahi thi => copy bani thi; live DB kharab hota to
  VACUUM khud fail hota — sab se mumkin wajah: WAL-mode copy read-only (-shm ke baghair) na khulna = jhoota alarm.
- Ab: snapshot (hamari temp copy) read-write khul kar `journal_mode=DELETE`, phir `quick_check(5)`; asal wajah
  (quick_check line / khulne ki ghalti) Error log mein; fail par EK dafa naya snapshot; phir bhi fail to live DB ka alag
  quick_check — paigham saaf: "copy fail, live database THEEK hai" ya "database mein kharabi — support".

## Rang-scheme (Colour scheme) — 6 premium options

Settings > Appearance > **Colour scheme** (aur Shop Setup ka "2. Look" qadam) mein rang ke gole:

| Scheme | Header | Chamakti dhaat |
|---|---|---|
| Navy Gold (asal) | gehra navy | champagne sona |
| Emerald Royal | gehra hara | sona |
| Royal Maroon | maroon | rose gold |
| Onyx Copper | graphite kala | tamba |
| Royal Purple | jamni | antique sona |
| Midnight Ruby | gehra kala | yaqoot gulabi-laal |

* Har scheme **Light aur Dark dono** mein chalti hai (Light/Dark alag switch wese hi).
* Tap karte hi poori app naye rang mein — restart nahi. Setting sirf is device par (`theme_scheme`).
* Sirf pehchaan ke rang badalte hain (header, button, sona, zameen). **Hara = mila, laal = baqaya**, likhai aur
  hisaab ke rang har scheme mein ek jaise — bill / khata / balance ke number par koi asar nahi.
* Code: `ThemeManager.schemes`, `ThemeScheme.lightOf/darkOf`, `AppPalette.withBrand`, `AppPalette.headerAccent`
  (`AppBrand.champagne` ab isi se aata hai), `lib/widgets/theme_scheme_picker.dart`.
* Test: `test/theme_mode_test.dart` — har scheme × Light/Dark ki likhai >= 4.5:1, header par dhaat >= 4.5:1,
  aur hara/laal wahi.

## FIX: purchase bill ki apni payment badalna / mitana (fuzz test ne pakra)

Purchase save par bill ki apni payment row banti hai (`reference == billNo`, `billReference` khali). Payments se
use badalne / mitane par supplier ka balance badalta tha magar bill ka `paid` nahi — khata aur balance mein farq.
Ab `PaymentRepository._effectiveBill` us row ko usi bill ka maanta hai: raqam badle to bill ka `paid` bhi, mitaye to
bhi, bill ke baaqi se ziada nahi, aur Recycle Bin restore bhi wahi bill wapas jorta hai.
Test: `test/purchase_own_payment_test.dart` + `test/ledger_fuzz_test.dart`.

## Shop Information + Setup wizard — ek hi jagah

Pehle Settings mein "Shop Information" form aur alag "Shop setup wizard" dono naam / malik / phone poochte the.
Ab sirf **Shop Setup** (wizard):
* Qadam 1 "Aap ki dukaan": naam, malik, phone, pata + **Account aur udhaar**: payment account
  (JazzCash / Raast / bank — bill PDF aur WhatsApp yaad-dahani ke neeche) aur default udhaar muddat.
* Qadam 2 rang, qadam 3 extra hisse (pehle jaise).
* Pehle se bani dukaan par "Save now" — sirf maloomat badalni ho to teeno qadam zaroori nahi.
* Settings > SHOP & BILL > **Shop information**: dukaan ka naam + "Edit shop information" (yahi wizard),
  Setup Guide aur "Show tips again". Purana form aur alag wizard card hata diye.
* Settings ke wahi keys (`shop_name`, `shop_owner`, `shop_phone`, `shop_address`, `payment_info`,
  `default_due_days`) — sync / bill / reminders par koi farq nahi.

## ESTIMATE / Quotation (bill banwana, khareedari baad mein)

Sale screen par **Hold · Estimate · Recall**:
* Items daal kar **Estimate** => "Yeh bill tahmeena bana kar rakhein" => number (`EST-261209-1432`) ke saath save,
  phir PDF / WhatsApp (upar "ESTIMATE", neeche "Yeh sirf tahmeena hai, bill nahi. Rate badal sakte hain").
* Stock, khata, cash, reports — **kisi par asar nahi**.
* Khali bill par Estimate => save kiye hue estimates ki list: PDF / WhatsApp, **Sale banayein**, hazf.
* Sale banayein => wahi gahak, items, rate, discount Sale screen par; rate check karke aam tarah save.
  Sale save hote hi woh estimate khud mit jata hai (Esc / clear karne par nahi mitta).
* `held_bills` mein `EST…` id (Hold `HOLD…`, Purchase hold `PHOLD…` alag) — naya table / migration nahi.
  Sirf isi device par (Hold jaisa), backup ke saath.
* Code: `lib/db/estimate_repository.dart`, `lib/utils/estimate_slip.dart`, `lib/screens/estimates_screen.dart`,
  `lib/screens/sale_screen_estimate.dart`. Test: `test/estimate_test.dart`.

## Sajawat (HD) — Dec 10

* **Estimate** ka button chhota: Hold / Recall bare dabbe, Estimate un ke baad chhota gol icon (tooltip "Estimate").
* **Emoji => saaf icon**: rangeen emoji (har phone par alag, dhundle) ki jagah ek rang ke Material icon —
  `premiumIconFor` map poora (📊 ✏️ + 📅 🔍 📄 🖨️ 🔗 🔑 📂 …, variation selector ke saath / baghair ek hi),
  `EmojiLabel` widget ("📦 Full Backup" => icon + likhai). Backup screen ke sab button, Product / Purchase ke unwan,
  search, purchase ke gol button, sale ki bill-items patti.
* **Poori app (theme)**:
  - Raqam ke hindse barabar chaurai (tabular) — list / bill / report mein column seedhe.
  - Screen badalne par narm fade (Android / PC), iPhone par iPhone wala.
  - Light mein card ka bohat halka saya (gehrai); Dark mein sirf border.
  - Tareekh / waqt chunne ka dabba (23 jagah) dukaan ke rang mein: header patti + chamakti dhaat, chuna din sunehra.
  - Segmented button, expansion tile, menu, badge — sab ek hi premium andaaz.
* Hisaab, bill, khata ke number par koi asar nahi.

## ORDER + ADVANCE (saman ka order, advance pehle, saman baad mein)

Sale screen ka chhota gol button (Estimate / Order) => menu:
* **Order + advance lein** (bill par items + customer): advance raqam, Cash / Bank, saman ki tareekh, WhatsApp fone,
  note => order save + raseed (PDF: kul, advance mila, baqi).
* **Dene baqi orders**: list (Reports > Orders bhi) — khule / diye / cancel; tareekh guzar jaye to laal.
  "Saman dein" => Sale screen par wahi bill; Paid mein sirf ABHI mila paisa; save => order "delivered" (invoice).
* Cancel: "advance wapas kiya" (Admin) => advance payment hazf (Recycle Bin); warna advance khata mein jama.

Hisaab: advance = customer ki **aam payment** (khata, cash, sync, recycle bin — sab pehle jaisa). Naya paisa-hisaab
nahi, is liye khata hamesha sahi: order 5,000, advance 2,000 => khata -2,000; saman par 5,000 ki udhaar sale =>
khata 3,000.

Sync: har order `app_settings` key `customer_order:<deviceTag>-<millis>` (whitelist mein prefix). Firestore rules /
DB version mein koi tabdeeli nahi. Order kabhi hazf nahi hota, sirf status.
Code: `models/customer_order.dart`, `db/customer_order_repository.dart`, `screens/customer_orders_screen.dart`,
`screens/sale_screen_estimate.dart` (_SaleOrder), `utils/estimate_slip.dart` (orderSlipData).
Test: `test/customer_order_test.dart`.

## Orders ka ALERT (kis din dena hai)

User ki farmaish: sirf ek alert — "aaj ye order dene hain". Late / kal alag nahi.
* **Dashboard patti**: "Aaj order dene hain: 2" + naam. Tap => Orders.
* **Phone notification** (Android, subah 9 ke baad din mein ek dafa, app band ho tab bhi):
  "2 orders to deliver today" — "Ali, Bilal". Tap => Orders. Due alert ka on/off isi par bhi.
* Tareekh guzar gayi aur abhi nahi diya => wo bhi "aaj" mein (warna bhool jata). Tareekh na ho => alert nahi.
* Code: `ordersDueToday`, `orderAlertBody` (models/customer_order.dart), `services/order_alert_service.dart`.

## AWAZ SE ITEM (Sale, Purchase, Products)

Item search ke dabbe mein **mic** (Android / iPhone; PC par nahi):
* Bolein "cheeni do kilo", "2 kg sugar", "rice paanch", "anday ek darjan", "چینی دو کلو".
* Sale / Purchase: item chun liya jata hai aur miqdaar bhar di jati hai. Kai milte julte hon to list — ek tap.
  Line khud add NAHI hoti: rate / qty dekh kar Add (ghalat item bill mein na jaye). Purchase mein rate pichli
  khareedari se (pehle jaisa).
* Products list: bola hua naam search mein.
* Roman Urdu ki mukhtalif spelling milti hai (chini = cheeni, dudh = doodh, aata = atta) + search tag.
* Dukaan ke zyada tar naam Urdu likhai mein => Urdu mein suna jata hai; warna English (Pakistan / India).
* Phone ki apni awaz-pehchaan (Android: Google) — aam taur par internet; language offline download ho to bina.
* Package: `speech_to_text`. Android: RECORD_AUDIO + RecognitionService query (tools/android_fix.sh);
  iOS: mic / speech usage likhai (build.yml).
* Code: `utils/voice_parse.dart` (pure), `services/voice_input.dart`. Test: `test/voice_parse_test.dart`.
* **Mic har item search mein** (Dec 12): Stock report / adjustment / taking / audit / movement, Label print,
  Rate comparison, Shop rate, Missing rates, Default unit, Quick sale, Party dashboard (item), Dashboard search
  (tablet). Bola hua naam (miqdaar / "kilo" nikal kar) search mein — `VoiceInput.searchMic`, `voiceSearchText`.

## Mic behtar (Dec 12 raat) + Hanna series ka login / About

Mic "bolo kuch, search kuch" ka ilaaj:
* Phone ke **sab andaaze** (alternates) product list se milaye jate hain — pehla aksar ghalat, doosra sahi.
* Sheet mein **اردو / English** button (pasand yaad rehti hai). Urdu mein suna "چینی" Roman naam "CHEENI" se
  milta hai (`romanizeUrdu`); bigra hua "cheney" bhi hurf ke dhaanche ("chn") se Cheeni / Channa ki list deta hai.
* Shak ho (ek hi milta julta magar 0.9 se kam) => list se tasdeeq; khud nahi chunta.
* Aam search dabbe (Stock, Label, Rates, Dashboard, Products): saaf mile to **asli product ka naam** search mein.
* Code: `rankHeard`, `romanizeUrdu`, `voiceSkeleton` (utils/voice_parse.dart); `VoiceInput.listen` ab List deta hai.

Hanna Footwear jaisa:
* **Login**: chamakta Hanna POS logo (asli app icon, 512px HD), "HANNA POS", sunehri "EXECUTIVE POINT OF SALE",
  dukaan ka naam, sunehri kinare wala card.
* **About**: hero (logo, version, Hanna Solutions · Asam Hameed, pata), Support (WhatsApp / call / email /
  update), Privacy & data, **HANNA SOFTWARE SERIES** (Hanna POS chamakta). `lib/widgets/hanna_pos_logo.dart`.

## Dashboard — Executive card (Dec 14)

* Upar **Executive card**: scheme ka gehra rang, sunehri kinara + kone mein halka sunehra daira; Hanna POS logo,
  salaam, dukaan ka naam (sunehra); **aaj ki sale bari sunehri raqam** + bills ki ginti + tareekh / role;
  neeche shishe jaisi patti mein Lene hain / Dene hain. Switch user / Sync / Settings gol shisha buttons.
* Raqam chhupane ki setting, tap (dikhao / report) aur long-press pehle jaise.
* New Sale: sunehra gradient + halki chamak. Section unwan: chhoti sunehri lakeer. Tiles: halki gehrai (light),
  gradient icon dabba. Hisaab ke number par koi asar nahi.

## Dec 14: Purchase dashboard par, About Footwear jaisa, Demo khatam

* Dashboard: New Sale ke saath usi khane mein **Purchase** (admin); grid mein Purchase ki jagah **Reports**.
* About: navy AppBar, hero par patli sunehri chamak + kone mein POS ka halka nishaan, section unwan ke saath khari
  rangeen patti (Hanna Footwear ka andaaz). Rang scheme ke mutabiq.
* **Demo / Training shop hata di**: Settings ka card / button nahi. `DemoMode.init` hamesha band — pehle Demo chal
  raha ho to agli dafa asal dukaan + demo ka login saaf. Hifazati check (sync / backup) wese hi.

## Dec 15: Loss warning aakhri khareed se + Hanna AI (offline)

* Sale screen ki Loss / kam munafa warning ab **aakhri purchase rate** se (Rate Search ki "Last Cost" jaisa);
  purchase na ho to average cost. Reports ka munafa wese hi (average cost).
* **Hanna AI** (dashboard tile, internet / API ke baghair — `utils/command_parse.dart` + `screens/ai_assistant_screen.dart`):
  * "Qasir ko 2 kilo pan pattay aur 1 kilo cheeni shopkeeper rate" => sale bill card => **Sale mein kholein**:
    har item asli Add to Bill raaste se (customer ka rate, stock / loss warning). Pichla adhoora bill Hold mein.
  * "Haji Adnan se 8 kilo pan pattay 3535" => purchase (sirf admin) => **Purchase mein kholein**.
  * "aaj / kal / is mahine ki sale", "udhaar", "Qasir ka udhaar", "kam stock", "cheeni ka stock / rate".
  * Kuch khud save nahi hota. Cashier ko cost / munafa nahi; udhaar sirf admin / manager / due_reminders.
* CI: Android build ki Gradle memory had mein (runner shutdown se build kat jati thi).
