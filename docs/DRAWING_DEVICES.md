# Drawing a device

CustomizeKeys can show your keyboard as an accurate drawing, front and back. An AI coding tool can make that drawing from
your photos, or you can draw it by hand. The better the photos, the closer the result.

You need the device, a phone, and a copy of this repository. Commands that switch special keys on are a separate job,
covered in [Adding devices](ADDING_DEVICES.md).

## 1. Take the photos

Send as many as you can, as detailed as you can. These are the ones used for the BlackWidow V4 Low-Profile HyperSpeed.

| Photo | What it is for |
|---|---|
| <img src="device-photos/1-front.jpg" width="420" alt="A whole keyboard from straight above, with every edge close to the frame"> | **The whole front, from straight above.** Positions and sizes come from this one. Get every edge in and fill the frame. |
| <img src="device-photos/2-close-up-left.jpg" width="420" alt="A close-up of the lower left keys, with letters sharp enough to trace"> | **Close-ups of every area,** about 6 keys wide, overlapping a little. The shapes of letters and symbols come from these. |
| <img src="device-photos/3-close-up-right.jpg" width="420" alt="A close-up of the navigation keys and keypad, lit in orange, with small white symbols that aren't lit"> | **The lights on, in one strong color.** It shows which symbols light up and which are only printed. |
| <img src="device-photos/4-roller-and-buttons.jpg" width="420" alt="A close-up of a roller, four round buttons and the corner of the keyboard"> | **Everything that isn't an ordinary key:** rollers, round buttons, indicator lights and corners. |
| <img src="device-photos/5-printed-marks.jpg" width="420" alt="A close-up of the maker's name under the keys"> | **Names and marks** printed or engraved on the body. |
| <img src="device-photos/6-back.jpg" width="420" alt="The whole back from straight above, with the serial number covered"> | **The whole back, from straight above,** with the feet folded in. |
| <img src="device-photos/7-label.jpg" width="420" alt="The label, sharp enough to read its smallest line, with the serial number and square code covered"> | **The label, filling the frame.** Its smallest line should be easy to read. |

For sharp, useful photos:

- Hold the phone flat above the device. Step back and zoom in 2×, because a close phone bends the edges.
- Use soft daylight. No flash, no reflections, and no shadow of the phone.
- Clean the keys and tap the screen to focus. Take each photo twice.
- Send the original files. Chat apps shrink photos.
- Say which printed version you have, such as US or UK, and which printed symbols to leave out, if any.

### Cover the serial number first

> [!IMPORTANT]
> A serial number identifies your own device. Makers use it for warranty and support, so keep it private.

Before you give a photo to anyone, including an AI tool:

1. Cover the **serial number** and any **square code or barcode** beside it, which usually holds the same number. Do this in
   **every** photo that shows the label, also where it looks too small to read.
2. Use a **solid shape**. Blur and pixels can sometimes be undone. In Preview, choose **Tools › Annotate › Rectangle** and give it a
   solid fill. Tape on the label before you take the photo works too.
3. Export a **new copy**, and send only that one.
4. Look for other private things: notes on the desk, screens, reflections and papers. Remove the location too: in Preview,
   **Tools › Show Inspector**, then the GPS tab.

The model, part number and approval numbers are the same for everyone with your version, so leave those readable. The drawing
gets a made-up serial number, such as `XX0000X00000000`.

## 2. Make the drawing

### With an AI tool

The repository has a skill for this: [`.claude/skills/device-layout`](../.claude/skills/device-layout/SKILL.md). Claude Code finds
it by itself. For another tool, ask it to read that file first. Then say something like:

> Draw my keyboard from the photos in ~/Pictures/keyboard. It is the US version. Its USB IDs are 1532:02CC and 1532:02C9.

You find the IDs in System Information under USB. A cable and a dongle often have different ones. Keep the photos outside the
repository, so that they are never committed by accident.

### By hand

Any editor that saves plain SVG works. The rules are in
[Device drawings](CONFIG.md#device-drawings), and [the BlackWidow's folder](../Devices/razer-blackwidow-v4-low-profile-hyperspeed-rz03-0527)
is a complete example.

## 3. Compare it with your photo

```bash
Scripts/render-device.sh Devices/your-device --photo ~/Pictures/keyboard/front.jpg --corners "25,30 1955,34 1955,741 24,738"
```

This puts your photo above the drawing at the same scale, and saves the picture in `build/devices`. `--corners` straightens the
photo: give the pixel positions of the device's corners, from the top left and clockwise. Add `--side back` for the back.
Without `--photo` it only draws both sides.

Look at every key, not only the overall picture. Check the shape of the letters, the space between them, which symbols are lit,
and every digit on the label.

## 4. Try it in the app

Copy the folder to `~/.config/customize-keys/devices/`. The app shows it at once, or says what is wrong with it. Select your
device on the Keys page and click the **ⓘ** button.

## 5. Share it

Put the folder in `Devices`, run `Scripts/check.sh` and open a pull request. Attach the picture from step 3, after
checking that the serial number is covered in it. Don't add your photos to the repository.

Names and logos on a device belong to their owners. Redraw them only as they appear on it, and never copy the maker's files.
