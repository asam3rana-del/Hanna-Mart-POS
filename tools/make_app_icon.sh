#!/usr/bin/env bash
# Hanna Mart app icon — SVG se saari PNG / ICO (Android legacy + adaptive, iOS, Windows, app ke andar About card).
# Zaroorat: python3, rsvg-convert (librsvg), ImageMagick `convert`.   Chalao: bash tools/make_app_icon.sh
set -euo pipefail
cd "$(dirname "$0")/.."
python3 tools/app_icon_svg.py app_icon
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
R(){ rsvg-convert -w "$2" -h "$2" "$1" -o "$3"; }
declare -A L=([mdpi]=48 [hdpi]=72 [xhdpi]=96 [xxhdpi]=144 [xxxhdpi]=192)
declare -A F=([mdpi]=108 [hdpi]=162 [xhdpi]=216 [xxhdpi]=324 [xxxhdpi]=432)
for d in "${!L[@]}"; do
  R app_icon/hanna_pos_icon.svg "${L[$d]}" "$T/l.png"
  convert "$T/l.png" -background '#4A2603' -alpha remove -alpha off "PNG24:app_icon/android/mipmap-$d/ic_launcher.png"
  R app_icon/hanna_pos_foreground.svg "${F[$d]}" "app_icon/android/mipmap-$d/ic_launcher_foreground.png"
  R app_icon/hanna_pos_background.svg "${F[$d]}" "$T/b.png"
  convert "$T/b.png" -alpha off "PNG24:app_icon/android/mipmap-$d/ic_launcher_background.png"
done
# iOS: alpha nahi honi chahiye (App Store rad karta hai).
for f in app_icon/ios/icon_*.png; do
  w=$(basename "$f" .png); w=${w#icon_}
  R app_icon/hanna_pos_icon.svg "$w" "$T/i.png"
  convert "$T/i.png" -background '#4A2603' -alpha remove -alpha off "PNG24:$f"
done
R app_icon/hanna_pos_icon.svg 1024 "$T/i.png"; convert "$T/i.png" -alpha off PNG24:app_icon/hanna_pos_icon_1024.png
R app_icon/hanna_pos_icon.svg 256 "$T/i.png"; convert "$T/i.png" -alpha off PNG24:assets/images/hanna_pos_icon.png
ico=()
for s in 16 24 32 48 64 128 256; do R app_icon/hanna_pos_icon.svg "$s" "$T/w$s.png"; ico+=("$T/w$s.png"); done
convert "${ico[@]}" windows_assets/app_icon.ico
echo "App icon ban gaya."
