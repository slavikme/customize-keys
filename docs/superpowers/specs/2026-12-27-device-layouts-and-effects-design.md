# Device layouts and lighting effects

Design for CustomizeKeys. Status: waiting for approval. Items marked **(call)** were decided by the designer, not
requested by the owner.

## Why

Today a device's keys are a list of rows, and single-key colors are picked on a plain grid. The owner wants to see
their real keyboard, with its real lights, and change a key by clicking it. It should be more useful and more fun
than Razer Synapse, and other people should be able to add their own devices, helped by an AI that works from photos.

## Goals

- An accurate, interactive drawing of a device is the main way to customize it.
- A library of devices in the open-source repository that contributors add to without writing Swift.
- An AI skill that turns one or more photos into a layout.
- A base for lighting effects, starting with a fade when a key is pressed.
- It fits any input device: keyboards, mice, keypads, controllers.

## Not goals

- Lighting for other brands. A layout works for any device; lights still need a tested protocol per model.
- More effects than the fade, effects that keep running after the app quits, or combining effects.
- Downloading layouts. The app has no network code, and that stays.
- Editing a layout inside the app.

## What would make it a failure

- Typing feels slower, or key presses are lost, because of lighting traffic.
- A contributed file can run code, reach the network or make the app send commands to an untested device.
- The effect shows bystanders a password.
- Effects wear out the keyboard's saved memory.

## Facts it builds on

- `KeyID` names the controls macOS or a vendor module reports (`keyboard.a`, `razer.m1`, `button.4`) and is what mappings
  use. Fn reports itself, but belongs to the keyboard's own functions.
- `HIDService.onKey` reports down, up and tick by device. The Razer decoder follows one special key at a time, so pressing M2
  while holding M1 looks like M1 was released.
- By cable, the BlackWidow's roller turns arrive as `razer.rollerUp` and `razer.rollerDown`. By dongle they don't. While the app is
  paused, the roller and media keys arrive as ordinary media keys.
- Single-key colors are only in the live picture, never in saved memory. The keyboard probably loses them when it sleeps.
- `Lighting` holds on/off, a color for all keys, brightness, and `keys` for single colors.
- `KeyLights` maps keys to places in the light grid. No model has been measured yet.
- `RazerSupport.Link` waits 60 ms after each command. A full frame is one command per row plus one to show it, about
  seven, so today's path gives roughly two frames a second. This is too slow for a fade.
- `Link.apply` rewrites the *saved* color when returning from single-key colors. Doing that after every fade would
  wear the keyboard's memory.
- The window is at least 900 points wide, with a 196-point sidebar and a 262-point device list. A full-size keyboard
  is about three times as wide as it is tall, so it needs more room than is left.

## Approaches

| | Trade-off | |
|---|---|---|
| **The app reads a small, strict subset of SVG and draws it natively** | Smooth glow, exact clicks, safe with files from strangers. We write a small reader | Picked by the owner |
| Built-in web view | Reads any SVG, but is heavier and riskier with contributed files | |
| SVG as a picture, click areas on top | Quickest, but the two can drift apart and effects are limited | |

## 1. The device folder

```
Devices/
  razer-blackwidow-v4-low-profile-hyperspeed-rz03-0527/
    device.json
    RZ03-05270800-R3M1-front.svg
    RZ03-05270800-R3M1-back.svg
```

These ship inside the app. The same folder form also works in `~/.config/customize-keys/devices/`, is reloaded when
it changes, and wins over a shipped device with the same `id`.

`device.json`:

```json
{
  "format": 1,
  "id": "razer-blackwidow-v4-low-profile-hyperspeed-rz03-0527",
  "name": "BlackWidow V4 Low-Profile HyperSpeed",
  "maker": "Razer",
  "model": "RZ03-0527",
  "kind": "keyboard",
  "match": [{ "vendorID": "0x1532", "productIDs": ["0x02CC", "0x02C9"] }],
  "layouts": [{ "id": "us", "name": "US", "file": "RZ03-05270800-R3M1-front.svg", "back": "RZ03-05270800-R3M1-back.svg",
                "details": [{ "name": "Part number", "value": "RZ03-05270800-R3M1" }] }],
  "lights": ["keyboard.escape - keyboard.f1 ...", "..."]
}
```

- `layouts` is a list because one USB ID can be sold with different printed layouts. The first is the default. If there
  are several, the user can switch, and the choice is saved with the device in `config.json` as `layout`. **(call)**
- `back` is an optional drawing of the other side, and `details` is what the label on that version says. The owner asked for both. The
  serial number is never stored, and the drawing shows a made-up one. An “About this keyboard” window turns the drawing around and zooms.
