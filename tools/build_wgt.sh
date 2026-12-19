#!/bin/sh
# Packt die Samsung-TV-App (tv-app/) zusammen mit den Testbild-Videos (clips/) als unsignierte .wgt.
# Signieren und installieren z. B. mit Apps2Samsung oder Tizen Studio (Samsung-Zertifikat).
set -e
cd "$(dirname "$0")/.."
OUT="${1:-TV-Kalibrierung.wgt}"
case "$OUT" in /*) ;; *) OUT="$(pwd)/$OUT" ;; esac
rm -rf build/wgt && mkdir -p build/wgt
cp tv-app/config.xml tv-app/index.html tv-app/main.js tv-app/icon.png build/wgt/
cp -R clips build/wgt/clips
rm -f "$OUT"
(cd build/wgt && zip -qr -X "$OUT" .)
ls -la "$OUT"
