#if DEBUG
import AppKit
import KeysCore
import SwiftUI

/// Draws every screen to a PNG with sample data. Needs no screen recording permission, and
/// touches no device or real config file.
enum ScreenRenderer {
    /// Never shown, but draws its controls as the front window would.
    private final class FrontWindow: NSWindow {
        override var isKeyWindow: Bool { true }
        override var isMainWindow: Bool { true }
        // AppKit's own controls ask these private questions. This file is left out of release builds.
        @objc func _hasActiveAppearance() -> Bool { true }
        @objc func _hasKeyAppearance() -> Bool { true }
        @objc func hasKeyAppearance() -> Bool { true }
        @objc func _hasActiveControls() -> Bool { true }
    }

    /// Returns whether every screen was drawn and saved.
    static func render(to folder: URL, only: String?) -> Bool {
        var isComplete = true
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for (scheme, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] where only == nil || only == scheme {
            NSApp.appearance = NSAppearance(named: appearance)
            for (name, size, view) in screens() {
                if !save(view, size: size, appearance: appearance, to: folder.appending(path: "\(name)-\(scheme).png")) { print("\(name) wasn't saved"); isComplete = false }
            }
        }
        return isComplete && !isDrawingMissing
    }

    private static var isDrawingMissing = false

    private static func save(_ view: AnyView, size: CGSize?, appearance: NSAppearance.Name, to url: URL) -> Bool {
        let host = NSHostingView(rootView: view.environment(\.appearsActive, true))
        host.frame.size = size ?? host.fittingSize
        let window = FrontWindow(contentRect: host.frame, styleMask: size == nil ? [.borderless] : [.titled, .fullSizeContentView], backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: appearance)
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.contentView = host
        // Let SwiftUI run its first updates.
        for _ in 0..<6 { RunLoop.main.run(until: .now + 0.05); host.layoutSubtreeIfNeeded() }
        guard let image = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return false }
        host.cacheDisplay(in: host.bounds, to: image)
        guard let data = image.representation(using: .png, properties: [:]) else { return false }
        do { try data.write(to: url); return true } catch { return false }
    }

    /// A device of another shape than the BlackWidow.
    private static func madeUp(_ viewBox: String) -> DeviceLibrary.Entry? {
        let size = viewBox.split(separator: " ").compactMap { Double($0) }, folder = FileManager.default.temporaryDirectory.appending(path: "customize-keys-made-up-\(ProcessInfo.processInfo.processIdentifier)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let device = folder.appending(path: "device")
        let body = ##"<rect width="\##(size[2])" height="\##(size[3])" rx="12" fill="#3a3a3c"/>"##
        let button = ##"<g data-key="button.1"><rect data-part="cap" x="8" y="8" width="20" height="20" rx="4" fill="#59595c"/></g>"##
        let details = (1...9).map { #"{ "name": "Detail \#($0)", "value": "What the label says" }"# }.joined(separator: ",")
        let file = #"{ "format": 1, "id": "made-up", "name": "Sample", "maker": "Made-up", "kind": "mouse", "match": [{ "vendorID": "0x0001", "productIDs": ["0x0001"] }], "layouts": [{ "id": "one", "name": "One", "file": "front.svg", "back": "back.svg", "details": [\#(details)] }] }"#
        func svg(_ content: String) -> String { #"<svg xmlns="http://www.w3.org/2000/svg" viewBox="\#(viewBox)">\#(content)</svg>"# }
        do {
            try FileManager.default.createDirectory(at: device, withIntermediateDirectories: true)
            for (name, text) in [("device.json", file), ("front.svg", svg(body + button)), ("back.svg", svg(body))] { try Data(text.utf8).write(to: device.appending(path: name)) }
        } catch { return nil }
        let library = DeviceLibrary(folders: [folder])
        library.problems.forEach { print("The made-up device: \($0.message)") }
        return library.entries.first
    }

    /// Clicks and drags on a drawing with real events, in a window nobody sees. Prints what went wrong, and returns whether all went well.
    static func tryDrawing() -> Bool {
        final class Result { var selection: Set<String> = [], strokes: [(keys: Set<KeyID>, ended: Bool)] = [] }
        let model = sample(), result = Result()
        guard let drawing = model.entry(for: devices[0])?.drawing(nil) else { print("The drawing is missing"); return false }
        let size = CGSize(width: 1000, height: 1000 * drawing.bounds.height / drawing.bounds.width), lightable = Set(drawing.controls.compactMap(\.key))
        var problems: [String] = []
        func check(_ name: String, _ isRight: Bool) { if !isRight { problems.append("\(name): \(result.selection.sorted()) \(result.strokes)") } }
        func open(painting: Bool) -> NSWindow {
            let view = InteractiveDrawing(drawing: drawing, colors: [:], customized: [], unavailable: [], held: { [] }, describe: { _ in "" },
                                          selection: Binding(get: { result.selection }, set: { result.selection = $0 }), open: { _ in },
                                          paint: painting ? { result.strokes.append(($0, $1)) } : nil, lightable: lightable)
            let window = FrontWindow(contentRect: CGRect(origin: CGPoint(x: -9000, y: -9000), size: size), styleMask: .borderless, backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = NSHostingView(rootView: view)
            window.orderBack(nil)
            RunLoop.main.run(until: .now + 0.3)
            return window
        }
        func drag(_ ids: [String], in window: NSWindow) {
            let points = ids.map { id in
                let place = drawing.controls.first { $0.id == id }!.bounds, scale = size.width / drawing.bounds.width
                return CGPoint(x: (place.midX - drawing.bounds.minX) * scale, y: size.height - (place.midY - drawing.bounds.minY) * scale)
            }
            func send(_ type: NSEvent.EventType, _ point: CGPoint) {
                window.sendEvent(NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                                                    context: nil, eventNumber: 0, clickCount: 1, pressure: type == .leftMouseUp ? 0 : 1)!)
                RunLoop.main.run(until: .now + 0.05)
            }
            // The app asks macOS whether ⌘ is held, and someone may be using this Mac right now.
            for _ in 0..<100 where NSEvent.modifierFlags.contains(.command) { RunLoop.main.run(until: .now + 0.1) }
            send(.leftMouseDown, points[0])
            points.dropFirst().forEach { send(.leftMouseDragged, $0) }
            send(.leftMouseUp, points.last!)
        }
        let picking = open(painting: false)
        drag(["keyboard.w"], in: picking); check("Clicking W", result.selection == ["keyboard.w"])
        drag(["razer.m2"], in: picking); check("Clicking M2", result.selection == ["razer.m2"])
        drag(["keyboard.w", "keyboard.e"], in: picking); check("Letting go on another key", result.selection == ["razer.m2"])
        picking.close()
        let painting = open(painting: true)
        drag(["keyboard.a", "keyboard.f"], in: painting)
        check("Painting A to F", result.strokes.last?.ended == true && result.strokes.last?.keys == Set(["a", "s", "d", "f"].compactMap { KeyID("keyboard.\($0)") }) && result.strokes.count(where: \.ended) == 1)
        painting.close()
        // Resizing the window moves the details, and must not end typing the serial number.
        if let entry = model.entry(for: devices[0]) {
            let page = NSHostingView(rootView: DeviceInfoPage(model: model, entry: entry, item: devices[0], draft: "AB1234"))
            let window = FrontWindow(contentRect: CGRect(x: -9000, y: -9000, width: 800, height: 700), styleMask: .borderless, backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = page
            window.orderBack(nil)
            func field(in view: NSView) -> NSTextField? { (view as? NSTextField).flatMap { $0.isEditable ? $0 : nil } ?? view.subviews.lazy.compactMap { field(in: $0) }.first }
            func place(_ field: NSTextField) -> CGFloat { field.convert(field.bounds, to: nil).minX }
            RunLoop.main.run(until: .now + 0.3)
            if let before = field(in: page) {
                window.makeFirstResponder(before)
                let old = place(before)
                window.setContentSize(CGSize(width: 1300, height: 500))
                RunLoop.main.run(until: .now + 0.3)
                if place(before) < old + 400 { problems.append("The details didn't move to the right: \(old) to \(place(before))") }
                if field(in: page) !== before || before.currentEditor() == nil || before.stringValue != "AB1234" { problems.append("Resizing ended typing the serial number") }
            } else { problems.append("There is no field for the serial number") }
            window.close()
        }
        // A letter keeps typing unless the user says otherwise. A key without a usual job doesn't matter.
        if MappingDraft(key: KeyID("keyboard.a")!, on: devices[0]).blockOriginal || !MappingDraft(key: KeyID("razer.m2")!, on: devices[0]).blockOriginal { problems.append("A new action has the wrong start for the key's usual job") }
        // Listening without seeing any keys would only make them dead.
        let blind = sample(permissions: PermissionReading(inputMonitoring: .missing, control: .granted))
        blind.startListening()
        if blind.isListening { blind.stopListening(); problems.append("It listens without Input Monitoring") }
        // An action that can't be saved yet has to say why.
        for kind in KeyAction.Kind.allCases {
            let empty = ActionDraft(kind: kind)
            var sequence = ActionDraft(kind: .sequence)
            sequence.steps = [ActionDraft(kind: .nothing), empty]
            for draft in [empty, sequence] where (draft.built == nil) != (draft.missing != nil) || draft.missing?.contains("Something") == true { problems.append("\(kind): nothing says what is missing") }
        }
        problems.forEach { print($0) }
        return problems.isEmpty
    }

    private static func screens() -> [(String, CGSize?, AnyView)] {
        let window = CGSize(width: 1020, height: 700)
        func main(_ page: Page = .keys, _ change: (AppModel) -> Void = { _ in }) -> AnyView {
            let model = sample(); model.page = page; change(model)
            return AnyView(MainView(model: model))
        }
        func lighting(_ status: LightingStatus) -> AnyView {
            main { model in
                var items = devices
                items[0].saved?.lighting = nil
                model.loadPreview(config, devices: items, permissions: .init(inputMonitoring: .granted, control: .granted), lightingNow: ["razer": status])
            }
        }
        func drawing(_ selected: Set<String>, colors: [KeyID: Lighting.RGB] = [:], held: [String] = [], on: Bool = true, product: Int = 0x02CC, painting: Bool = false, erasing: Bool = false, listening: Bool = false) -> AnyView {
            main { model in
                var changed = config, items = devices, down = HeldControls()
                changed.devices[0].lighting?.keys = colors; changed.devices[0].lighting?.on = on
                items[0].saved = changed.devices[0]
                items[0].connected = items[0].connected.map { old in
                    var hardware = old.hardware
                    hardware.productID = product
                    return ConnectedDevice(id: old.id, hardware: hardware, kind: old.kind, transport: old.transport, location: old.location, vendorState: old.vendorState)
                }
                for key in held { down.down(KeyID(key)!, on: "razer") }
                let now = CurrentLighting(level: on ? 204 : 0, color: colors.isEmpty ? changed.devices[0].lighting?.color : nil, showsKeyColors: !colors.isEmpty)
                model.loadPreview(changed, devices: items, permissions: .init(inputMonitoring: .granted, control: .granted), lightingNow: ["razer": .known(now)], held: down, listening: listening)
                model.selectedControls = selected; model.isPainting = painting; model.isErasing = erasing
            }
        }
        func onboarding(_ step: OnboardingStep, _ permissions: PermissionReading = .init()) -> AnyView {
            AnyView(OnboardingView(model: sample(permissions: permissions), step: step).frame(minWidth: 900, minHeight: 600).tint(Theme.violet).background(Theme.page))
        }
        let ready = PermissionReading(inputMonitoring: .granted, control: .granted)
        func editor(_ draft: MappingDraft, permissions: PermissionReading = ready, capturing: Bool = false) -> AnyView { AnyView(MappingEditor(model: sample(permissions: permissions), draft: draft)) }
        var choosing = MappingDraft()
        choosing.key = KeyID("razer.m3"); choosing.deviceID = "razer"; choosing.name = "M3"
        var unfinished = choosing, unfinishedStep = choosing
        unfinished.action.kind = .openApp; unfinished.onlyInApps = ["com.apple.Safari"]
        unfinishedStep.action.kind = .sequence; unfinishedStep.action.steps = [ActionDraft(.openApp(app: "com.apple.Safari", hideIfActive: false)), ActionDraft(kind: .openURL)]
        let mappings = config.configurations[0].mappings
        func clicking(_ button: MouseButton) -> MappingDraft {
            var draft = MappingDraft(mappings[1])
            draft.action.kind = .click; draft.action.button = button
            return draft
        }
        let shared = ImportCandidate(configurations: [Configuration(id: "shared", name: "Editing", mappings: [
            Mapping(id: "m1", device: "shared", key: KeyID("razer.m1")!, name: "Export", action: .runCommand("~/bin/export-video --quality high")),
            Mapping(id: "m2", device: "shared", key: KeyID("razer.m2")!, name: "Browser", action: .openApp(app: "com.apple.Safari", hideIfActive: false)),
            Mapping(id: "wheel", device: "shared", key: KeyID("wheel.down")!, name: "Notes", action: .openURL("https://example.com")),
            Mapping(id: "next", device: "shared", key: KeyID("razer.next")!, name: "Next Track", action: .media(.next)),
        ])], devices: [SavedDevice(id: "shared", name: "Studio keyboard", match: DeviceMatch(product: "Desk keyboard"))])

        /// As it is inside the app's window: next to the sidebar, below the title bar.
        func info(_ shape: String? = nil, back: Bool = false, zoomed: Bool = false, serial: String? = nil, saved: String = "") -> AnyView {
            let model = sample()
            model.setSerial(saved, for: devices[0])
            guard let entry = shape.map(madeUp) ?? model.entry(for: devices[0]) else { isDrawingMissing = true; return AnyView(Text("The drawing is missing")) }
            return AnyView(HStack(spacing: 0) {
                Sidebar(model: model)
                Divider()
                DeviceInfoPage(model: model, entry: entry, item: devices[0], showsBack: back, isZoomed: zoomed, draft: serial).padding(.horizontal, 24).padding(.top, 28)
            }
            .background(Theme.page).tint(Theme.violet))
        }

        return [
            ("01-onboarding-welcome", window, onboarding(.welcome)), ("02-onboarding-input-monitoring", window, onboarding(.inputMonitoring)),
            ("03-onboarding-control", window, onboarding(.control, .init(inputMonitoring: .granted, control: .partial))),
            ("04-onboarding-finish", window, onboarding(.finish, ready)),
            ("05-keys", window, drawing(["keyboard.w"], colors: sampleColors, held: ["razer.m2"])), ("05b-keys-list", window, main { $0.showsList = true }), ("06-keys-empty", window, main { $0.selectedDeviceID = "hw:pad" }),
            ("06b-keys-roller", window, main { model in
                var changed = config, items = devices
                changed.devices[0].lighting = nil
                changed.configurations[0].mappings = [("razer.rollerUp", KeyAction.pressKeys(KeyCombo("cmd+=")!)), ("razer.rollerDown", .pressKeys(KeyCombo("cmd+-")!)), ("razer.rollerPress", .media(.mute))].map {
                    Mapping(id: $0.0, device: "razer", key: KeyID($0.0)!, name: KeyID($0.0)!.displayName, action: $0.1)
                }
                items[0].saved = changed.devices[0]
                items[0].connected?.rollerScrolls = true
                model.loadPreview(changed, devices: items, permissions: ready, lightingNow: ["razer": .known(CurrentLighting(level: 0x33, color: .init(red: 255, green: 255, blue: 255)))])
            }),
            ("06c-lighting-effect", window, lighting(.known(CurrentLighting(level: 0x80)))), ("06d-lighting-unreadable", window, lighting(.unreadable)),
            ("06e-lighting-off", window, lighting(.known(CurrentLighting(level: 0)))),
            ("07-keys-problems", window, main { $0.loadPreview(config, devices: devices, permissions: .init(inputMonitoring: .granted, control: .missing),
                problem: ConfigError(path: "configurations[0].mappings[2].action.type", message: "“opnApp” is not one of: openApp, openFile, openURL")) }),
            ("08-add-key-listening", nil, editor(MappingDraft())), ("09-add-key-choose-action", nil, editor(choosing)),
            ("09b-add-key-no-app", nil, editor(unfinished)), ("09c-add-key-unfinished-step", nil, editor(unfinishedStep)),
            ("10-edit-sequence", nil, editor(MappingDraft(mappings[3]))), ("11-edit-shortcut-needs-permission", nil, editor(MappingDraft(mappings[1]), permissions: .init(inputMonitoring: .granted))),
            ("12-edit-mouse-button", nil, editor(MappingDraft(mappings[5]))), ("12b-edit-mouse-click", nil, editor(clicking(.forward))),
            // The first one after the separator in the list.
            ("12c-edit-mouse-button-6", nil, editor(clicking(.allCases[5]))),
            ("13-configurations", window, main(.configurations)),
            ("14-import-review", nil, AnyView(ImportReview(model: sample(), pending: .init(source: "Editing.json", candidate: shared)).tint(Theme.violet))),
            ("15-settings", window, main(.settings)), ("16-help", window, main(.help)),
            ("17-menu-bar", nil, AnyView(MenuBarView(model: sample()) { _ in })),
            ("18-menu-bar-problems", nil, AnyView(MenuBarView(model: sample(permissions: .init(inputMonitoring: .missing, control: .needsRelaunch))) { _ in })),
            ("19-permission-helper", nil, AnyView(PermissionHelper(permission: .control) {})), ("20-toast", nil, AnyView(Toast(text: "Work", symbol: "square.stack.3d.up.fill"))),
            ("21-menu-bar-icon", nil, AnyView(HStack(spacing: 20) { ForEach([false, true], id: \.self) { Image(nsImage: AppDelegate.statusImage(hasIssue: $0)) } }.padding().background(Theme.page).scaleEffect(1))),
            ("22-device-front", window, main { $0.showsInfo = true }), ("22b-device-back", window, info(back: true)), ("22c-device-back-zoomed", window, info(back: true, zoomed: true)),
            ("22d-device-serial", window, info(back: true, zoomed: true, serial: "AB1234C56789012")), ("22e-device-serial-saved", window, info(back: true, saved: "AB1234C56789012")),
            ("22f-device-small", CGSize(width: 900, height: 600), info(back: true, zoomed: true, serial: "AB1234C56789012")), ("22g-device-large", CGSize(width: 1600, height: 1100), info(saved: "AB1234C56789012")),
            ("22h-device-short", CGSize(width: 1500, height: 600), info(back: true, saved: "AB1234C56789012")), ("22i-device-short-serial", CGSize(width: 1500, height: 600), info(back: true, zoomed: true, serial: "AB1234C56789012")),
            ("22j-device-short-empty", CGSize(width: 1500, height: 600), info()),
            ("22k-device-square", window, info("0 0 100 100")), ("22l-device-tall", window, info("0 0 60 110")), ("22m-device-tall-window", CGSize(width: 900, height: 1200), info("0 0 60 110")),
            ("22n-device-strip", CGSize(width: 900, height: 600), info("0 0 400 40")),
            ("23-drawing-small", CGSize(width: 900, height: 600), drawing(["razer.m2"])),
            ("23b-drawing-wide", CGSize(width: 1500, height: 800), drawing(["razer.m2"], colors: sampleColors)),
            ("23c-drawing-lights-off", window, drawing([], on: false)), ("23d-drawing-dongle", window, drawing(["razer.rollerUp"], product: 0x02C9)),
            ("23e-drawing-fn", window, drawing(["razer.fn"])), ("23f-drawing-several", window, drawing(["keyboard.a", "keyboard.s", "keyboard.d"], colors: sampleColors)),
            ("23h-drawing-listening", window, drawing([], listening: true)), ("23i-drawing-listened", window, drawing(["keyboard.w"], held: ["keyboard.w"], listening: true)),
            ("23j-drawing-erase", window, drawing([], colors: sampleColors, painting: true, erasing: true)), ("23k-drawing-listening-wide", CGSize(width: 1500, height: 800), drawing([], listening: true)),
            ("23l-drawing-large", CGSize(width: 1500, height: 1000), drawing(["razer.m2"], colors: sampleColors)), ("23m-drawing-short", CGSize(width: 1500, height: 600), drawing(["razer.m2"], colors: sampleColors)),
            ("23n-drawing-short-paint", CGSize(width: 1455, height: 600), drawing(["keyboard.space"], colors: sampleColors, painting: true)),
            ("23g-drawing-paint", window, drawing([], colors: sampleColors, painting: true)),
        ]
    }

    private static let sampleColors = Dictionary(uniqueKeysWithValues: ["w", "a", "s", "d"].map { (KeyID("keyboard.\($0)")!, Lighting.RGB(red: 0xFF, green: 0x73, blue: 0x5C)) }
        + ["escape", "return"].map { (KeyID("keyboard.\($0)")!, Lighting.RGB(red: 0xFF, green: 0xD0, blue: 0x40)) })

    private static func sample(permissions: PermissionReading = .init(inputMonitoring: .granted, control: .granted)) -> AppModel {
        let model = AppModel(folder: FileManager.default.temporaryDirectory.appending(path: "customize-keys-preview"), isPreview: true)
        // Slightly in the future, so the glow is at full strength when drawn.
        model.loadPreview(config, devices: devices, permissions: permissions, activity: ["mouse": .now + 0.2],
                          lastTrigger: Trigger(name: "M2", summary: "Open Safari", date: .now),
                          lightingNow: ["razer": .known(CurrentLighting(level: 204, color: config.devices[0].lighting?.color))])
        model.selectedDeviceID = "razer"
        return model
    }

    private static let devices: [DeviceItem] = {
        @MainActor func item(_ id: String, _ name: String, _ product: String, _ kind: DeviceKind, saved: Bool = true, vendor: VendorState? = nil) -> DeviceItem {
            let connected = ConnectedDevice(id: id, hardware: HardwareID(vendorID: vendor == nil ? 1 : RazerProtocol.vendorID, productID: vendor == nil ? 1 : 0x02CC, product: product), kind: kind, transport: "USB", location: 1, vendorState: vendor)
            return DeviceItem(id: id, name: name, kind: kind, connected: connected, saved: saved ? config.devices.first { $0.id == id } : nil)
        }
        return [item("razer", "Desk keyboard", "Razer BlackWidow V4 Low-Profile HyperSpeed", .keyboard, vendor: .active), item("mouse", "MX Master", "MX Master", .mouse),
                item("hw:pad", "USB Keypad", "USB Keypad", .keypad, saved: false), item("hw:mac", "Apple Internal Keyboard / Trackpad", "Apple Internal Keyboard / Trackpad", .keyboard, saved: false),
                DeviceItem(id: "pedal", name: "Foot pedal", kind: .other, connected: nil, saved: config.devices.last)]
    }()

    private static let config: Config = {
        var config = Config(devices: [("razer", "Desk keyboard"), ("mouse", "MX Master"), ("pedal", "Foot pedal")].map { SavedDevice(id: $0, name: $1, match: DeviceMatch(product: $1)) })
        config.devices[0].lighting = Lighting(color: .init(red: 0x7C, green: 0x5C, blue: 0xFF), brightness: 80)
        func key(_ id: String, _ key: String, _ name: String, _ action: KeyAction, gesture: KeysCore.Gesture = .press, device: String = "razer", apps: [String] = [], block: Bool = false) -> Mapping {
            Mapping(id: id, device: device, key: KeyID(key)!, name: name, gesture: gesture, action: action, blockOriginal: block, onlyInApps: apps)
        }
        config.configurations = [
            Configuration(id: "everyday", name: "Everyday", mappings: [
                key("m1", "razer.m1", "M1", .system(.sleepDisplay)), key("f5", "keyboard.f5", "F5", .pressKeys(KeyCombo("cmd+shift+4")!), block: true),
                key("m2", "razer.m2", "Browser", .openApp(app: "com.apple.Safari", hideIfActive: true)),
                key("m2-hold", "razer.m2", "Browser", .sequence([.openApp(app: "com.apple.Safari", hideIfActive: false), .wait(seconds: 0.5), .pressKeys(KeyCombo("cmd+t")!)]), gesture: .hold),
                key("ai", "razer.ai", "AI", .tapModifier(.option, times: 2), apps: ["com.apple.finder"]),
                key("thumb", "button.4", "Thumb button", .system(.missionControl), device: "mouse", block: true),
            ]),
            Configuration(id: "editing", name: "Video editing", summary: "Timeline shortcuts", mappings: []), Configuration(id: "travel", name: "Travel"),
        ]
        return config
    }()
}
#endif
