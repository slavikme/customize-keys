# Device Layouts Implementation Plan (step 1 of the design)

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Show the BlackWidow V4 Low-Profile HyperSpeed as an accurate, clickable drawing on which keys can be customized and painted.

**Architecture:** Each device is a folder with `device.json` and a strict-subset SVG. `Sources/Core` reads and checks both and returns plain values; `Sources/App` draws them with SwiftUI. Actions reuse the existing mapping editor, and colors reuse the existing `Lighting` path.

**Tech Stack:** Swift 6, SwiftUI, Foundation `XMLParser`, CoreGraphics, Swift Testing, XcodeGen. No packages.

**Spec:** `docs/superpowers/specs/2026-12-27-device-layouts-and-effects-design.md`, sections 1 to 3. Effects (4) and contributor tools (5) get their own plans.

## Before starting

- The test on branch `lighting-and-roller` is finished: roller, Fn and `Scripts/measure-key-lights.sh`. Its results are committed.
- The owner has supplied a photo of the keyboard from straight above. Never commit it.
- Work in a new worktree, branch `device-layouts`, cut from `lighting-and-roller`. Copy the spec and this plan to `docs/superpowers/specs/` and `docs/superpowers/plans/` as the first commit.

## Global Constraints

- macOS 26.0 or later; Swift 6 strict concurrency; warnings are errors; no third-party packages; no network code.
- Never log, save or send key presses. Held keys live in memory only.
- A device file never unlocks commands: lighting only for models in `RazerProtocol.models`.
- Old config files must keep working. Config changes also update `Schema/config.schema.json`, `Schema/AI-GUIDE.md` and `docs/CONFIG.md`.
- Redraw marks and symbols that are printed on a device; never copy the maker's files.
- Interface text: short sentences, everyday words. Check light and dark.
- Commits use the repository's configured author and end with the attribution line the session specifies. Nothing is pushed, installed or released without the owner's yes.
- Full check: `Scripts/check.sh`. Expected last line: `tests: 0, screens: 0, measuring: 0`.
- One suite: `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild -project CustomizeKeys.xcodeproj -scheme CustomizeKeys -configuration Debug -derivedDataPath build/dd test -only-testing:CoreTests/<Suite>`. Run `xcodegen generate -q` first when files were added.

## Review Focus

1. A broken layout in the user's own folder: the shipped one is used and the app says what is wrong. (Task 3)
2. An SVG straight from Figma or Illustrator, with `style` attributes, `px` sizes or a `<defs>` block: refused with the line and the reason, never drawn wrongly. (Task 1)
3. Two identical keyboards connected: a press moves keys only on the drawing of the one used. (Task 5)
4. The window at its minimum size, 900 by 600: the whole keyboard is visible and every key can be clicked. (Task 6)
5. A drag that starts on a key and ends outside the drawing: the stroke is saved once and undone once. (Task 7)

## Files

| File | Responsibility |
|---|---|
| `Devices/razer-blackwidow-v4-low-profile-hyperspeed-rz03-0527/{device.json,layout.svg}` | The first device |
| `Sources/Core/DeviceDrawing.swift` | Drawing values, and finding a control at a point |
| `Sources/Core/SVGReader.swift` | Strict SVG subset to `DeviceDrawing` |
| `Sources/Core/DeviceFile.swift` | `device.json` |
| `Sources/Core/DeviceLibrary.swift` | Finding devices in folders, and matching hardware |
| `Sources/Core/HeldControls.swift` | Which keys are down, per device |
| `Sources/App/Views/DeviceDrawingView.swift` | Draws a device, and handles clicks, painting and accessibility |
| `Sources/App/Views/ControlDetails.swift` | The details panel |
| `Tests/LayoutTests.swift` | Tests for all of the above |

---

### Task 1: Read the SVG subset

**Files:** Create `Sources/Core/DeviceDrawing.swift`, `Sources/Core/SVGReader.swift`, `Tests/LayoutTests.swift`

**Interfaces — produces:**

