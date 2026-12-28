# Adding devices

Most devices already work. You only need this for keys that macOS never sees, such as macro keys that wait
for the maker's own software.

## First, see whether it already works

Choose **Add a key** in the app and press the special key. If the app picks it up, you're done. It may have
an odd name, such as `report:04:2000`, which you can change.

If nothing happens, the device probably needs a command to switch those keys on.

> [!CAUTION]
> The wrong command can confuse a device or change its saved settings. Only send commands that are
> documented for your exact model, and never firmware or storage commands. Test only on a device you own.

## Another Razer keyboard

1. Find the product ID, in hexadecimal. Look for the device in `status.json`, or in System Information
   under USB. Cable and dongle often have different IDs.
2. Find the model in [OpenRazer](https://github.com/openrazer/openrazer) and note its transaction ID, often
   `0x1F`, `0x3F` or `0xFF`. Look up the facts, but don't copy its code: it has a different license.
3. Add a line to `RazerProtocol.models` in `Sources/Core/Vendor.swift`:

   ```swift
   Model(name: "Your Model", productIDs: [0x0000], transactionID: 0x1F, rollerProductIDs: []),
   ```

4. Build, run and press the special keys. If a key does nothing, its code is missing from
   `RazerProtocol.keys`. The keyboard sends report `0x04`, followed by the code.
5. Add the IDs to `onlyKnownModels` in `Tests/InputTests.swift`, and new codes to the decoder tests.
6. If the keyboard has a roller that scrolls in special mode, add the product ID to `rollerProductIDs`. First make
   sure nothing else uses that interface. A dongle that also carries a mouse would lose its pointer.
7. Try the lighting. The app offers it for every model in the list, so check that color, brightness and off all work.
8. For colors on single keys, quit the app and run `Scripts/measure-key-lights.sh`. It lights a few columns at a time
   and asks what you see, which takes about 3 minutes. Then put the result in the keyboard's `device.json`, in its folder in
   `Devices`. See [Device drawings](CONFIG.md#device-drawings).
9. Check that the keys return to normal when you pause and when you quit.
10. Add the model to the table in the README and to the changelog.

In your pull request, say which connections you tested (cable, dongle, Bluetooth) and on which macOS version.

To show the keyboard as a drawing too, see [Drawing a device](DRAWING_DEVICES.md).

## Another brand

Razer is the only vendor module so far, and `HIDService` uses it directly. A second one is the moment to put
a protocol between them. Please open an issue first so we can settle its shape. It would cover:

- the exact models it supports
- turning special keys on, and back to normal when the app pauses or quits
- turning them on again after sleep or reconnecting
- decoding input reports into presses and releases

`RazerSupport` shows the last three. Keep packets and decoding in `Sources/Core`, where they can be tested
without the device, and add the keys to `VendorCatalog` so they get names such as `brand.g1`.

If you can't write the code, a [device request](https://github.com/slavikme/customize-keys/issues/new?template=device_support.yml)
with the product IDs still helps.
