#!/bin/sh
# Builds, then runs the tests, draws every screen into build/screenshots and every device into build/devices, and
# tries the measuring script's questions at the same time.
cd "$(dirname "$0")/.." || exit 1
mkdir -p build
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
xcodegen generate -q || exit 1
build="xcodebuild -project CustomizeKeys.xcodeproj -scheme CustomizeKeys -configuration Debug -derivedDataPath build/dd"
$build -quiet build-for-testing > build/build.log 2>&1 || { grep -E "(error|warning): " build/build.log | sort -u; exit 1; }
$build test-without-building > build/test.log 2>&1 & tests=$!
app=$(ls -d build/dd/Build/Products/Debug/*.app | head -1)
draw() { "$app/Contents/MacOS/$(basename "$app" .app)" --render-screens "$PWD/build/screenshots" "$1"; }
# Every answer is Return, and a dry run never touches a keyboard.
yes "" | Scripts/measure-key-lights.sh --dry-run > build/measure.log 2>&1 & measure=$!
(for device in Devices/*/; do Scripts/render-device.sh "$device" || exit 1; done) > build/devices.log 2>&1 & devices=$!
draw light & light=$!
"$app/Contents/MacOS/$(basename "$app" .app)" --try-drawing > build/clicks.log 2>&1 & clicks=$!
draw dark & dark=$!
wait $light; drawn=$?
wait $dark || drawn=$?
wait $clicks; clicked=$?
wait $tests; passed=$?
wait $measure; measured=$?
wait $devices; pictured=$?
[ $pictured = 0 ] || tail -5 build/devices.log
[ $clicked = 0 ] || tail -5 build/clicks.log
[ $measured = 0 ] || tail -5 build/measure.log
grep -E "✘|Test run with" build/test.log
echo "tests: $passed, screens: $drawn, clicks: $clicked, measuring: $measured, devices: $pictured"
[ $passed = 0 ] && [ $drawn = 0 ] && [ $clicked = 0 ] && [ $measured = 0 ] && [ $pictured = 0 ]