```swift
public struct DeviceDrawing: Equatable, Sendable {
    public enum Command: Equatable, Sendable { case move(CGPoint), line(CGPoint), curve(CGPoint, CGPoint, CGPoint), close }
    public enum Part: String, Sendable { case cap, legend, body }
    public struct Text: Equatable, Sendable { public let string: String, size: CGFloat, anchor: CGFloat /* 0, 0.5 or 1 */, transform: CGAffineTransform }
    public struct Shape: Equatable, Sendable {
        public let part: Part
        public let commands: [Command]      // Empty for text. Transforms are already applied.
        public let text: Text?
        public let fill: Lighting.RGB?, stroke: Lighting.RGB?, lineWidth: CGFloat, opacity: Double
        public var path: CGPath { get }
    }
    public struct Control: Equatable, Sendable, Identifiable {
        public let id: String               // The key's text form, or "name:Fn".
        public let key: KeyID?, also: Set<KeyID>, name: String
        public let shapes: [Shape]
        public var bounds: CGRect { get }   // Of its caps.
    }
    public let bounds: CGRect               // The viewBox, in millimeters.
    public let body: [Shape], controls: [Control]
    public init(svg: Data) throws
    public func control(at point: CGPoint) -> Control?   // The topmost cap that contains it.
}
public struct DrawingError: Error, Equatable, LocalizedError { public let line: Int, message: String }
```

- [ ] **Step 1: Write the failing tests** in `struct SVGReaderTests`, with a helper that wraps content in `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 100 40">`:

```swift
@Test func readsAKey() throws {
    let drawing = try read(#"<rect width="100" height="40"/><g data-key="keyboard.a"><rect data-part="cap" x="10" y="10" width="18" height="18" rx="2"/><text data-part="legend" x="19" y="20" font-size="4" text-anchor="middle">A</text></g>"#)
    #expect(drawing.bounds == CGRect(x: 0, y: 0, width: 100, height: 40))
    #expect(drawing.body.count == 1)
    #expect(drawing.controls.map(\.key) == [KeyID("keyboard.a")])
    #expect(drawing.controls[0].bounds == CGRect(x: 10, y: 10, width: 18, height: 18))
    #expect(drawing.controls[0].shapes[1].text?.string == "A")
}
@Test func appliesNestedTransforms() throws {
    let drawing = try read(#"<g transform="translate(10 5)"><g data-key="keyboard.a" transform="scale(2)"><rect data-part="cap" width="5" height="5"/></g></g>"#)
    #expect(drawing.controls[0].bounds == CGRect(x: 10, y: 5, width: 10, height: 10))
}
@Test func readsNamesAndOtherKeys() throws {
    let drawing = try read(#"<g data-name="Fn"><circle data-part="cap" cx="5" cy="5" r="4"/></g><g data-key="razer.rollerUp" data-also="media.volumeUp"><rect data-part="cap" x="20" width="5" height="5"/></g>"#)
    #expect(drawing.controls.map(\.id) == ["name:Fn", "razer.rollerUp"])
    #expect(drawing.controls[0].key == nil && drawing.controls[1].also == [KeyID("media.volumeUp")!])
}
@Test func findsTheTopmostControl() throws {
    let drawing = try read(#"<g data-key="keyboard.a"><rect data-part="cap" width="20" height="20"/></g><g data-key="keyboard.b"><rect data-part="cap" x="10" width="20" height="20"/></g>"#)
    #expect(drawing.control(at: CGPoint(x: 15, y: 5))?.key == KeyID("keyboard.b"))
    #expect(drawing.control(at: CGPoint(x: 5, y: 5))?.key == KeyID("keyboard.a"))
    #expect(drawing.control(at: CGPoint(x: 50, y: 5)) == nil)
}
@Test(arguments: ["<script/>", "<style/>", "<defs/>", "<image/>", "<use/>", "<a/>", "<foreignObject/>", #"<rect onclick="x"/>"#, #"<rect style="fill:red"/>"#,
                  #"<rect width="10px" height="5"/>"#, #"<rect fill="url(#x)"/>"#, #"<g data-key="keyboard.nope"/>"#, #"<g data-key="keyboard.a"/>"#,
                  #"<g data-key="keyboard.a"><g data-key="keyboard.b"/></g>"#, #"<path d="M 0"/>"#, #"<rect transform="skewX(5)"/>"#])
func refuses(_ content: String) { #expect(throws: DrawingError.self) { try read(content) } }
@Test func refusesDuplicatesEntitiesAndHugeFiles() {
    let key = #"<g data-key="keyboard.a"><rect data-part="cap" width="5" height="5"/></g>"#
    #expect(throws: DrawingError.self) { try read(key + key) }
    #expect(throws: DrawingError.self) { try DeviceDrawing(svg: Data(#"<!DOCTYPE svg [<!ENTITY a "b">]><svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1 1"/>"#.utf8)) }
    #expect(throws: DrawingError.self) { try read(String(repeating: "<rect/>", count: 5_001)) }
    #expect(throws: DrawingError.self) { try DeviceDrawing(svg: Data(count: 1_000_001)) }
}
@Test func saysWhereTheProblemIs() {
    #expect { try read("\n\n<script/>") } throws: { ($0 as? DrawingError)?.line == 3 && $0.localizedDescription.contains("script") }
}
@Test func readsEveryPathCommand() throws {
    let drawing = try read(#"<path d="M0 0h10v10H0V0z m20 0 l5 5 q5 0 5 5 t5 5 c1 1 2 2 3 3 s1 1 2 2 a4 4 0 0 1 4 4"/>"#)
    #expect(drawing.body[0].commands.first == .move(.zero))
    #expect(drawing.body[0].path.boundingBox.minX == 0)
}
```

