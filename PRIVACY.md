# Privacy

*Last changed: December 28, 2026*

**CustomizeKeys doesn't collect or send anything.** It has no network code, no account, no analytics, no ads and no update check.
What you do with it stays on your Mac. The people who make it never receive any of it, so there is nothing for them to sell, share or lose.

The app is open source, so you can check all of this. One of its tests fails if network code is added.

## Your key presses

To find the keys you customized, macOS has to let the app see every key you press. That's the Input Monitoring permission.

- Each key is compared with your customized keys, in memory, and then forgotten.
- Keys are never saved, logged or sent.
- While the window is open, the drawing of your keyboard shows the keys you are holding down. That is in memory only. It stops when the
  window is closed or covered, when the Mac is locked, and while a password field is active.
- With **Listen** on, the app keeps keys from the rest of your Mac while you pick keys by pressing them. They are treated the same way: used at once, and
  forgotten. It stops when you switch to another app, lock the Mac, close the window or don't press anything for two minutes.
- While the Mac is locked, only media keys work.

## Your serial number

The serial number on a drawing's label is made up. If you type your own, the app draws it on the label, with a matching square code.

- It's saved only in the app's preferences on this Mac, not in the folder with your configuration.
- It's never put in an export, a backup made by the app, `status.json`, a notification or a log.
- To remove it, empty the field and choose Save. Forgetting the device removes it too, unless another device of the same model still shows it.
- A screenshot of the label shows it, so hide it before you share one.

## What is saved on your Mac

In `~/.config/customize-keys`, which only your user account can read:

| File | Holds |
|---|---|
| `config.json` | Your devices, customized keys, actions, colors and settings |
| `backups` | The last working version of your config, and the 20 latest backups |
| `status.json` | For you and AI tools: which devices are connected, their lighting, permissions, and mistakes in the config |
| `blocked-keys.json` | Which keys the app turned off, so it can turn them on again |
| `devices` | Drawings of devices, if you added your own |
| `AI-GUIDE.md`, `config.schema.json` | Help for editing the config. Nothing about you |

In macOS's preferences for the app: your own serial number if you typed one, and whether you see keys as a drawing or a list.
Lighting you choose is also saved in the keyboard itself.

If you connect two devices of the same model, the serial number they report over USB is the only way to tell them apart. In that case it is
saved in `config.json`, and so appears in `status.json` and in exports that use that device.

## When something can leave your Mac

Only when you, or something you set up, does it:

- **Your actions.** A key can open a website, run a command, a shortcut or an AppleScript, or type text. Those can use the internet, and
  what happens then is up to that website or program. The app doesn't add anything to them.
- **Exports.** You choose where the file goes. It holds the keys and actions of one configuration, so look through it for private commands,
  addresses or text before you share it.
- **AI tools.** If you point an AI tool at the config folder, it reads those files under its own privacy policy.
- **Syncing and backups.** If you sync or publish your config folder, for example with other settings, its files go along. Backups of your
  Mac, such as Time Machine, include the folder and the preferences.
- **Links.** “Add a drawing of this device” opens a page on GitHub in your browser.
- **macOS itself.** Apple may check an app when you first open it, and sends crash reports only if you turned that on in System Settings.

## Permissions

| Permission | Why |
|---|---|
| Input Monitoring | To notice your customized keys |
| Control of the Mac | To press keys and buttons for you. Only some actions need it |
| Automation | Only for actions that run an AppleScript or switch light and dark mode |
| Notifications | To tell you when something goes wrong. You can turn this off in Settings |

You can take back any of them in System Settings. The app also looks at which app is in front, only to pick the right action for it.

## Remove everything

Quit the app and delete it, then delete the folder `~/.config/customize-keys`. To delete its preferences too, run this in Terminal:

```sh
defaults delete app.customizekeys.CustomizeKeys
```

## Contributing

Photos, bug reports and code you send to the project on GitHub are public, and GitHub's own privacy policy applies to them. Drawings always
get a made-up serial number, even if a photo shows the real one.

## Changes and questions

Changes to this page are listed in its [history](https://github.com/slavikme/customize-keys/commits/main/PRIVACY.md). Ask questions in an
[issue](https://github.com/slavikme/customize-keys/issues), and report problems [privately](SECURITY.md).