- `lights` is optional and uses the `KeyLights` text form, one string per row. It replaces `keyLights` in Swift.
- **A device file never unlocks commands.** Lighting is offered only if the model is also in `RazerProtocol.models`.
  Everywhere else `lights` is ignored.

## 2. The SVG subset

- Units are millimeters, set by `viewBox`.
- Each control is a `<g data-key="keyboard.a">`. Shapes inside have `data-part`: `cap` (what is clicked), `legend`
  (symbols the light shines through) or `print` (symbols that are only printed). Everything outside a control is the device's body.
- The roller is three controls: `razer.rollerUp`, `razer.rollerDown` and `razer.rollerPress`.
- `data-also="media.volumeUp"` lists other names the same control can report, for example while the app is paused. They count as the
  same control for showing presses and in the layout check. Actions are always saved under `data-key`. **(call)**
- A control the app can't name has `data-name="Lock"` instead of `data-key`. It is drawn and lit in the color for all
  keys, and clicking it says that it can't be customized. If it gets a name later, only the file changes. **(call)**
- Allowed: `svg`, `g`, `title`, `rect`, `circle`, `ellipse`, `line`, `polyline`, `polygon`, `path`, `text`; plain fills and
  strokes, opacity, and `translate`, `rotate`, `scale` and `matrix`.
- Refused, with a clear message: scripts, styles, images, links, `use`, `foreignObject`, event attributes, doctypes and
  entities, anything unknown, files over 1 MB or with more than 5,000 shapes.
- The BlackWidow's drawing includes the maker's marks on its body, because its owner asked for an exact picture of the
  keyboard. They only show what is printed on the device. All marks and symbols are redrawn, never copied from the maker's files.
- Lines are drawn as SVG does by default: flat ends and pointed corners. Letters on keys are outlines, so they don't depend on
  the fonts a Mac has.
- Keys with a light but a fixed job, such as `razer.fn`, have a `data-key`. They can be colored but not customized.

The reader lives in `Sources/Core`, uses Foundation's `XMLParser` with external entities off, and returns plain shapes, so
it can be tested without a screen.

## 3. The interactive screen

- When the selected device has a layout, the Keys page shows the drawing. A **Drawing / List** switch keeps today's list.
- The device list becomes a compact row above the drawing, so the drawing gets the width. **(call)**
- The details panel is to the right in a wide window and below in a narrow one. **(call)**
- Each key shows its color, scaled by brightness but never too dark to read. Lights off shows neutral keys. If the keyboard
  is running its own effect, keys are neutral with a note. A small mark shows keys that have an action.
- Keys move while they are held. This uses presses in memory only, and only while the window is visible.
- **Click** a key to see its details: every action it has (press, double press, hold, per app), its color, and its
  color when pressed. Adding or editing an action opens today's editor with the key filled in.
- **Command-click** selects several keys, to color them together.
- **Paint** is a tool in the toolbar: choose a color, then click or drag across keys. Outside it, dragging does nothing.
  One Undo reverts one stroke. **(call)**
- Every key can be reached with the arrow keys and by VoiceOver. It respects Reduce Motion.
- A control that doesn't work over the current connection is dimmed and says why ("Turning the roller needs the cable"). This comes
  from the model's Swift definition, not the device file. **(call)**
- Without `lights`, color controls are hidden and everything else works.
- A device without a layout shows the list, with a link to the guide for adding one.
- `KeyColorsSheet` is removed once this replaces it.

## 4. The effects engine

- **An effect is pure code in `Sources/Core`.** It gets each key's normal color, recent presses and the time, and returns
  the colors to show and whether it is still changing. Adding one means one type, its settings and its tests.
- **One engine per device** runs the clock only while something is changing. It feeds the drawing and the keyboard from the
  same colors.
- The drawing runs at screen speed. The keyboard gets the newest colors as fast as it accepts them, and older ones are
  dropped, so it never falls behind. Only rows that changed are sent.
- The first frame after a second without changes is always complete, and so is the first after a reconnect or wake. The
  keyboard may have slept and lost its picture, and it gives no known signal. The app doesn't poll it. **(call)**
- Effects write **only the live picture**, never saved memory. While an effect is on, the keyboard stays in the live
  picture showing normal colors.
- On pausing, quitting or switching the effect off, the last thing sent is the normal colors. With single-key colors, that picture
  stays in place, so painted keys are never wiped. Without them, a live-only command returns to the steady color. Today's rewrite
  of the saved color in `Link.apply` is replaced by the same live-only command.
- Brightness changes and special-key commands go ahead of effect frames.

### Fade on key press

