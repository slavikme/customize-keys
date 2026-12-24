#!/bin/sh
# Builds the disk image people download: build/CustomizeKeys-<version>.dmg, for Apple silicon and Intel.
# Signed ad hoc by default. For a release, set SIGN_IDENTITY to a Developer ID Application certificate and NOTARY_PROFILE
# to a login saved with `notarytool store-credentials`. Apple then checks the app, and macOS opens it without a warning.
cd "$(dirname "$0")/.." || exit 1
mkdir -p build
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
set -e
# Has Apple check a file, then attaches the approval so it also counts offline. Stapling fails if Apple refused.
notarize() { xcrun notarytool submit "$1" --keychain-profile "$NOTARY_PROFILE" --wait; xcrun stapler staple -q "${2:-$1}"; }
xcodegen generate -q
xcodebuild -project CustomizeKeys.xcodeproj -scheme CustomizeKeys -configuration Release -derivedDataPath build/dd-dmg \
  ARCHS="arm64 x86_64" ONLY_ACTIVE_ARCH=NO DEPLOYMENT_POSTPROCESSING=YES STRIP_INSTALLED_PRODUCT=YES COPY_PHASE_STRIP=YES \
  CODE_SIGN_IDENTITY="${SIGN_IDENTITY:--}" DEVELOPMENT_TEAM= CODE_SIGN_INJECT_BASE_ENTITLEMENTS=NO ${SIGN_IDENTITY:+OTHER_CODE_SIGN_FLAGS=--timestamp} -quiet build \
  > build/dmg.log 2>&1 || { grep -E "(error|warning): " build/dmg.log | sort -u; tail -5 build/dmg.log; exit 1; }
app=$(ls -d "$PWD"/build/dd-dmg/Build/Products/Release/*.app | head -1)
name=$(basename "$app" .app)
version=$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")
codesign --verify --strict "$app"
if [ -n "$NOTARY_PROFILE" ]; then ditto -c -k --keepParent "$app" build/notarize.zip; notarize build/notarize.zip "$app"; rm build/notarize.zip; fi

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
[ -z "$SIGN_IDENTITY" ] || codesign --sign "$SIGN_IDENTITY" --timestamp "$dmg"
[ -z "$NOTARY_PROFILE" ] || notarize "$dmg"
(cd build && shasum -a 256 "$name-$version.dmg" > "$name-$version.dmg.sha256")
echo "$dmg"
