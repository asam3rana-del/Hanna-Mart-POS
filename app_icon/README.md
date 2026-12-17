# Hanna Mart — app icon (Ultra Premium, Dec 2026)

Design: gehra navy-kala gradient pas-manzar, sunehre metal jaisa **H** (halka saaya + chamak), ivory-champagne
**barcode**, bareek sunehra daira. Pehchan wahi (H + barcode) — sirf premium HD look.

- `hanna_pos_icon.svg` — poora icon (master). `hanna_pos_foreground.svg` — sirf H + barcode (Android adaptive).
  `hanna_pos_background.svg` — sirf gradient pas-manzar (Android adaptive).
- `android/` — CI (`build.yml` › Set Android app icon) `android/app/src/main/res/` mein copy karta hai.
  Android 8+: adaptive (`mipmap-*/ic_launcher_background.png` + `ic_launcher_foreground.png`); purane phones `ic_launcher.png`.
- `ios/icon_<px>.png` — CI AppIcon.appiconset ki har PNG ko usi size se badalta hai (alpha nahi).
- Windows: `../windows_assets/app_icon.ico` (16–256 px). App ke andar About card: `assets/images/hanna_pos_icon.png`.
- Shop ka logo (`assets/images/logo.png`, slip/PDF par) alag hai — wo nahi badla.

**Badalna ho:** `tools/app_icon_svg.py` mein design badlo, phir `bash tools/make_app_icon.sh` — saari PNG / ICO dobara.
