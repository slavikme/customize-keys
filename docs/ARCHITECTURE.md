# Architecture

## The path of a key press

```mermaid
flowchart LR
    A[Device] --> B[HIDService]
    B -->|KeyID| C[AppModel]
    C --> D[Gestures]
    D --> E[Matching]
    E --> F[ActionRunner]
    F --> G[SystemEffects]
    G --> H[macOS]
    I[(config.json)] <--> J[ConfigStore]
    J --> C
```

1. `HIDService` reads every input device through IOKit and turns what arrives into a `KeyID`.
2. `AppModel` lights up the device. If the key isn't customized, the press is dropped here.
3. The gesture code decides between a press, a double press and a hold.
4. The best mapping is chosen: one for the app in front beats a general one.
5. `ActionRunner` runs the action, or each step of a sequence, through the `ActionEffects` protocol.
6. `SystemEffects` does the real work. Tests use a fake instead.

Separately, `KeyBlocker` stops the usual job of keys that ask for it.

## Two modules

| Module | Holds | Rule |
|---|---|---|
| `Sources/Core` | Config, keys, gestures, matching, imports, Razer packets | No interface and no hardware, so it can be tested |
| `Sources/App` | Devices, permissions, system effects, SwiftUI views in an AppKit shell | As little logic as possible |

| To change | Look in |
|---|---|
| What the config can contain | `Core/Config.swift`, `Core/ConfigCoding.swift` |
| Reloading, backups | `Core/ConfigStore.swift` |
| Import, export, import review | `Core/ConfigOperations.swift` |
| How keys are named | `Core/KeyID.swift` |
| Press, double press, hold | `Core/Gestures.swift` |
| Reading devices | `App/Services/HIDService.swift` |
| Device files and drawings | `Devices`, `Core/DeviceLibrary.swift` |
| The clickable drawing, painting | `App/Views/InteractiveDrawing.swift`, `App/Views/LightingCard.swift` |
| The serial number on a label | `Core/SerialNumber.swift` |
| Picking keys by pressing them | `Core/Listening.swift`, `App/Services/KeySilencer.swift` |
| Razer | `Core/Vendor.swift`, `App/Services/RazerSupport.swift` |
| Stopping a key's usual job | `App/Services/KeyBlocker.swift` |
| Permissions | `Core/Permissions.swift`, `App/Services/PermissionService.swift` |
| Doing things on the Mac | `App/Services/SystemEffects.swift` |
| Screens | `App/Views` |

## What macOS allows

| Question | Answer |
|---|---|
| What works without permission? | Listing devices, and blocking keyboard and media keys. Reading a device needs Input Monitoring |
| What do sent key presses need? | `CGPreflightPostEventAccess()` must be true. On macOS 27.3 that means "Control Your Entire Mac and All Apps" in System & App Protection Override. `AXIsProcessTrusted()` isn't enough, because it's true even if only one app was allowed |
| Why not the Accessibility list? | Since 27.3 it shows only designated assistive apps. See Apple's [27.3 release notes](https://developer.apple.com/documentation/macos-release-notes/macos-27_3-release-notes) |
| How can one key be blocked on one device? | The `UserKeyMapping` property from Apple's Technical Note TN2450. It covers keyboard and media keys |
| And mouse buttons? | An event tap swallows extra buttons, which needs the control permission. Events don't say which mouse they came from, so each is paired with the press seen on the device |
| Why not take the whole device? | `kIOHIDOptionsTypeSeizeDevice` would mean typing every other key again in software. The one exception is the interface on which a Razer roller scrolls, because it has no keys on it. macOS gives it back if the app exits |

A running app can keep getting an old answer about its permissions. The app starts a second copy of itself
with `--probe-permissions` to get a current one.

## Decisions

- **One config file is the truth.** Edits in the app and in the file take the same path. The app never
  replaces a broken file, and the last working version keeps running.
- **Its own JSON reader** gives a line and column for mistakes, and keeps the order of fields so saved
  files stay readable.
- **Keys are text**, such as `keyboard.f5` or `usage:0x0C/0x00CD`, so a person or an AI can write them and
  any HID control can be expressed.
- **Imports do nothing until reviewed.** The review never trusts names from the file. It shows which key and
  device are really meant, and makes hidden characters visible.
- **Vendor commands are opt-in per model.** `RazerSupport` is the only code that sends anything to a device,
  and only to models listed in `RazerProtocol.models`. Pausing or quitting puts the keyboard back to normal.
- **Lighting is left alone until the user sets it.** The app shows what it reads from the keyboard, not what is in
  the config. It reads after connecting, after a change and when the window comes to the front. Lighting is saved in
  the keyboard's own memory, so the app reads it first and writes only what differs. Only effects tested on the model
  are offered.
- **Colors for single keys need measured positions.** `KeyLights` names the key at each place in a model's grid of
  lights. It comes from `lights` in the model's `device.json`. Until a model has one, the app doesn't offer them, because
  a guessed layout would light the wrong keys. A device file alone never makes the app send anything.
- **Held keys stay in memory.** `HeldControls` knows them only while the window can be seen, and forgets them when the Mac locks or sleeps, or
  while a password field is active. The drawing has two layers, so a key press redraws only the keys that move.
- **Listening uses an event tap, not blocked keys.** Blocking every key would leave the keyboard dead if the app crashed, even at the login screen.
  macOS removes a tap when the app quits and turns it off when the app hangs. Only Caps Lock is blocked, because it changes before a tap sees it.
- **The user's serial number isn't in the config.** It is in the app's preferences, because people share and publish the config folder. It never
  reaches an export, a backup or `status.json`, and `PrivacyTests` checks that.
- **Blocked keys are written down** in `blocked-keys.json`, so a crash can't leave them dead.
- **While the Mac is locked**, only media keys act and nothing is blocked. Presses still reach the app then,
  and a blocked letter could get in the way of a password.
- **Restricted features sit behind `Capability`.** The `AppStore` build configuration compiles without them.
  See [App Store notes](APP_STORE.md).
- **Start at login** belongs to macOS (`SMAppService`), so it isn't in the config file.
- **Menu bar first.** The Dock icon appears only while the window is open.
