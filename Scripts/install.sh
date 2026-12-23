#!/bin/sh
# Builds a release and copies it to ~/Applications. Quit the app first.
cd "$(dirname "$0")/.." || exit 1
mkdir -p build
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
xcodegen generate -q || exit 1
xcodebuild -project CustomizeKeys.xcodeproj -scheme CustomizeKeys -configuration Release -derivedDataPath build/dd-release ARCHS="$(uname -m)" -quiet build \
  > build/release.log 2>&1 || { grep -E "(error|warning): " build/release.log | sort -u; tail -5 build/release.log; exit 1; }
app=$(ls -d build/dd-release/Build/Products/Release/*.app | head -1)
name=$(basename "$app")
if pgrep -qx "${name%.app}"; then echo "Quit ${name%.app} first, then run this again."; exit 1; fi
codesign --verify --strict "$app" || exit 1
mkdir -p "$HOME/Applications"
rsync -a --delete "$app/" "$HOME/Applications/$name/" && echo "Installed ~/Applications/$name"
