# Contributing to CustomizeKeys

Thank you for helping. You don't need to write code: clear bug reports, ideas, device details and better
wording are all useful. Everyone taking part follows the [Code of Conduct](CODE_OF_CONDUCT.md).

## Report a bug or ask for something

[Open an issue](https://github.com/slavikme/customize-keys/issues/new/choose) and pick a form. For
security problems, [report privately](SECURITY.md) instead. For questions, use
[Discussions](https://github.com/slavikme/customize-keys/discussions).

Before you paste `config.json` or `status.json`, look through it. It can contain commands, file paths and
device serial numbers.

## Make a change

For anything bigger than a small fix, open an issue first, so we can agree on it before you spend time.

1. Fork the repository, then clone your fork.
2. Install Xcode 27.3 or later, and XcodeGen: `brew install xcodegen`.
3. Create a branch: `git switch -c short-description`.
4. Run `Scripts/check.sh`. It should pass before you change anything.
5. Make your change, with tests.
6. Run `Scripts/check.sh` again, and look at the screens you changed in `build/screenshots`.
7. Open a pull request that says what changed and how you checked it.

[Development](docs/DEVELOPMENT.md) covers running and debugging the app, and [Architecture](docs/ARCHITECTURE.md)
explains how the pieces fit.

## Good places to start

- Issues labelled [`good first issue`](https://github.com/slavikme/customize-keys/labels/good%20first%20issue).
- Another [Razer keyboard, or another brand](docs/ADDING_DEVICES.md).
- A [drawing of your device](docs/DRAWING_DEVICES.md), made from photos.
- A new kind of action. The steps are in [Development](docs/DEVELOPMENT.md#add-an-action).

## What a change needs

**Privacy and safety.** These don't bend:

- Never log, save or send key presses.
- No network code and no analytics.
- Keep the [privacy policy](PRIVACY.md) true. Update it if the app saves something new.
- Send vendor commands only to models on the supported list, which someone has tested.
- Anything an import can do must show in the import review.
- Only media keys work while the Mac is locked.

**Code**

- Logic that can break silently goes in `Sources/Core`, with tests. Hardware, macOS calls and views go in
  `Sources/App`.
- Swift 6 with strict concurrency, and warnings are errors.
- No third-party packages in the app. Please open an issue first if you think one is needed.
- Comments explain why, not what.
- If the config format changes, update `Schema/config.schema.json`, `Schema/AI-GUIDE.md` and
  `docs/CONFIG.md`. Old config files must keep working.

**Interface**

- Write for someone who has never remapped a key. Use short sentences and everyday words.
- Check light and dark mode.
- If macOS can't do something, say so where the person is choosing it.

**Pull requests**

- One topic each, with a commit message that says what the change does ("Add hold time setting").
- Add a line under "Unreleased" in [CHANGELOG.md](CHANGELOG.md) if people will notice the change.
- Say plainly what you couldn't test. Much of this app depends on hardware and permissions that CI doesn't have.
- Don't commit `Signing.local.xcconfig` or anything personal. Git ignores that file.

If you use an AI tool, you're still responsible for understanding and testing what it wrote.

By contributing, you agree that your work is released under the [MIT License](LICENSE).
