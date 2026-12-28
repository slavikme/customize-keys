# Changelog

Versions follow [Semantic Versioning](https://semver.org), and this file follows
[Keep a Changelog](https://keepachangelog.com).

## [Unreleased]

### Added

- Lighting for the Razer BlackWidow V4 Low-Profile HyperSpeed. The app shows the keyboard's real brightness and
  color, and can change either one or turn the lights off. It sets your choice again when the keyboard reconnects or
  the Mac wakes, and follows brightness changed on the keyboard. Until you change something, it only reads.
- Colors for its single keys, including Fn, wireless, Bluetooth and battery, which can't be customized otherwise. `Scripts/measure-key-lights.sh` finds where the lights of another model are.
- Its Copilot key can be customized.
- Its roller can be customized: turn up, turn down and press. Turning needs the cable.
- The Keys screen shows the BlackWidow as a drawing with its real lights. Click a key to see what it does, add an action or change its
  color. Hold ⌘ to pick several, or use Paint and drag across keys. ⌘Z undoes a stroke. Keys you hold down move on the drawing.
  A list of customized keys is still there.
- Listen: press keys on the keyboard to pick them on the drawing. They do nothing else until you stop. Hold one and press others to pick
  several, and hold Esc to stop.
- While listening, painting or erasing, the drawing is on a colored box with a label that says what happens. Each has its own color.
- When Save is off while adding a key, the window says what is still missing.
- Your own serial number on the drawing's label, and first among the keyboard's details, if you type it. It stays on your Mac and is never exported.
- A [privacy policy](PRIVACY.md).
- A picture of the BlackWidow from the front and the back, with its model, part and approval numbers. Turn it around, or click to zoom
  in on its label. Other devices can have one too: [Drawing a device](docs/DRAWING_DEVICES.md) says which photos to take.

### Fixed

- Fn + F11 and Fn + F12 didn't change its brightness while the app was running. Its other Fn functions still need the app
  to be paused.
- Changing the volume from a key didn't show macOS's volume bar. It does now if the app has permission to control the Mac.
- Its roller scrolled, and did nothing when pressed, while the app was running. It changes the volume and mutes again.

### Changed

- Devices are in a row at the top of the Keys screen, which leaves more room for the keyboard.
- The welcome guide shows what a connected BlackWidow can do, and explains the second permission better.
- Import reviews also warn about special keys that have a usual job, such as the roller and media keys.

## [1.0.1] - 2026-12-24

### Changed

- Signed with a Developer ID and notarized by Apple, so macOS opens the app without a warning. macOS asks for
  the app's permissions once more after this update.

## [1.0.0] - 2026-12-23

The first public release.

### Added

- Customize any key, button, wheel or dial on any connected keyboard, mouse, keypad or controller.
- 16 kinds of action, including opening apps, pressing shortcuts, typing, media, commands and Shortcuts.
- A press, a double press and a hold can each do something different on one key.
- Several actions in a row from one key, and keys that work only in chosen apps.
- Stop a key's usual job, on one device only.
- Several configurations, with export, and import that shows everything it would run.
- One config file that reloads when saved, with a JSON Schema, backups and a guide for AIs.
- A welcome guide for permissions, and a warning if one is taken away.
- M1 to M4 and AI on the Razer BlackWidow V4 Low-Profile HyperSpeed.

[Unreleased]: https://github.com/slavikme/customize-keys/compare/v1.0.1...HEAD
[1.0.1]: https://github.com/slavikme/customize-keys/releases/tag/v1.0.1
[1.0.0]: https://github.com/slavikme/customize-keys/releases/tag/v1.0.0
