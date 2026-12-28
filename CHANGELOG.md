# Changelog

Versions follow [Semantic Versioning](https://semver.org), and this file follows
[Keep a Changelog](https://keepachangelog.com).

## [Unreleased]

## [1.1.2] - 2026-12-28

### Fixed

- Choosing Button 6 for "Click the mouse" showed a line instead of its name.

## [1.1.1] - 2026-12-28

### Added

- "Click the mouse" can click all 32 buttons macOS knows, not only left, right and middle. Back and Forward have their own names.

## [1.1.0] - 2026-12-28

See your keyboard in the app, click its keys, and choose its lights. The drawing, lighting and roller are for the Razer BlackWidow V4
Low-Profile HyperSpeed so far. Other devices can get a drawing too.

### Added

**Drawing**

- The Keys screen shows the BlackWidow as an accurate drawing with its real lights. Click a key to see what it does, add an action or
  change its color. Hold ⌘ to pick several. Keys you hold down move on the drawing. The list of customized keys is still there.
- Listen: press keys on the keyboard to pick them on the drawing. They do nothing else until you stop. Hold one and press others to pick
  several, and hold Esc to stop.
- While you listen, paint or erase, the drawing is in a colored box with a label that says what happens. Each has its own color.
- A page about the device, behind the **ⓘ** button: its front and back, and what its label says. Turn it around, or click to zoom in. The
  layout follows the size of the window.
- Your own serial number on the drawing's label, if you type it. It stays on your Mac, outside the config file, and is never exported.
- Drawings of other devices, from `~/.config/customize-keys/devices`. [Drawing a device](docs/DRAWING_DEVICES.md) says which photos to
  take.

**Lighting**

- The app shows the BlackWidow's real brightness and color, and can change either one or turn the lights off. It sets your choice again
  when the keyboard reconnects or the Mac wakes, and follows brightness changed on the keyboard. Until you change something, it only reads.
- Colors for single keys. Use Paint and drag across keys, or the eraser to return them to the color for all keys. ⌘Z undoes a stroke.
  Fn, wireless, Bluetooth and battery can have a color too, though they can't be customized otherwise.
- `Scripts/measure-key-lights.sh` finds where the lights of another Razer model are.

**Keys**

- The BlackWidow's roller can be customized: turn up, turn down and press. Turning needs the cable.
- Its Copilot key can be customized.
- When Save is off while adding a key, the window says what is still missing.

**Privacy**

- A [privacy policy](PRIVACY.md) that lists everything the app saves.

### Fixed

- The BlackWidow's roller scrolled, and did nothing when pressed, while the app was running. It changes the volume and mutes again.
- Fn + F11 and Fn + F12 didn't change its brightness while the app was running. Its other Fn functions still need the app
  to be paused.
- Changing the volume from a key didn't show macOS's volume bar. It does now if the app has permission to control the Mac.

### Changed

- Devices are in a row at the top of the Keys screen, which leaves more room for the keyboard.
- "Works in" is now "Works while using", because it picks the apps a key works in, not the app it opens.
- The welcome guide shows what a connected BlackWidow can do, and explains the second permission better.
- Import reviews also warn about special keys that have a usual job, such as the roller and media keys.
- Exports leave out lighting and the chosen key layout, and imports ignore them.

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

[Unreleased]: https://github.com/slavikme/customize-keys/compare/v1.1.2...HEAD
[1.1.2]: https://github.com/slavikme/customize-keys/releases/tag/v1.1.2
[1.1.1]: https://github.com/slavikme/customize-keys/releases/tag/v1.1.1
[1.1.0]: https://github.com/slavikme/customize-keys/releases/tag/v1.1.0
[1.0.1]: https://github.com/slavikme/customize-keys/releases/tag/v1.0.1
[1.0.0]: https://github.com/slavikme/customize-keys/releases/tag/v1.0.0
