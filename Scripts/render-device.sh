#!/bin/sh
# Draws a device folder to build/devices, exactly as the app reads it. Add --photo to compare it with a photo.
cd "$(dirname "$0")/.." || exit 1
mkdir -p build
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
xcrun swiftc -swift-version 6 -o build/render-device Sources/Core/*.swift Scripts/render-device/main.swift || exit 1
exec build/render-device "$@"