- Pressing a key shows its press color at once. It stays while held, and fades to the key's normal color after release.
- Exception: of the special keys (M1 to M4, AI, media), only the latest one pressed is held, because of how the decoder works.
  Record two held together during the speed measurement. If the keyboard reports both, fix the decoder; if not, document it.
- Pressing again restarts it. A control without a release, such as a roller turn, fades straight away.
- One press color for all keys, plus different ones for chosen keys.
- Duration for the whole keyboard: 0.1 to 10 seconds, 0.6 by default.
- The keyboard's brightness applies to it. With the lights off, it doesn't run.
- If the keyboard has no steady color yet, turning the effect on sets white first and says so.

```json
"lighting": {
  "on": true, "color": "#FF7942", "brightness": 30,
  "effect": { "type": "fade", "color": "#00C8FF", "seconds": 0.6, "keys": { "keyboard.w": "#FF0000" } }
}
```

An unknown `type` gives a warning and is ignored. As with the rest of `lighting`, exports leave it out.

### Privacy

- The effect and the moving keys stop at once, back to normal colors, when macOS reports secure input
  (`IsSecureEventInputEnabled`), when the Mac is locked, and when the user session is inactive. It is checked on every
  press, before anything lights.
- Some apps leave secure input on. The page then says why the effect is paused.
- Not every password field reports itself, so the setting says so in one sentence.
- Held keys are forgotten on disconnect, sleep, lock and pause, so none stays lit.
- Presses are never written, logged or sent anywhere but as colors to the same keyboard.

### Speed comes first

Before the engine is built, measure on the real keyboard, by cable and by dongle, how fast frames are accepted when the app
doesn't wait 60 ms or ask for a reply each time. Meanwhile, type fast and check that no press is lost or late.
By dongle, also compare battery use with the effect on and off.

| Result | What we do |
|---|---|
| 20 or more frames a second | Build as designed |
| 10 to 19 | Build it, and say that short fades look stepped |
| Under 10, or typing suffers | Stop and choose with the owner |

If only the cable is fast enough, the effect is offered only by cable.

## 5. The AI skill, checks and guide

- The skill is `.claude/skills/device-layout/SKILL.md`, in the repository, in plain Markdown so other AI tools can follow it.
- **In:** one or more photos, plus the USB IDs (from `status.json` or System Information).
- **Steps:** correct for perspective, find the size from standard 19.05 mm key spacing where it applies, draw, name every key,
  check, render, compare the render with the photo, fix, repeat.
- **It asks and never guesses** about controls it can't see or name. It leaves `lights` out, since a photo can't show them.
- Photos are not committed, because they may contain personal details. The only exception is the owner's own set in `docs/device-photos`, as
  examples for the guide, with the serial number and its square code covered.
- Done: the skill, `docs/DRAWING_DEVICES.md`, and `Scripts/render-device.sh`, which draws a folder and compares it with a photo.
- `Scripts/check-devices.sh` checks every folder: the allowed SVG subset, valid and unique key names, shapes inside the
  `viewBox`, IDs in the right form, and no two shipped devices claiming the same USB ID. It also renders each layout to a PNG.
  `Scripts/check.sh` runs it, so CI does too.
- **Check this layout** in the app: press every control, and each one turns green. What is left is missing or misnamed.
  Controls without a name are skipped, and controls that need another connection are listed separately.
- `docs/ADDING_DEVICES.md` gets a "Draw your device" section, and the pull request form asks for the render and that check.

## Order

Each step is usable on its own and is approved, installed or released separately.

1. **Layouts:** folder format, SVG reader, the BlackWidow, the interactive screen, painting.
2. **Effects:** the speed measurement, then the engine and the fade.
3. **Contributors:** the skill, checks, "Check this layout" and the guide.
4. **Later:** more effects and more devices.

Before step 1: the current lighting and roller test finishes, including Fn and measuring key lights. The owner supplies one
photo of the keyboard taken from straight above. The BlackWidow is drawn by hand with an AI in step 1, and drawn again from
that photo with the skill in step 3 as the skill's first test.

## Checking it

- **Automated:** SVG reader (including hostile files), device files, choosing a layout, config reading and writing, old configs
  still loading, fade timing (press, hold, release, press again, 0.1 and 10 seconds), and screenshots in light and dark.
- **By hand:** the drawing against the real keyboard, every key named correctly, colors matching, fade by cable and dongle, fast
  typing, password fields, lock, sleep, unplugging mid-fade, the keyboard sleeping by itself, and
  pausing and quitting with and without painted keys.

## Left to the builder

Type and file names, drawing technique, the exact fade curve, visual styling within the app's theme, and how frames are
scheduled, as long as the rules above hold.
