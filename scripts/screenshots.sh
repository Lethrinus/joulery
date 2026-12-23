#!/bin/zsh
# Redraws the README's pictures from docs/sample-devices.json. Run scripts/build-app.sh first.
set -e
cd "${0:A:h}/.."
app=build/Joulery.app/Contents/MacOS/Joulery
sed "s/NOW/$(date +%s)/" docs/sample-devices.json > build/devices.json
$app --shot docs/joulery-dark.png --data build/devices.json -AppleLanguages "(en)"
$app --shot docs/joulery-light.png --data build/devices.json --light -AppleLanguages "(en)"
sips -z 256 256 build/icon.png --out docs/icon.png >/dev/null
