# The config file

Everything the app does is in `~/.config/customize-keys/config.json`. Edit it with any
editor, or ask an AI to. Changes apply as soon as the file is saved.

| File | Written by | Purpose |
|---|---|---|
| `config.json` | You, an AI or the app | Settings, devices and every configuration |
| `status.json` | The app | Whether the config loaded, connected devices, permissions |
| `config.schema.json` | The app | JSON Schema, for editors that check as you type |
| `AI-GUIDE.md` | The app | Instructions for an AI editing the file |
| `backups/` | The app | The last 20 versions, and `last-good.json` |
| `blocked-keys.json` | The app | Which keys are switched off, so they can be restored after a crash |

The files are readable only by your user account. The config can be a symlink into a dotfiles folder.

**If an edit is invalid**, the last working version keeps running. The app shows what is wrong
and where, and refuses to overwrite the broken file until you fix it or restore a working one.
Unknown fields are ignored with a warning, and are dropped the next time the app saves.

## Example

```json
{
  "$schema": "./config.schema.json",
  "version": 1,
  "settings": { "paused": false, "notifications": true, "onboardingCompleted": true },
  "activeConfiguration": "everyday",
  "devices": [
    { "id": "mouse", "name": "My mouse", "match": { "vendorID": "0x046D", "productIDs": ["0xB034"] } },
    { "id": "built-in", "name": "MacBook keyboard", "match": { "product": "Apple Internal Keyboard / Trackpad" } }
  ],
  "configurations": [
    {
      "id": "everyday",
      "name": "Everyday",
      "mappings": [
        {
          "device": "mouse",
          "key": "button.4",
          "name": "Thumb button",
          "blockOriginal": true,
          "action": { "type": "system", "command": "missionControl" }
        },
        {
          "device": "built-in",
          "key": "keyboard.f5",
          "name": "F5",
          "gesture": "hold",
          "onlyInApps": ["com.apple.Safari"],
          "description": "Reload, then say so",
          "action": {
            "type": "sequence",
            "steps": [
              { "type": "pressKeys", "keys": "cmd+r" },
              { "type": "wait", "seconds": 0.5 },
              { "type": "showMessage", "text": "Reloaded" }
            ]
          }
        }
      ]
    }
  ]
}
```

## Device drawings

The app can show a device as a drawing if it has a file for it. To add your own, make a folder for it in
`~/.config/customize-keys/devices/`, with a `device.json` and one SVG for each layout. It replaces a shipped device with
the same `id` or USB IDs. If a file can't be used, the shipped one stays.

To make one from photos, see [Drawing a device](DRAWING_DEVICES.md).

| Field in `device.json` | Meaning |
|---|---|
| `format` | Always `1` |
| `id`, `name`, `maker`, `kind` | What the device is. An `id` has only `a` to `z`, `0` to `9` and `-` |
| `model` | Optional. The model number printed on it |
| `match` | The USB IDs to recognize it by |
| `layouts` | One entry for each printed version, with an `id`, a `name` and the `file` to draw it from |
| `back` in a layout | Optional. A drawing of the back, with the same `viewBox` size and no keys |
| `details` in a layout | Optional. What its label says, as a list of `name` and `value`. Leave out the serial number |
| `lights` | Optional. Where each key's light is |

In a drawing, each key is a `<g data-key="keyboard.a">`. Shapes in it have a `data-part`: `cap` for the key itself, `legend` for symbols the
light shines through, or `print` for symbols that are only printed. Units are millimeters. If the light doesn't also shine around a key, add `data-light="symbols"` to its `<g>`.

A drawing can only use `g`, `title`, `rect`, `circle`, `ellipse`, `line`, `polyline`, `polygon`, `path` and `text`, with plain colors such as `#3a3a3c`, and
no styles, links or images. It can have 5,000 shapes, 80,000 points and 1 MB. Two more attributes go on a `<g>`: `data-also` lists other keys the same control sends, and
`data-name` names a control the app can't recognize, instead of `data-key`.

On a drawing of the back, `data-serial="text"` marks the `<path>` of the made-up serial number, and `data-serial="code"` its square code. The app can
then show the user's own there. That number is never in this file.

If a drawing has several printed layouts, `"layout": "uk"` in an entry of `devices` chooses one by its `id`. Without it,
the first is used. Exports leave it out, and imports ignore it.

## Lighting

The brightness and color of a supported Razer keyboard. This belongs to the device, so it stays the same in every
configuration:

```json
{
  "id": "keyboard",
  "match": { "vendorID": "0x1532", "productIDs": ["0x02CC", "0x02C9"] },
  "lighting": { "on": true, "color": "#FF8800", "brightness": 80 }
}
```