- [ ] **Step 2:** Run suite `SVGReaderTests`. Expected: build fails, `DeviceDrawing` not found.
- [ ] **Step 3: Implement.** `XMLParser` with `shouldResolveExternalEntities = false`; a stack of transforms and inherited paint; elements and attributes from allow-lists (elements: the spec's list; attributes: geometry, `transform`, `fill`, `stroke`, `stroke-width`, `opacity`, `font-size`, `text-anchor`, `viewBox`, `xmlns`, `id`, `data-key`, `data-also`, `data-name`, `data-part`). Colors are `#RGB`, `#RRGGBB` or `none`. A control needs at least one cap. The body has no `data-part`. Quadratics and arcs become cubics (arc: the endpoint-to-center method in SVG 1.1 appendix F.6).
- [ ] **Step 4:** Run the suite. Expected: PASS.
- [ ] **Step 5:** Commit: "Read a safe subset of SVG for device layouts".

### Task 2: Read device files

**Files:** Create `Sources/Core/DeviceFile.swift`. Modify `Sources/Core/ConfigCoding.swift` (make `ObjectReader` internal), `Sources/Core/Devices.swift` (`DeviceKind: String`). Test `Tests/LayoutTests.swift`

**Interfaces — produces:**

```swift
public struct DeviceFile: Equatable, Sendable {
    public struct Layout: Equatable, Sendable, Identifiable { public let id: String, name: String, file: String }
    public let id: String, name: String, maker: String, kind: DeviceKind
    public let match: [DeviceMatch], layouts: [Layout], lights: KeyLights?
    public static func read(_ text: String) throws -> DeviceFile     // Throws ConfigError with a path.
    public func matches(vendorID: Int?, productIDs: [Int]) -> Bool    // Any product ID in common, same vendor.
}
```

- [ ] **Step 1: Write the failing tests** in `struct DeviceFileTests`, starting from the spec's example JSON with `"lights": ["keyboard.escape - keyboard.f1"]`:
  - `reads`: every field equals the example; `lights?.positions[KeyID("keyboard.f1")!] == .init(row: 0, column: 2)`.
  - `lightsAreOptional`: without `lights`, the result is nil.
  - `refuses`, one argument each, asserting `ConfigError.path`: `format` 2 → `format`; `id` `"Bad Id"` → `id`; `file` `"../x.svg"` → `layouts[0].file`; `file` `"layout.png"` → `layouts[0].file`; empty `layouts` → `layouts`; empty `match` → `match`; `kind` `"toaster"` → `kind`; two layouts with one `id` → `layouts`; lights rows of different length → `lights`.
  - `matchesAnyConnection`: true for `(0x1532, [0x02C9])`; false for `(0x046D, [0x02C9])` and `(0x1532, [])`.
- [ ] **Step 2:** Run suite `DeviceFileTests`. Expected: build fails, `DeviceFile` not found.
- [ ] **Step 3: Implement.** `id` allows `a-z`, `0-9` and `-`. `file` is a plain name ending in `.svg`, without `/`. Each match needs `vendorID` and at least one product ID.
- [ ] **Step 4:** Run the suite and `ConfigTests`. Expected: PASS.
- [ ] **Step 5:** Commit: "Read device files".

### Task 3: Find devices, with the user's own first

**Files:** Create `Sources/Core/DeviceLibrary.swift`. Modify `Sources/Core/Config.swift`, `Sources/Core/ConfigCoding.swift`, `Schema/config.schema.json`, `Schema/AI-GUIDE.md`, `docs/CONFIG.md`. Test `Tests/LayoutTests.swift`, `Tests/ConfigTests.swift`

**Interfaces — produces:**

```swift
public struct DeviceLibrary: Sendable {
    public struct Entry: Sendable { public let file: DeviceFile; public let drawings: [String: DeviceDrawing]   // By layout id.
        public func drawing(_ layout: String?) -> DeviceDrawing? }      // Unknown or nil: the first layout.
    public struct Problem: Equatable, Sendable { public let folder: String, message: String }
    public let entries: [Entry], problems: [Problem]
    public init(folders: [URL])                                         // Later folders win for the same id.
    public func entry(for hardware: HardwareID) -> Entry?
    public func entry(for match: DeviceMatch) -> Entry?                 // For a saved device that isn't connected.
}
// SavedDevice gains: public var layout: String?   (JSON "layout"; left out when nil)
```

- [ ] **Step 1: Write the failing tests** in `struct DeviceLibraryTests`, writing folders under a temporary directory:
  - `usersFolderWins`: the same `id` in both folders with different names → the second folder's name.
  - `brokenUserFileFallsBack`: a broken `layout.svg` in the user's folder → the shipped entry is returned, and `problems` has one item naming the folder and the reason.
  - `missingFoldersAreFine`: a folder that doesn't exist → no entries, no problems.
  - `unknownLayoutUsesTheFirst`.
  - `findsByEitherProductID`: `0x02CC` and `0x02C9` give the same entry.
  - In `ConfigTests`: `layoutIsOptionalAndRoundTrips`, and the existing sample's text doesn't contain `layout`.
- [ ] **Step 2:** Run suites `DeviceLibraryTests` and `ConfigTests`. Expected: build fails, `DeviceLibrary` not found.
- [ ] **Step 3: Implement.** Skip folders that resolve outside their parent. A problem in one folder never stops the others. If two entries in one folder claim the same ID, the first by name wins and the other is a problem.
- [ ] **Step 4:** Run both suites. Expected: PASS.
- [ ] **Step 5:** Commit: "Find device layouts, and let the user add their own".

### Task 4: Draw the BlackWidow

**Files:** Create `Devices/razer-blackwidow-v4-low-profile-hyperspeed-rz03-0527/device.json` and `layout.svg`. Modify `project.yml`, `Sources/Core/Vendor.swift`, `Sources/App/AppModel.swift`, `Sources/App/Services/HIDService.swift`, `Sources/App/Services/RazerSupport.swift`, `docs/ADDING_DEVICES.md`. Test `Tests/LayoutTests.swift`

**Interfaces**
- Consumes: `DeviceLibrary`, `DeviceFile.lights`.
- Produces: `AppModel.library: DeviceLibrary`; `AppModel.entry(for: DeviceItem) -> DeviceLibrary.Entry?`; `HIDService.keyLights: (HardwareID) -> KeyLights?`; `RazerProtocol.Model.unavailable(_ key: KeyID, productID: Int) -> String?`.

- [ ] **Step 1: Write the failing tests** in `struct ShippedDevicesTests`, reading `Devices/` relative to `#filePath`:
  - `allLoad`: at least one entry and no problems.
  - `controlsStayInside`: every control's bounds is inside its drawing's bounds.
  - `blackWidowIsComplete`: its controls include every `razer.` key in `RazerProtocol.keys`, `keyboard.a` to `z`, `0` to `9`, `f1` to `f12`, and `name:Fn`.
  - `lightsAreDrawn`: every key in `lights` is a control in every layout.
  - `rollerNeedsTheCable`: `unavailable(KeyID("razer.rollerUp")!, productID: 0x02C9) == "Turning the roller needs the cable"`; nil for `0x02CC`; nil for `razer.m1` on both.
- [ ] **Step 2:** Run suite `ShippedDevicesTests`. Expected: FAIL, no entries.
- [ ] **Step 3: Draw it** from the owner's photo. Millimeters, 19.05 between key centers. Read the printed layout (US or other) from the photo, and use that as the layout's `id` and `name`. Check overall size against the maker's published dimensions. Roller and media controls get `data-also` with `media.volumeUp`, `media.volumeDown`, `media.mute`, `media.previous`, `media.playPause` and `media.next`. Ask the owner about any legend the photo doesn't show clearly.
- [ ] **Step 4: Move the lights.** Put the measured rows in `device.json`, remove `keyLights` from `RazerProtocol.Model`, and pass them through `HIDService.keyLights`. Ship the folder with `- { path: Devices, type: folder, buildPhase: resources }`. `AppModel` loads the bundle's `Devices`, then `devices` in the config folder, and reloads when either changes. Update step 8 of `docs/ADDING_DEVICES.md`.
- [ ] **Step 5:** Run `Scripts/check.sh`. Expected: `tests: 0, screens: 0, measuring: 0`.
- [ ] **Step 6:** Render the SVG beside the photo and show the owner both. Fix what they point out.
- [ ] **Step 7:** Commit: "Add the BlackWidow V4 Low-Profile HyperSpeed layout".

### Task 5: Colors and held keys

**Files:** Create `Sources/Core/HeldControls.swift`. Modify `Sources/Core/Vendor.swift`, `Sources/App/AppModel.swift`. Test `Tests/LayoutTests.swift`

**Interfaces — produces:**

```swift
public struct HeldControls: Equatable, Sendable {
    public mutating func down(_ key: KeyID, on device: String), up(_ key: KeyID, on device: String)
    public mutating func forget(device: String), forgetAll()
    public func keys(on device: String) -> Set<KeyID>
}
extension Lighting {
    /// Nil if the key's color isn't known: lights off, or the keyboard's own effect.
    public func screenColor(of key: KeyID?, now: CurrentLighting?) -> RGB?
    /// A nil color returns the keys to the color for all keys.
    public func painting(_ keys: Set<KeyID>, _ color: RGB?, base: RGB) -> Lighting
}
// AppModel: private(set) var held: HeldControls   (never written to status.json)
```

- [ ] **Step 1: Write the failing tests** in `struct ScreenStateTests`:
  - `heldKeysStayWithTheirDevice`: `a` down on `one` → empty on `two`; `up` clears it; `forget(device:)` clears only that device.
  - `screenColorFollowsBrightness`: red at 100 → `#FF0000`; at 0 with `on` true → `#590000` (35 percent, so it stays readable); at 50 → `#AC0000`; off → nil; no color and `now` showing an effect → nil; a key with its own color → that color.
  - `paintingKeepsOtherKeys`: painting `w` on a lighting without a color sets `color` to `base` and `keys` to `w` only; painting it nil removes it; painting with the color for all keys still stores it.
- [ ] **Step 2:** Run suite `ScreenStateTests`. Expected: build fails, `HeldControls` not found.
- [ ] **Step 3: Implement.** Scale each channel by `0.35 + 0.65 × brightness / 100`, rounded. In `AppModel.received`, update `held` only while the window is visible, the session is active and `IsSecureEventInputEnabled()` is false; ticks show for 0.15 seconds. Call `forgetAll()` on sleep, lock, pause, secure input and when the window closes, and `forget(device:)` on disconnect.
- [ ] **Step 4:** Run the suite. Expected: PASS.
- [ ] **Step 5:** Commit: "Track held keys and on-screen colors for device drawings".

### Task 6: The drawing on the Keys page

**Files:** Create `Sources/App/Views/DeviceDrawingView.swift`, `Sources/App/Views/ControlDetails.swift`. Modify `Sources/App/Views/KeysPage.swift`, `Sources/App/ScreenRenderer.swift`

**Interfaces**
- Consumes: `AppModel.entry(for:)`, `AppModel.held`, `Lighting.screenColor`, `RazerProtocol.Model.unavailable`, `MappingDraft`.
- Produces:

```swift
struct DeviceDrawingView: View {
    let drawing: DeviceDrawing
    let color: (DeviceDrawing.Control) -> Lighting.RGB?
    let held: Set<KeyID>, customized: Set<KeyID>
    let unavailable: (KeyID) -> String?
    @Binding var selection: Set<String>          // Control ids.
    var paint: ((Set<KeyID>, _ ended: Bool) -> Void)?   // Nil outside the Paint tool.
}
struct ControlDetails: View { let model: AppModel, item: DeviceItem, controls: [DeviceDrawing.Control], edit: (MappingDraft) -> Void }
```

- [ ] **Step 1: Add the screens** to `ScreenRenderer`: `22-drawing` (key W selected, two keys colored, M2 held), `22b-drawing-small` at 900 by 600, `22c-drawing-lights-off`, `22d-drawing-dongle` (roller selected, and one library problem), `22e-drawing-fn`. Run `Scripts/check.sh`. Expected: build fails, `DeviceDrawingView` not found.
- [ ] **Step 2: Lay out the page.** Devices become one row above. A `Drawing | List` picker shows only when there is a layout, and is remembered with `@AppStorage`. Details sit right of the drawing when the page is at least 1,000 points wide, and below it otherwise. A layout picker shows only when the device has several. List keeps today's rows. `DeviceLibrary.problems` show in the page's existing issues area as: "The layout in “<folder>” can't be used: <reason>". Without a layout, List shows with a link, "Add a drawing of this device", to `docs/ADDING_DEVICES.md` on GitHub.
- [ ] **Step 3: Draw it** to fit, keeping its shape. Caps use `screenColor`, or `Theme.cap` when nil; legends pick black or white for contrast; held caps move 1 mm down, or only darken with Reduce Motion; customized keys have a small `Theme.coral` dot; unavailable keys are at 40 percent. Click selects, Command-click adds, a click on the body clears.
- [ ] **Step 4: Fill in the details:** the key's name, every mapping with its gesture and apps, "Add an action" (opens `MappingEditor` with device, key and name filled in), its color with "Use the color for all keys", and any reason it is unavailable. Fn says: "Fn is used for the keyboard's own functions, so it can't be customized." Several keys show only color. Color is hidden without lights.
- [ ] **Step 5: Make it accessible.** Every control is an accessibility element with its name, color and number of actions. Arrow keys move to the nearest control in that direction, and Return opens "Add an action".
- [ ] **Step 6:** Run `Scripts/check.sh`, then look at all ten new images in `build/screenshots`. Expected: check passes; at 900 by 600 the whole keyboard shows and its smallest keys are at least 14 points wide.
- [ ] **Step 7:** Commit: "Show a device as an interactive drawing".

### Task 7: Paint

**Files:** Modify `Sources/App/Views/DeviceDrawingView.swift`, `Sources/App/Views/KeysPage.swift`, `Sources/App/ScreenRenderer.swift`, `README.md`, `CHANGELOG.md`, `docs/ARCHITECTURE.md`. Delete `Sources/App/Views/KeyColors.swift`. Test `Tests/LayoutTests.swift`

**Interfaces**
- Consumes: `Lighting.painting`, `DeviceDrawingView.paint`, `AppModel.setLighting`.
- Produces, in `Sources/Core/DeviceDrawing.swift`: `public struct PaintStroke { public private(set) var keys: Set<KeyID>; public mutating func move(to: CGPoint, in: DeviceDrawing, lightable: Set<KeyID>) }`

- [ ] **Step 1: Write the failing tests** in `struct PaintTests`:
  - `fastDragsSkipNothing`: three keys in a row, `move` to the first's center and then the third's → all three.
  - `leavingTheDrawingKeepsTheStroke`: a key, then a point outside → still that key.
  - `skipsKeysWithoutALight`: a control missing from `lightable` is not added.
- [ ] **Step 2:** Run suite `PaintTests`. Expected: build fails, `PaintStroke` not found.
- [ ] **Step 3: Implement** `PaintStroke`, sampling the line from the last point every 2 mm. Add a `Paint` toggle with a color well and an eraser that returns keys to the color for all keys. Show the stroke at once and call `setLighting` once, when it ends. Register one step with the window's `UndoManager`. Hide Paint without lights.
- [ ] **Step 4:** Remove `KeyColorsSheet`, its button and screen `06f-key-colors`. Add screen `23-paint`. Update the README's screenshots and text, the changelog's "Unreleased" section, and the architecture notes.
- [ ] **Step 5:** Run `Scripts/check.sh`. Expected: `tests: 0, screens: 0, measuring: 0`.
- [ ] **Step 6:** Commit: "Paint key colors on the drawing".

### Task 8: Try it on the real keyboard

Ask the owner before closing their installed app. Back up `~/.config/customize-keys/config.json` first, and reopen the installed app afterwards.

- [ ] Press every key: the right one moves. Hold two at once.
- [ ] Click, Command-click, add an action, edit it, and check that it works.
- [ ] Paint a row, undo it, redo it. Colors on the keyboard match the screen.
- [ ] Type quickly with the window open: nothing is lost or late.
- [ ] Focus a password field: keys on screen stop moving.
- [ ] Pause, unplug, reconnect, sleep and lock: no key stays down.
- [ ] By dongle: the roller's turns are dimmed and say why.
- [ ] Put a broken layout in `~/.config/customize-keys/devices/`: the shipped one is used and the app says what is wrong. Then remove it.
- [ ] VoiceOver reads the keys, and arrow keys move between them.

Report each as passed, failed or not done. Then ask separately about installing it, and about publishing it.
