#!/bin/sh
# Builds, then runs the tests and draws every screen into build/screenshots at the same time.
cd "$(dirname "$0")/.." || exit 1
mkdir -p build
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
xcodegen generate -q || exit 1
build="xcodebuild -project CustomizeKeys.xcodeproj -scheme CustomizeKeys -configuration Debug -derivedDataPath build/dd"
$build -quiet build-for-testing > build/build.log 2>&1 || { grep -E "(error|warning): " build/build.log | sort -u; exit 1; }
$build test-without-building > build/test.log 2>&1 & tests=$!
app=$(ls -d build/dd/Build/Products/Debug/*.app | head -1)
draw() { "$app/Contents/MacOS/$(basename "$app" .app)" --render-screens "$PWD/build/screenshots" "$1"; }
draw light & light=$!
draw dark & dark=$!
wait $light; drawn=$?
wait $dark || drawn=$?
wait $tests; passed=$?
grep -E "✘|Test run with" build/test.log
echo "tests: $passed, screens: $drawn"
[ $passed = 0 ] && [ $drawn = 0 ]
