---
name: device-layout
description: Use when drawing a keyboard, mouse or other input device for CustomizeKeys from photos, adding or fixing a folder in Devices/, making the front or back SVG, or filling in device.json from a label.
---

# Draw a device from photos

The result is a folder in `Devices/` with a `device.json` and accurate SVGs of the front and, if there are photos of it, the back.
The owner compares it with the real thing, so "roughly right" gets sent back. Measure, don't estimate.

Read first: `docs/DRAWING_DEVICES.md` (what people were asked for), "Device drawings" in `docs/CONFIG.md` (the format), and
`Devices/razer-blackwidow-v4-low-profile-hyperspeed-rz03-0527` (a complete example).

## Always fake the serial number

People send photos with their real serial number in view. That is fine: don't ask them to cover it. Keeping it out of the result is your job.

- **Draw a made-up serial number** in the same place, style and length, with letters as `X` and digits as `0`, such as `XX0000X00000000`.
- **Draw a new square code or barcode** that holds that same made-up text. Never trace the real one, because it can be read back.
- Never write the real number anywhere: not in the SVG, `device.json`, a script, a comment, a commit, a file name or your replies.
- Keep photos, crops and comparison pictures outside the repository or in `build/`, and out of commits and pull requests. For a pull request, use
  pictures of the drawing alone.
- Before you commit, zoom in on the label you drew, and search the files for the real number.

## Ask, don't guess

Ask for what is missing before you draw: the whole front from straight above, close-ups of every area, the lights on in one strong color,
the whole back, and the label. Also ask for the printed version (US, UK...), the USB IDs, and symbols to leave out.
If a photo is distorted or lacks detail, ask for another one taken from farther away with the phone's optical zoom.
Ask again when a legend can't be read or a control can't be named. Don't fill gaps from memory of similar keyboards, or from the maker's pictures.

## Steps

1. **Set the scale.** Units are millimeters. On most full-size keyboards, key centers are 19.05 mm apart. Measure across many keys, then check the total
   against the published size. The front and back need the same `viewBox` size.
2. **Measure from the straight photo, look at the close-ups.** Work out one formula from pixels to millimeters per photo and use it for everything.
   Close-ups are often tilted: scale each from two known points near what you measure. Enlarge crops, and look at them one by one.
3. **Generate the SVG with a script**, kept in `build/`. A correction then changes one number, not a hundred shapes.
4. **Draw the front.** Each key is a `<g data-key="keyboard.a">` with these parts:

   | `data-part` | Use |
   |---|---|
   | `cap` | The key itself. This is what is clicked |
   | `legend` | Symbols that light shines through |
   | `print` | Symbols that are only printed, and never light up |

   Decide between `legend` and `print` from the photo with the lights on: symbols in the light's color are legends, white or gray ones are print.
   Draw legends in their unlit gray, slightly darker than print. Everything outside a control is the body. Unknown names go in `data-name`.
   If the light shines only through a key's symbols and not around it, add `data-light="symbols"` to its `<g>`.
5. **Draw lettering as outlines**, never as `<text>`, so it looks the same on every Mac. Measure the left edge, right edge, baseline and
   capital height of each word or line, then:

   ```bash
   python3 -m venv build/venv && build/venv/bin/pip install shapely
   build/venv/bin/python .claude/skills/device-layout/letters.py "home" 10 18.4 30 3 19
   ```

   Compare the letters with a close-up first: stroke ends, the forms of `g`, `a`, `l`, `1` and `4`, and the spacing. For another style, change the table in a copy.
   `<text>` is fine for Chinese, Japanese and Korean on a label: the Mac's own font draws those.
6. **Draw the back**: the outline, feet, covers, screws, and the label with every line and mark. Copy the text exactly, including its spacing and
   punctuation, and read each number twice from an enlarged crop. The back has no controls.
   Put the made-up serial number in one `<path data-serial="text">` and its square code in one `<path data-serial="code">`. The app replaces
   them if the user types their own, which stays on their Mac.
   There are no gradients. Draw a soft shadow as about 8 strokes on one line, each narrower, at 5% opacity.
7. **Fill in `device.json`.** Name the folder and `id` after the maker, name and model number, and the files after the exact part number:
   `RZ03-05270800-R3M1-front.svg` and `-back.svg`. Put the model number in `model`, and what the label says in the layout's `details`.
   Leave out the serial number, and anything that isn't on the label. Leave out `lights`: a photo can't show which light is
   which. `Scripts/measure-key-lights.sh` finds them, for models the app has commands for.
8. **Compare, fix, repeat.** Put the photo above the drawing at the same scale:

   ```bash
   Scripts/render-device.sh Devices/FOLDER --photo PHOTO --corners "X,Y X,Y X,Y X,Y" --side front
   ```

   Then enlarge matching crops of both and list every difference: position, size, stroke thickness, letter shapes, spacing, color, missing marks.
   Fix the list and compare again, until a crop of a few keys shows nothing left to fix. Expect at least three rounds.
9. **Check.** Run `Scripts/check.sh`. Add a test for the new device to `ShippedDevicesTests`, and a line to the changelog.
   Check that the serial number and square code are the made-up ones.
10. **Show the owner** the comparison: photo, lit and unlit front, back, and the label up close. Say which parts were measured from blurry
    photos. They decide when it matches.

## Mistakes that were made before

| Mistake | Instead |
|---|---|
| A similar font or rounded stroke ends | Outlines measured from a close-up |
| Symbols that light up drawn like printed ones | Look at a photo with the lights on |
| Leaving out logos and small marks | Draw what is on the device. Redraw marks, never copy the maker's files, and tell the owner they are trademarks to consider before publishing |
| Including symbols the owner didn't want, such as a second alphabet | Ask |
| Thin strokes on a small letter table make letters narrow | Use `letters.py`, which corrects for it |
| Checking only the whole picture | Compare enlarged crops |

## Limits of the format

The app reads a small part of SVG and refuses the rest with a message and a line number: no styles, scripts, gradients, images, links or `use`. A file can have
up to 1 MB and 5,000 shapes. Join each line of lettering into one `<path>`. Line ends are flat and corners pointed, as SVG does by default.
