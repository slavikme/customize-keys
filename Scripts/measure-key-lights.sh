#!/bin/sh
# Finds out which light belongs to which key on a supported Razer keyboard, by showing colours and asking.
# Quit CustomizeKeys first. Add --dry-run to try the questions without a keyboard.
cd "$(dirname "$0")/.." || exit 1
mkdir -p build
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
xcrun swiftc -swift-version 6 -o build/measure-key-lights Sources/Core/*.swift Scripts/measure-key-lights/main.swift || exit 1
[ "$1" = --build-only ] || exec build/measure-key-lights "$@"
