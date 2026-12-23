#!/bin/sh
# Builds the disk image people download: build/CustomizeKeys-<version>.dmg, for Apple silicon and Intel.
# Always signed ad hoc, so that nobody's certificate, which contains their name, ends up in a public file.
cd "$(dirname "$0")/.." || exit 1
mkdir -p build
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
set -e
xcodegen generate -q
xcodebuild -project CustomizeKeys.xcodeproj -scheme CustomizeKeys -configuration Release -derivedDataPath build/dd-dmg \
  ARCHS="arm64 x86_64" ONLY_ACTIVE_ARCH=NO DEPLOYMENT_POSTPROCESSING=YES STRIP_INSTALLED_PRODUCT=YES COPY_PHASE_STRIP=YES CODE_SIGN_IDENTITY=- DEVELOPMENT_TEAM= -quiet build \
  > build/dmg.log 2>&1 || { grep -E "(error|warning): " build/dmg.log | sort -u; tail -5 build/dmg.log; exit 1; }
app=$(ls -d "$PWD"/build/dd-dmg/Build/Products/Release/*.app | head -1)
name=$(basename "$app" .app)
version=$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")
codesign --verify --strict "$app"

# dmgbuild writes the window layout directly, so this also works on a build machine with no Finder.
[ -x build/venv/bin/dmgbuild ] || { python3 -m venv build/venv && build/venv/bin/pip install -q --disable-pip-version-check -r Scripts/dmg/requirements.txt; }
swift Scripts/dmg/make-background.swift build/dmg
dmg="build/$name-$version.dmg"
rm -f "$dmg"
build/venv/bin/dmgbuild -s Scripts/dmg/settings.py -D app="$app" -D background="$PWD/build/dmg/background.png" "$name" "$dmg" > /dev/null
hdiutil verify -quiet "$dmg"

# Debug symbols hold full source paths, which include the builder's user name. Look at the raw bytes of everything shipped,
# because `strings` skips the symbol table.
volume="$PWD/build/dmg/volume"
mkdir -p "$volume"
hdiutil attach "$dmg" -mountpoint "$volume" -nobrowse -readonly -quiet
codesign --verify --strict --deep "$volume/$name.app" && python3 Scripts/dmg/check_private.py "$volume" && clean=0 || clean=1
hdiutil detach "$volume" -quiet
[ $clean = 0 ] || { rm -f "$dmg"; exit 1; }
(cd build && shasum -a 256 "$name-$version.dmg" > "$name-$version.dmg.sha256")
echo "$dmg"
