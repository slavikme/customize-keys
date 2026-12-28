# Controlling CustomizeKeys by editing its config

You can change what the user's keys do by editing `config.json` in this folder. The app
reloads it within a moment of saving. There is nothing to restart.

## Steps

1. Read `status.json`. It lists connected devices, each with a ready-made `match`, the
   permissions the app has, and whether the last edit loaded.
2. Edit `config.json`. Keep it valid JSON: no comments, no trailing commas.
3. Read `status.json` again after a second. `config.state` is `ok` or `error`. An error names
   the exact place. The previous version keeps running until you fix it.

Only write `config.json`. The app owns `status.json`, `config.schema.json`, this file and `backups/`.

## Example

```json
{
  "$schema": "./config.schema.json",
  "version": 1,
  "activeConfiguration": "everyday",
  "devices": [
    { "id": "keyboard", "name": "Desk keyboard", "match": { "vendorID": "0x1532", "productIDs": ["0x02CC", "0x02C9"] } }
  ],
  "configurations": [
    {
      "id": "everyday",
      "name": "Everyday",
      "mappings": [
        { "device": "keyboard", "key": "razer.m1", "name": "M1", "action": { "type": "openApp", "app": "com.apple.Safari" } },
        { "device": "keyboard", "key": "keyboard.f5", "name": "F5", "blockOriginal": true,
          "action": { "type": "pressKeys", "keys": "cmd+shift+4" } }
      ]
    }
  ]
}
```

## Rules

- Every `mapping.device` must be the `id` of an entry in `devices`. To add a device, copy its
  `match` from `status.json` and choose an `id`.
- `"layout"` in an entry of `devices` picks the printed version, such as `"uk"`, for a device whose drawing has several.
  Leave it out unless the user asks.
- One key can have several mappings if they differ in `gesture` or `onlyInApps`.
- Keys: `keyboard.a`, `keyboard.f13`, `keyboard.leftOption`, `keyboard.keypad5`, `media.playPause`,
  `button.4`, `wheel.up`, `hat.0`, `razer.m1` to `razer.m4`, `razer.ai`, `razer.copilot`, `razer.rollerUp`,
  `razer.rollerDown`, `razer.rollerPress`. Any other HID control is
  `usage:0x0C/0x00CD` (usage page, then usage).
- Lighting belongs to a device, not a configuration: `"lighting": { "on": true, "color": "#FF8800", "brightness": 80 }`
  in an entry of `devices`. It works only where `status.json` has `supportsLighting`, and `lightingNow` there
  is what the keyboard shows. Leave `color` out to change only the brightness, and `lighting` out to change nothing.
  `"keys": { "keyboard.w": "#FF0000" }` inside it colors single keys, but only those in `lightableKeys` in
  `status.json`. If that is missing, the device can't do it.
- `click` has a `button`: `left`, `right`, `middle`, `back`, `forward`, or `button6` to `button32`.
- `pressKeys`, `tapModifier`, `typeText`, `click` and brightness need the `control`
  permission. If `status.json` says it is not `granted`, tell the user; only they can grant it.
- Commands run as the user, straight away, when the key is pressed. Check with the user before adding
  anything destructive.
- `config.schema.json` has every field and action. Older versions are in `backups/`.
