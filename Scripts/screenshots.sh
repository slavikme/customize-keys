#!/bin/sh
# Copies the screens the README and release posts show from build/screenshots into docs/screenshots. Run check.sh first.
cd "$(dirname "$0")/.." || exit 1
rm -f docs/screenshots/*.png
mkdir -p docs/screenshots
for screen in 02-onboarding-input-monitoring 05-keys 23i-drawing-listened 23g-drawing-paint 22b-device-back 09-add-key-choose-action 10-edit-sequence 12b-edit-mouse-click 13-configurations 14-import-review 17-menu-bar; do
  for scheme in light dark; do
    file="docs/screenshots/$(echo "$screen" | cut -d- -f2-)-$scheme.png"
    cp "build/screenshots/$screen-$scheme.png" "$file" || exit 1
    [ "$(sips -g pixelWidth "$file" | awk '/pixelWidth/ {print $2}')" -le 1600 ] || sips -Z 1600 "$file" > /dev/null
  done
done
