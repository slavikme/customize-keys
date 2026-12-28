<div align="center">

<img src="Resources/Assets.xcassets/AppIcon.appiconset/icon-128@2x.png" width="128" alt="CustomizeKeys icon">

# CustomizeKeys

**Make any key do anything.** On any keyboard, mouse, keypad or controller connected to your Mac.

[![CI](https://github.com/slavikme/customize-keys/actions/workflows/ci.yml/badge.svg)](https://github.com/slavikme/customize-keys/actions/workflows/ci.yml)
[![Latest release](https://img.shields.io/github/v/release/slavikme/customize-keys?label=release&color=7A5CFF)](https://github.com/slavikme/customize-keys/releases/latest)
[![Downloads](https://img.shields.io/github/downloads/slavikme/customize-keys/total?color=FF7A4F)](https://github.com/slavikme/customize-keys/releases)
[![License: MIT](https://img.shields.io/github/license/slavikme/customize-keys?color=blue)](LICENSE)
<br>
![macOS 26 or later](https://img.shields.io/badge/macOS-26%2B-000000?logo=apple)
![Apple silicon and Intel](https://img.shields.io/badge/Apple%20silicon%20%7C%20Intel-universal-555555)
![Swift 6](https://img.shields.io/badge/Swift-6-F05138?logo=swift&logoColor=white)
![No dependencies](https://img.shields.io/badge/dependencies-none-2ea44f)
![No network access](https://img.shields.io/badge/network-never-2ea44f)
<br>
[![Open issues](https://img.shields.io/github/issues/slavikme/customize-keys)](https://github.com/slavikme/customize-keys/issues)
[![Last commit](https://img.shields.io/github/last-commit/slavikme/customize-keys)](https://github.com/slavikme/customize-keys/commits/main)
[![Contributions welcome](https://img.shields.io/badge/contributions-welcome-7A5CFF)](CONTRIBUTING.md)
[![Contributor Covenant](https://img.shields.io/badge/Contributor%20Covenant-2.1-4baaaa)](CODE_OF_CONDUCT.md)

[**Download**](https://github.com/slavikme/customize-keys/releases/latest) · [Config reference](docs/CONFIG.md) · [Contribute](CONTRIBUTING.md) · [Report a problem](https://github.com/slavikme/customize-keys/issues/new/choose)

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/keys-dark.png">
  <img src="docs/screenshots/keys-light.png" alt="The Keys screen: devices at the top, and a drawing of the selected keyboard with its lights, where each key can be clicked">
</picture>

</div>

CustomizeKeys is a native app that lives in the menu bar. Press a key, choose what it does, and it works
straight away. It's free, open source, and never sends or saves what you type.

## What it does

### See your keyboard, and click its keys

The app can draw your keyboard as it really looks. Click a key to choose what it does. Or choose Listen and press the
key itself: until you stop, keys only get picked and do nothing else.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/drawing-listened-dark.png">
  <img src="docs/screenshots/drawing-listened-light.png" alt="Listen is on, and W was picked on the drawing by pressing it">
</picture>

### Paint your lights

Pick a color and drag across keys. You can also set the brightness and one color for all keys, or turn the lights off.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/drawing-paint-dark.png">
  <img src="docs/screenshots/drawing-paint-light.png" alt="Painting single keys on the drawing by dragging across them">
</picture>

### Turn it around

See the back, and zoom in to read the label. Its details are listed next to it.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/device-back-dark.png">
  <img src="docs/screenshots/device-back-light.png" alt="The back of the keyboard with its label, and the label's details as text">
</picture>

### Pick a key, then pick an action

Open an app, file or website. Press a shortcut, type text or click. Control media and volume. Lock or
sleep the Mac. Run a command, an Apple Shortcut or an AppleScript.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/add-key-choose-action-dark.png">
  <img src="docs/screenshots/add-key-choose-action-light.png" width="620" alt="Adding a key and choosing its action from a grid">
</picture>

### Do more with one key

A press, a double press and a hold can each do something different. One press can run several actions in
a row. A key can work only in the apps you choose, and most keys can stop doing their usual job.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/edit-sequence-dark.png">
  <img src="docs/screenshots/edit-sequence-light.png" width="620" alt="Editing a key that opens Safari, waits, then presses Command-T">
</picture>

### Keep several setups

Switch between configurations from the window, the menu bar or a key. Copy, export and import them.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/configurations-dark.png">
  <img src="docs/screenshots/configurations-light.png" alt="The Configurations screen">
</picture>

### See what an import would run

Before you import someone else's setup, you see every command, app and key in it.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/import-review-dark.png">
  <img src="docs/screenshots/import-review-light.png" width="620" alt="Reviewing an import, with a command highlighted">
</picture>

### Reach it from the menu bar

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/menu-bar-dark.png">
  <img src="docs/screenshots/menu-bar-light.png" width="340" alt="The menu bar panel">
</picture>

### Let an AI set it up

Everything is in one readable file, `~/.config/customize-keys/config.json`. Save a change and it applies
at once. If the file has a mistake, your last working setup keeps running and the app shows where the
mistake is. Point an AI at `AI-GUIDE.md` in the same folder and ask for what you want. Every option is in
the [config reference](docs/CONFIG.md).

## Install

You need macOS 26 or later.

1. Download the `.dmg` from the [latest release](https://github.com/slavikme/customize-keys/releases/latest).
2. Open it and drag CustomizeKeys onto the Applications folder.
3. Open the app. The first time, macOS asks whether to open an app from the internet. Choose **Open**.

Releases are signed with a Developer ID and notarized by Apple. You can also
[build it yourself](docs/DEVELOPMENT.md).

### Permissions

The welcome guide takes you through these:

| Permission | What it's for |
|---|---|
| **Input Monitoring** | Noticing the keys you press. Required |
| **System & App Protection Override** | Pressing shortcuts, typing and clicking for you, and replacing extra mouse buttons. Optional |

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/onboarding-input-monitoring-dark.png">
  <img src="docs/screenshots/onboarding-input-monitoring-light.png" width="620" alt="The welcome guide asking for Input Monitoring">
</picture>

The second one is called that on macOS 27.3. The app shows the name your version uses.

**Updating from 1.0.0:** macOS asks for both once more, because 1.0.1 is the first version signed with a
Developer ID. If a switch is already on but keys don't work, remove CustomizeKeys from that list and add it
again.

### Uninstall

Quit the app, then move it to the Trash. To remove your setup too, delete `~/.config/customize-keys`.

## Devices

| Device | Support |
|---|---|
| Keyboards, keypads, media keys | Any key macOS can see |
| Mice | Extra buttons and the wheel. Left, right and wheel always keep their usual job |
| Game controllers, pedals, knobs | Buttons, D-pads, analog triggers and dials |
| Razer BlackWidow V4 Low-Profile HyperSpeed | Also M1 to M4, AI, Copilot, the roller and lighting, by cable or dongle but not Bluetooth. Turning the roller needs the cable |

Is a special key missing on your keyboard? [Ask for your device](https://github.com/slavikme/customize-keys/issues/new?template=device_support.yml)
or [add it yourself](docs/ADDING_DEVICES.md).

The drawing and the lighting are for the BlackWidow so far. To get a drawing of your own device,
[send good photos of it](docs/DRAWING_DEVICES.md), or let an AI tool draw it from them.

## Privacy

- Keys are matched in memory and forgotten. They are never logged, saved or sent.
- There is no network code, no analytics and no account.
- While the Mac is locked, only media keys work.

The [privacy policy](PRIVACY.md) lists everything the app saves on your Mac, and the few ways something you set up can use the internet.

## Contribute

Ideas, bug reports, device support and code are all welcome. Start with [CONTRIBUTING.md](CONTRIBUTING.md).

| Read | To learn |
|---|---|
| [Development](docs/DEVELOPMENT.md) | Building, testing, debugging and releasing |
| [Architecture](docs/ARCHITECTURE.md) | How it works, and why it's built that way |
| [Adding devices](docs/ADDING_DEVICES.md) | Unlocking special keys on more hardware |
| [Drawing a device](docs/DRAWING_DEVICES.md) | Photos to take, and turning them into a drawing |
| [App Store notes](docs/APP_STORE.md) | What a sandboxed version would lose |
| [Changelog](CHANGELOG.md) | What changed in each version |

Found a security problem? Please [report it privately](SECURITY.md).

## License and credits

[MIT](LICENSE). The Razer support relies on protocol details documented by the
[OpenRazer](https://github.com/openrazer/openrazer) project.

CustomizeKeys isn't affiliated with or endorsed by Razer, Apple or any other company named here. Their
names and trademarks belong to them.
