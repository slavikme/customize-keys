# Publishing on the App Store

The full app can't go on the Mac App Store. A reduced version might. For the full app, the usual route is
to distribute it directly, signed with a Developer ID and notarized by Apple.

The App Store requires the sandbox and public APIs. These columns come from Apple's rules and
documentation. The sandboxed version has been compiled but never run, so treat "Likely" as untested.

| Feature | App Store | Why |
|---|---|---|
| Notice keys on any device | Likely | Input Monitoring is available to sandboxed apps, with the USB and Bluetooth entitlements |
| Open apps, files and websites | Mostly | `NSWorkspace` works, but the sandbox limits which files can be opened by path |
| Volume, brightness | Volume likely, brightness risky | Brightness works by pressing the brightness key, so it has the same problem as shortcuts |
| Play, pause, next, previous | No | Uses the private MediaRemote framework |
| Switch configuration, show a message, start at login | Yes | Public API |
| Press shortcuts, type, click | Risky | Sandboxed apps can ask to post events, but review often refuses broad control of the Mac |
| Stop a key's usual job | Unlikely | Changes a system-wide keyboard setting through IOKit |
| Unlock Razer special keys | Unlikely | Needs vendor commands sent to the device, which review may refuse. The entitlement exists |
| Run commands and shortcuts | No | Anything started stays in the app's sandbox, so most commands fail |
| Run AppleScript | No | Needs an exception for each app it controls |
| Lock, sleep, Mission Control | No | Uses private calls or starts system tools |
| Config in `~/.config` | No | It would move into the app's container, or to a folder the user picks |

## How the code is ready for it

- `Capability` in `Sources/Core/Action.swift` lists every restricted feature. The `AppStore` build
  configuration turns them all off, and the interface stops offering them.
- That configuration also uses `Sources/App/AppStore.entitlements`, which turns on the sandbox.
- The direct version loses nothing: its capabilities are all on.

## Still to do for a submission

1. Move the config file and ask the user for a folder if an AI should be able to edit it.
2. Leave the private calls out of the binary. They are switched off, but Apple scans for their names.
3. Run and test the sandboxed version. Then turn capabilities back on one at a time, starting with
   shortcuts, and see what review accepts.
4. Remove Razer's name from the store listing, or get permission to use it.
5. Fill in the privacy label. The answer is that the app collects nothing, as the [privacy policy](../PRIVACY.md) says.
