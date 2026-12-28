# Security

CustomizeKeys can see key presses and run commands, so security reports matter a lot here.

## Report a problem

Please don't open a public issue. [Report it privately on GitHub](https://github.com/slavikme/customize-keys/security/advisories/new),
with the version, your macOS version, and the steps to reproduce it. This is a volunteer project, so
there's no guaranteed response time.

Fixes go into the latest release only.

## What counts

- Key presses being logged, saved or sent anywhere, or anything else that breaks the [privacy policy](PRIVACY.md).
- An imported configuration doing something its review screen didn't show.
- Actions other than media keys running while the Mac is locked.
- Another user on the Mac being able to read or change the config.
- Commands sent to a device that isn't on the supported list.

## What's expected

- Programs running as you can edit `config.json`, and edits apply at once. That's what lets you or an AI
  control the app. A program running as you could already run commands itself.
- Commands you set up run with your own permissions.
