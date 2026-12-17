# Din ki Report (Daily Report)

Ek din ka poora khulasa ek safhe par, WhatsApp par bhejne layak.

Kahan: Reports (sab se upar) · Dashboard › Quick Actions › **Daily Report** · PC sidebar.
Kaun: Admin / Manager (Reports summary ki ijazat — munafa / cost dikhata hai).

| Hissa | Kya |
|---|---|
| Sale | kul sale (kitne bill), sale par mila cash, udhaar diya (aaj ke bills ka baqi), sale returns, purane baqaye ki wasooli |
| Purchase & kharcha | kul purchase (bill), udhaar purchase, suppliers ko diya, purchase returns, kharcha |
| Cash | cash aaya, cash gaya (kharcha samet), khalis cash — Day Book wala hi hisaab |
| Munafa | gross profit, net profit / nuqsan (kharche ke baad) — Reports wala hi hisaab |
| Top items | sab se zyada bikne wale 5 |

- ‹ › se pichla / agla din, beech mein tap = calendar. Aage ka din nahi.
- **Send on WhatsApp** = share sheet (PC par na khule to text copy). Upar copy ka button bhi.
- Naya hisaab nahi: `ReportsRepository` (sale, munafa, returns, top) + `DayBookRepository` (cash) + chand
  queries (udhaar, wasooli, suppliers ko diya). Us din ke bill ke saath wali payment dobara nahi gini jati.

Files: `lib/db/daily_report_repository.dart`, `lib/screens/daily_report_screen.dart`. Test: `test/daily_report_test.dart`.

## Hafta / Mahina (Weekly / Monthly)

Report screen ke upar **Din · Hafta · Mahina** buttons.
- **Hafta** = Peer (Monday) se Itwaar (Sunday).
- **Mahina** = 1 tareekh se mahine ke aakhir tak.
- ‹ › pichla / agla hafta ya mahina; tareekh dabane se koi bhi din chunein — us din wala hafta / mahina khulega.
- Wahi hisse (sale, wasooli, udhaar, purchase, kharcha, cash, munafa, top items) poore arse ke; WhatsApp text ka unwan
  "Weekly Report — 30 Nov – 06 Dec 2026" / "Monthly Report — December 2026".
