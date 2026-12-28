# Development

## Set up

You need macOS 26 or later, Xcode 27.3 or later, and XcodeGen (`brew install xcodegen`). `dmg.sh` also needs Python 3.

```sh
git clone https://github.com/slavikme/customize-keys.git
cd customize-keys
Scripts/check.sh
```

The Xcode project isn't in git. `project.yml` describes it, and the scripts generate it. To work in Xcode:

```sh
xcodegen generate && open CustomizeKeys.xcodeproj
```

Run `xcodegen generate` again after adding, moving or deleting files. The scripts use
`/Applications/Xcode.app` unless you set `DEVELOPER_DIR`.

## Scripts

| Script | What it does |
|---|---|
| `Scripts/check.sh` | Builds, runs the tests, and draws every screen into `build/screenshots` and every device into `build/devices` |
| `Scripts/render-device.sh` | Draws one device folder, or [compares it with a photo](DRAWING_DEVICES.md#3-compare-it-with-your-photo) |
| `Scripts/install.sh` | Builds a release and copies it to `~/Applications`. Quit the app first |
| `Scripts/screenshots.sh` | Copies the README's screens from `build/screenshots` into `docs/screenshots` |
| `Scripts/measure-key-lights.sh` | Finds out which light belongs to which key on a Razer keyboard, by asking you. Quit the app first. `--dry-run` needs no keyboard |
| `Scripts/dmg.sh` | Builds the disk image for a release in `build/` |
| `swift Scripts/make-icon.swift Resources/Assets.xcassets/AppIcon.appiconset` | Redraws the app icon |

## Sign it, so permissions stick

macOS ties permissions to an app's signature. Without an identity the app is signed ad hoc, and macOS
forgets its permissions after every build. A free Apple Development certificate, made in Xcode's account
settings, fixes that. Create `Signing.local.xcconfig`, which git ignores:

```
CODE_SIGN_IDENTITY = <hash from: security find-identity -v -p codesigning>
DEVELOPMENT_TEAM = <your team ID>
```

If you also use the released app, change `APP_BUNDLE_ID` and `APP_CONFIG_FOLDER` in `Branding.xcconfig`
while you work, so the two don't share permissions or a config file. Don't commit that change.

## Test

The tests cover `Sources/Core`: reading and saving config, live reload, imports, key matching, gestures,
Razer packets, permission states and running actions. Actions run against `FakeEffects`, so no test
opens an app or presses a key.

The tests can't cover hardware or permissions. If you change those parts, check them by hand:

- [ ] Input Monitoring: grant it, take it away, and see the app notice both.
- [ ] A shortcut, typed text and a click reach another app.
- [ ] A key with "Stop the key's usual job" does only its new job, and is normal again after you quit.
- [ ] Unplugging and reconnecting a device, and sleeping and waking the Mac.
- [ ] Locking the Mac: only media keys act, and you can type your password.
- [ ] For a Razer keyboard: special keys work, and return to normal when you pause or quit.
- [ ] For its roller: turning changes the volume and doesn't scroll, pressing mutes, and custom actions replace both.
- [ ] For its lighting: the app shows the real brightness before anything is set, and moving the slider keeps the
      current effect. Color, brightness and off work, and come back after unplugging the keyboard. Brightness
      changed on the keyboard shows up in the app.
- [ ] For its key colors: the right keys light up, and the colors come back after turning the lights off and on,
      unplugging the keyboard, and sleep.
- [ ] For its drawing: every key can be clicked and moves when pressed, ⌘ picks several, painting by dragging works and ⌘Z undoes it, and
      nothing moves while a password field is active.
- [ ] For Listen: pressed keys are picked and do nothing else, including media keys, F11, ⌘Tab and Caps Lock. Everything works again after Listen is
      clicked, Esc is held, another app is clicked, the Mac is locked, and the app is force quit. After a force quit, Caps Lock needs the app to be opened again.
- [ ] For a device's **ⓘ** page: resize the window from small to wide and short. The details move to the right, and back.
- [ ] For the serial number: it shows on the label, is still there after a restart, and isn't in `~/.config/customize-keys`.

### Screens

Debug builds can draw every screen off screen from sample data, with no permissions and without touching
your config. `check.sh` does this in light and dark. Add new screens to `Sources/App/ScreenRenderer.swift`.

## Debug

- `~/.config/customize-keys/status.json` shows what the app thinks: config state, devices and permissions.
- `CustomizeKeys.app/Contents/MacOS/CustomizeKeys --probe-permissions` prints the state of Input Monitoring,
  then of control.
- If keys stay blocked after a crash, open the app again. It restores them from `blocked-keys.json`.
  Unplugging the device or restarting the Mac also clears them.

## Add an action

The compiler points you to most of these, because the switches have no default case:

1. `Sources/Core/Action.swift`: the case, its `Kind`, its summary, and any permission or capability it needs.
2. `Sources/Core/ConfigCoding.swift`: reading and writing it.
3. `Sources/Core/ActionRunner.swift`: a method on `ActionEffects`, and the call to it.
4. `Sources/App/Services/SystemEffects.swift`: what really happens.
5. `Sources/Core/ConfigOperations.swift`: its `risk` and `detail` in an import review. Rate it high if it
   could lead to code running. **The compiler won't remind you of this one.**
6. `Sources/App/Views/Components.swift` and `ActionEditor.swift`: its title, hint, symbol and fields.
7. `Schema/config.schema.json`, `Schema/AI-GUIDE.md` and `docs/CONFIG.md`.
8. `Tests`: a round trip in `ConfigTests.swift`, and a run in `InputTests.swift`.

## Rename the app

Edit `Branding.xcconfig`. It sets the name, bundle ID and config folder. The project, scheme and docs keep
the old name, and a new bundle ID needs its permissions granted again.

## Release

For maintainers:

1. Set `MARKETING_VERSION` and raise `CURRENT_PROJECT_VERSION` in `project.yml`.
2. In `CHANGELOG.md`, move "Unreleased" under the new version and date, and update the links at the end.
3. Update the README's screens if they changed: `Scripts/check.sh && Scripts/screenshots.sh`.
4. Merge to `main` and wait for CI to pass.
5. Build the disk image, signed and notarized, then open it and check the window:
   ```sh
   SIGN_IDENTITY=<hash of your Developer ID Application> NOTARY_PROFILE=notary Scripts/dmg.sh
   ```
   `security find-identity -v -p codesigning` lists the hash. The certificate's name doesn't work, because Xcode then also asks for a team.
6. Push a tag, then make the release with that version's notes from `CHANGELOG.md`:
   ```sh
   git tag v1.2.3 && git push origin v1.2.3
   gh release create v1.2.3 build/CustomizeKeys-1.2.3.dmg build/CustomizeKeys-1.2.3.dmg.sha256 --verify-tag
   ```

Releases are made on the maintainer's Mac, so the signing key never leaves it. You need a paid Apple
developer account, a Developer ID Application certificate, and a login saved once with
`xcrun notarytool store-credentials notary`. The certificate shows its owner's name to anyone who looks.