| Field | Default | Meaning |
|---|---|---|
| `on` | `true` | `false` turns the lights off |
| `color` | | One steady color, as `#RRGGBB`. Left out, the keyboard keeps its color or effect and only the brightness is set |
| `brightness` | `100` | Percent, for all keys |
| `keys` | | Colors for single keys, such as `{ "keyboard.w": "#FF0000" }`. All other keys have `color`, or white if it is left out |

Without `lighting`, the app shows the keyboard's lighting but never changes it. `status.json` has the current state as
`lightingNow`. With it, the app sets the lights when you change something, when the keyboard connects and when the
Mac wakes. If you change the brightness on the keyboard itself, the app saves that here. Exports leave lighting out,
and imports ignore it.

`keys` works only for models whose key positions have been measured. `status.json` lists the keys that can have a
color as `lightableKeys`, and the app ignores any others. So far only the BlackWidow V4 Low-Profile HyperSpeed has been
measured. The keyboard saves the color for all keys, but probably not those for single keys, so they may last only
until it is unplugged or sleeps without the app running.

## Mapping fields

| Field | Required | Meaning |
|---|---|---|
| `device` | yes | The `id` of an entry in `devices` |
| `key` | yes | Which key; see below |
| `action` | yes | What it does; see below |
| `name` | | Defaults to the key's own name |
| `gesture` | | `press` (default), `doublePress` or `hold` |
| `description` | | Defaults to a sentence made from the action |
| `blockOriginal` | | `true` stops the key's normal effect, where macOS allows it |
| `onlyInApps` | | Bundle identifiers. An app-specific mapping beats a general one |
| `enabled` | | `false` keeps the mapping but switches it off |
| `id` | | Unique in its configuration. Made from the other fields if left out |

## Keys

| Form | Examples |
|---|---|
| `keyboard.` | `a`, `5`, `f1` to `f24`, `return`, `space`, `leftOption`, `keypad5`, `printScreen` |
| `media.` | `playPause`, `next`, `previous`, `volumeUp`, `mute`, `calculator`, `search` |
| `button.` | `1` left, `2` right, `3` middle, `4` and up for extra buttons, and controller buttons |
| `wheel.` | `up`, `down`, `left`, `right` |
| `hat.` | `0` (up) clockwise to `7`, for a D-pad |
| `razer.` | `m1` to `m4`, `ai`, `copilot`, `previous`, `playPause`, `next`, `rollerUp`, `rollerDown`, `rollerPress`. `fn`, `wireless`, `bluetooth` and `battery` can only have a color |
| `usage:` | `usage:0x0C/0x00CD`: any HID control, by usage page and usage |
| `report:` | `report:04:2000`: a raw report from a device with its own protocol |

The Razer roller changes the volume, and mutes when pressed, unless you give it something else to do. `rollerUp` and
`rollerDown` work by cable only, and can't be held. Older `wheel.up` and `wheel.down`
mappings on that keyboard still work, and keep the direction they had: `wheel.up` was turning the roller down.

The easiest way to find a key's name is to add it in the app, then look in the file.

## Actions

| `type` | Fields |
|---|---|
| `openApp` | `app` (bundle identifier or path), `hideIfActive` |
| `openFile` | `path` |
| `openURL` | `url` |
| `pressKeys` * | `keys`, such as `cmd+shift+4` |
| `tapModifier` * | `modifier`, `times` (default 2) |
| `typeText` * | `text` |
| `click` * | `button`: `left`, `right`, `middle`, `back`, `forward`, or `button6` to `button32`; `count` 1 or 2 |
| `media` | `command`: `playPause`, `next`, `previous`, `volumeUp`, `volumeDown`, `mute`, `brightnessUp` *, `brightnessDown` * |
| `system` | `command`: `lockScreen`, `sleepDisplay`, `sleepMac`, `screenSaver`, `missionControl`, `showDesktop`, `screenshot`, `toggleDarkMode` |
| `runCommand` | `command`, run by zsh |
| `runShortcut` | `name` of a shortcut in the Shortcuts app |
| `runAppleScript` | `script` |
| `switchConfiguration` | `configuration`: an id, or `next` |
| `showMessage` | `text` |
| `wait` | `seconds`, up to 60 |
| `sequence` | `steps`: a list of actions |
| `nothing` | none; useful with `blockOriginal` to make a key do nothing |

\* Needs permission to control the Mac.

While the Mac is locked, only keys whose action is `media` work, and no key is blocked.

## Not in the file

- **Start at login** belongs to macOS, so switch it in the app or in System Settings.
- **Permissions** can only be granted by you, in System Settings.
