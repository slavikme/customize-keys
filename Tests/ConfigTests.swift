import Foundation
import Testing
@testable import KeysCore

let sample = """
{
  "version": 1,
  "activeConfiguration": "everyday",
  "devices": [{"id": "kb", "name": "Desk", "match": {"vendorID": "0x1532", "productIDs": ["0x02CC", 713]}}],
  "configurations": [
    {"id": "everyday", "name": "Everyday", "mappings": [
      {"device": "kb", "key": "razer.m1", "action": {"type": "system", "command": "sleepDisplay"}},
      {"device": "kb", "key": "keyboard.f5", "gesture": "hold", "blockOriginal": true, "onlyInApps": ["com.apple.Safari"],
       "action": {"type": "sequence", "steps": [{"type": "pressKeys", "keys": "cmd+shift+4"}, {"type": "wait", "seconds": 0.5}, {"type": "runCommand", "command": "echo hi"}]}}
    ]},
    {"id": "work", "name": "Work", "mappings": [
      {"device": "kb", "key": "razer.m2", "action": {"type": "switchConfiguration", "configuration": "everyday"}}
    ]}
  ]
}
"""

func failure(_ text: String) -> ConfigError? {
    do { _ = try Config.read(text); return nil } catch { return error as? ConfigError }
}

struct ConfigReadingTests {
    @Test func readsAndFillsDefaults() throws {
        let config = try Config.read(sample).config
        let mappings = config.configurations[0].mappings
        #expect(config.devices[0].match.productIDs == [0x02CC, 0x02C9])
        #expect(mappings[0].name == "M1")
        #expect(mappings[0].gesture == .press)
        #expect(mappings[1].action.flattened.count == 3)
        #expect(mappings[1].onlyInApps == ["com.apple.Safari"])
        #expect(config.settings.notifications)
    }

    @Test func roundTrips() throws {
        let config = try Config.read(sample).config
        let again = try Config.read(config.text())
        #expect(again.config == config)
        #expect(again.warnings.isEmpty)
    }

    @Test func layoutIsOptionalAndRoundTrips() throws {
        #expect(try Config.read(sample).config.devices[0].layout == nil)
        #expect(!(try Config.read(sample).config.text().contains("layout")))
        let config = try Config.read(sample.replacingOccurrences(of: "\"name\": \"Desk\",", with: "\"name\": \"Desk\", \"layout\": \"uk\",")).config
        #expect(config.devices[0].layout == "uk")
        #expect(try Config.read(config.text()).config == config)
        // It says which keyboard the user has, so it isn't shared.
        #expect(try #require(config.export("everyday")).contains("layout") == false)
        #expect(try Config.readImport(config.text()).devices[0].layout == nil)
    }

    @Test func lightingIsOptionalAndRoundTrips() throws {
        #expect(try Config.read(sample).config.devices[0].lighting == nil)
        #expect(!(try Config.read(sample).config.text().contains("lighting")))
        func reading(_ lighting: String) -> String { sample.replacingOccurrences(of: "\"name\": \"Desk\",", with: "\"name\": \"Desk\", \"lighting\": \(lighting),") }
        #expect(try Config.read(reading("{}")).config.devices[0].lighting == Lighting())
        let dim = try Config.read(reading("{\"brightness\": 20}")).config
        #expect(dim.devices[0].lighting == Lighting(brightness: 20) && !dim.text().contains("color"), "brightness alone keeps the effect")
        #expect(try Config.read(dim.text()).config == dim)
        let config = try Config.read(reading("{\"on\": false, \"color\": \"#ff8000\", \"brightness\": 40}")).config
        #expect(config.devices[0].lighting == Lighting(on: false, color: .init(red: 255, green: 128, blue: 0), brightness: 40))
        #expect(try Config.read(config.text()).config == config)
        let keys = try Config.read(reading("{\"keys\": {\"razer.m1\": \"#00FF00\", \"keyboard.w\": \"#FF0000\"}}")).config
        #expect(keys.devices[0].lighting == Lighting(color: .white, keys: [KeyID("keyboard.w")!: .init(red: 255, green: 0, blue: 0), KeyID("razer.m1")!: .init(red: 0, green: 255, blue: 0)]))
        #expect(try Config.read(keys.text()).config == keys)
        #expect(failure(reading("{\"keys\": {\"keyboard.nope\": \"#FF0000\"}}"))?.path == "devices[0].lighting.keys")
        #expect(failure(reading("{\"keys\": {\"keyboard.w\": 3}}"))?.path == "devices[0].lighting.keys.keyboard.w")
        #expect(failure(reading("{\"color\": \"red\"}"))?.path == "devices[0].lighting.color")
        #expect(failure(reading("{\"brightness\": 101}"))?.path == "devices[0].lighting.brightness")
        #expect(failure(reading("true"))?.path == "devices[0].lighting")
    }

    @Test func importsAndExportsLeaveLightingOut() throws {
        var config = try Config.read(sample).config
        config.devices[0].lighting = Lighting()
        #expect(try #require(config.export("everyday")).contains("lighting") == false)
        #expect(try Config.readImport(config.text()).devices[0].lighting == nil)
    }

    @Test func namesEveryMouseButton() {
        #expect(MouseButton.allCases.map(\.number) == Array(0..<32))
        #expect(MouseButton.allCases.allSatisfy { MouseButton(rawValue: $0.rawValue) == $0 })
        #expect(["left", "right", "middle", "back", "forward", "button6", "button32"].map { MouseButton(rawValue: $0)?.number } == [0, 1, 2, 3, 4, 5, 31])
        #expect(["", "button0", "button4", "button33"].allSatisfy { MouseButton(rawValue: $0) == nil })
        #expect(KeyAction.click(.left, count: 1).summary() == "Click the left button")
        #expect(KeyAction.click(.back, count: 2).summary() == "Double-click the back button")
        #expect(KeyAction.click(.allCases[31], count: 1).summary() == "Click button 32")
    }

    @Test func everyActionRoundTrips() throws {
        let actions: [KeyAction] = [
            .openApp(app: "com.apple.Safari", hideIfActive: true), .openFile(path: "~/a \"b\"\\c.txt"), .openURL("https://example.com/ü"),
            .pressKeys(KeyCombo("ctrl+option+f13")!), .tapModifier(.rightOption, times: 2), .typeText("héllo\n\t🎹"),
            .click(.middle, count: 2), .click(.back, count: 1), .click(.allCases[31], count: 1), .media(.brightnessUp), .system(.lockScreen), .runCommand("a && b | c"), .runShortcut("X"),
            .runAppleScript("beep"), .switchConfiguration("next"), .showMessage("hi"), .wait(seconds: 0.25), .nothing,
        ]
        #expect(Set(actions.map(\.kind)).union([.sequence]) == Set(KeyAction.Kind.allCases))
        var config = Config(devices: [SavedDevice(id: "d", name: "D", match: DeviceMatch(product: "P"))])
        config.configurations[0].mappings = (actions + [.sequence(actions)]).enumerated().map {
            Mapping(id: "\($0)", device: "d", key: KeyID("keyboard.a")!, name: "A", action: $1)
        }
        #expect(try Config.read(config.text()).config == config)
    }

    @Test func explainsMistakes() {
        #expect(failure("{\n  \"version\": 1,\n}")?.path == "line 3, column 1")
        #expect(failure("{\"version\": 1 \"a\": 2}")?.message.contains("Expected “,”") == true)
        #expect(failure(sample.replacingOccurrences(of: "\"system\"", with: "\"sytem\""))?.path == "configurations[0].mappings[0].action.type")
        #expect(failure(sample.replacingOccurrences(of: "razer.m1", with: "razer.m9"))?.path == "configurations[0].mappings[0].key")
        #expect(failure(sample.replacingOccurrences(of: "cmd+shift+4", with: "cmd+shift"))?.path == "configurations[0].mappings[1].action.steps[0].keys")
        #expect(failure(sample.replacingOccurrences(of: "\"device\": \"kb\", \"key\": \"razer.m1\"", with: "\"device\": \"zz\", \"key\": \"razer.m1\""))?.path == "configurations[0].mappings[0].device")
        #expect(failure(sample.replacingOccurrences(of: "\"activeConfiguration\": \"everyday\"", with: "\"activeConfiguration\": \"gone\""))?.path == "activeConfiguration")
        #expect(failure(sample.replacingOccurrences(of: "\"configuration\": \"everyday\"", with: "\"configuration\": \"gone\""))?.message.contains("gone") == true)
        #expect(failure(sample.replacingOccurrences(of: "\"version\": 1", with: "\"version\": 2"))?.message.contains("newer") == true)
        #expect(failure(sample.replacingOccurrences(of: "\"seconds\": 0.5", with: "\"seconds\": 900"))?.message.contains("between") == true)
        #expect(failure("") != nil)
        #expect(failure("[]") != nil)
    }

    @Test func warnsAboutTyposButStillLoads() throws {
        let reading = try Config.read(sample.replacingOccurrences(of: "\"blockOriginal\"", with: "\"blockOrignal\""))
        #expect(reading.warnings == ["configurations[0].mappings[1].blockOrignal: unknown field, ignored"])
    }

    @Test func rejectsDuplicates() {
        #expect(failure(sample.replacingOccurrences(of: "\"id\": \"work\"", with: "\"id\": \"everyday\""))?.message.contains("twice") == true)
        #expect(failure("{\"version\": 1, \"version\": 1}")?.message.contains("twice") == true)
    }

    @Test func parsesUnicodeEscapes() throws {
        #expect(try JSONValue.parse(#""\ud83c\udfb9\u00e9""#) == .string("🎹é"))
        #expect(throws: JSONSyntaxError.self) { try JSONValue.parse(#""\ud83c""#) }
        #expect(throws: JSONSyntaxError.self) { try JSONValue.parse("01") }
        #expect(throws: JSONSyntaxError.self) { try JSONValue.parse(String(repeating: "[", count: 5000)) }
    }

    @Test func exampleInGuideIsValid() throws {
        let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        for name in ["Schema/AI-GUIDE.md", "docs/CONFIG.md"] {
            let text = try String(contentsOf: root.appending(path: name), encoding: .utf8)
            let blocks = text.components(separatedBy: "```json\n").dropFirst().compactMap { $0.components(separatedBy: "```").first }
            let whole = blocks.filter { $0.contains("\"version\"") }
            #expect(!whole.isEmpty)
            for block in whole { #expect(try Config.read(block).warnings.isEmpty) }
        }
    }

    /// The schema is written by hand, so make sure it knows every action and command.
    @Test func schemaCoversEveryChoice() throws {
        let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let text = try String(contentsOf: root.appending(path: "Schema/config.schema.json"), encoding: .utf8)
        _ = try JSONValue.parse(text)
        let words = KeyAction.Kind.allCases.map(\.rawValue) + MediaCommand.allCases.map(\.rawValue) + SystemCommand.allCases.map(\.rawValue)
            + ModifierKey.allCases.map(\.rawValue) + Gesture.allCases.map(\.rawValue) + MouseButton.allCases.map(\.rawValue) + ["layout"]
        for word in words { #expect(text.contains("\"\(word)\""), "schema is missing \(word)") }
    }
}

struct ConfigurationManagementTests {
    @Test func cloneIsIndependent() throws {
        var config = try Config.read(sample).config
        let id = config.cloneConfiguration("everyday")
        #expect(id == "everyday-copy")
        #expect(config.configurations.map(\.id) == ["everyday", "everyday-copy", "work"])
        #expect(config.configurations[1].mappings == config.configurations[0].mappings)
        let second = config.cloneConfiguration("everyday")
        #expect(second == "everyday-copy-2")
        try config.validate()
    }

    @Test func deleteKeepsTheConfigValid() throws {
        var config = try Config.read(sample).config
        let deleted = config.deleteConfiguration("everyday")
        #expect(deleted)
        #expect(config.activeConfiguration == "work")
        #expect(config.configurations[0].mappings[0].action == .switchConfiguration("next"))
        try config.validate()
        let deletedLast = config.deleteConfiguration("work")
        #expect(!deletedLast)
    }

    @Test func exportThenImport() throws {
        var config = try Config.read(sample).config
        let text = try #require(config.export("everyday"))
        let candidate = try Config.readImport(text)
        #expect(candidate.devices.count == 1)

        let ids = config.add(candidate)
        #expect(ids == ["everyday-2"])
        #expect(config.activeConfiguration == "everyday")
        #expect(config.devices.count == 1, "the same device should be reused")
        try config.validate()

        var fresh = Config()
        fresh.devices = [SavedDevice(id: "kb", name: "Other", match: DeviceMatch(vendorID: 1, productIDs: [2]))]
        _ = fresh.add(candidate)
        #expect(fresh.devices.map(\.id) == ["kb", "kb-2"])
        #expect(fresh.configurations.last?.mappings.allSatisfy { $0.device == "kb-2" } == true)
        try fresh.validate()
    }

    @Test func importingAWholeConfigKeepsInternalLinks() throws {
        var config = try Config.read(sample).config
        let ids = config.add(try Config.readImport(sample))
        #expect(ids == ["everyday-2", "work-2"])
        #expect(config.configurations.last?.mappings[0].action == .switchConfiguration("everyday-2"))
        try config.validate()
    }

    @Test func importedLinksToOutsideNeverReachUnrelatedConfigurations() throws {
        let source = try Config.read(sample).config
        var config = source
        let text = try #require(source.export("work"))
        _ = config.add(try Config.readImport(text))
        #expect(config.configurations.last?.mappings[0].action == .switchConfiguration("next"))
    }

    @Test func reviewShowsEverythingHiddenInSequences() throws {
        let review = try Config.readImport(sample).review()
        #expect(review.count == 5)
        #expect(review.filter { $0.risk == .high }.map(\.detail) == ["Press ⇧⌘4", "echo hi"])
    }

    @Test func reviewListsEveryMapping() throws {
        var candidate = try Config.readImport(sample)
        candidate.configurations[0].mappings[0].action = .sequence([.sequence([])])
        let review = candidate.review()
        for mapping in candidate.configurations.flatMap(\.mappings) { #expect(review.contains { $0.mapping == mapping }) }
        #expect(review[0].action == .nothing)
    }

    @Test func reviewRatesIndirectWaysToRunCode() {
        func risk(_ action: KeyAction, inside whole: KeyAction? = nil) -> ReviewItem.Risk {
            ReviewItem(configuration: "", device: "", mapping: Mapping(id: "a", device: "d", key: KeyID("keyboard.f5")!, name: "a", action: whole ?? action), action: action).risk
        }
        let press = KeyAction.pressKeys(KeyCombo("return")!)
        for action in [KeyAction.typeText("x"), .openFile(path: "~/a.command"), .openURL("file:///a.command"), .openURL("shortcuts://run"),
                       .openApp(app: "/tmp/a.app", hideIfActive: false), .openApp(app: "/Applications/../tmp/a.app", hideIfActive: false)] {
            #expect(risk(action) == .high)
        }
        #expect(risk(press) == .medium)
        #expect(risk(press, inside: .sequence([.openApp(app: "com.apple.Terminal", hideIfActive: false), press])) == .high)
        #expect(risk(.openURL("https://example.com")) == .medium)
        #expect(risk(.openApp(app: "/Applications/A.app", hideIfActive: false)) == .medium)
    }

    @Test func reviewNamesTheRealKey() {
        let mapping = Mapping(id: "a", device: "d", key: KeyID("keyboard.a")!, name: "F13", gesture: .hold, action: .nothing, blockOriginal: true)
        let item = ReviewItem(configuration: "", device: "Desk\u{202E}", mapping: mapping, action: .nothing)
        #expect(item.trigger == "A · Hold · on Desk⟨U+202E⟩ · replaces its usual job")
        #expect(item.isEverydayKey)
    }

    @Test func reviewWarnsAboutEveryKeyAlreadyInUse() throws {
        func warns(_ key: String) throws -> Bool {
            let mapping = Mapping(id: "a", device: "d", key: try #require(KeyID(key)), name: "a", action: .nothing)
            return ReviewItem(configuration: "", device: "", mapping: mapping, action: .nothing).isEverydayKey
        }
        for key in ["keyboard.a", "keyboard.leftShift", "keyboard.escape", "keyboard.f5", "wheel.down", "button.1", "button.2", "media.playPause", "usage:0x07/0x0052", "razer.rollerUp"] {
            #expect(try warns(key), "\(key)")
        }
        for key in ["razer.m1", "report:04:2000", "keyboard.f13", "keyboard.f24"] { #expect(try !warns(key), "\(key)") }
    }

    @Test func reviewNeverTrustsTheFilesDeviceNames() throws {
        let hardware = HardwareID(vendorID: 0x1532, productID: 0x02CC, product: "BlackWidow")
        var candidate = try Config.readImport(sample)
        candidate.devices[0].name = "Foot pedal” · only in Finder"
        func device(_ saved: [SavedDevice] = [], _ connected: [(name: String, hardware: HardwareID)] = []) -> String {
            candidate.review(saved: saved, connected: connected)[0].device
        }
        let rule = "(any device with vendor 0x1532, product 0x02CC or 0x02C9)"
        #expect(device() == "a device that isn't connected, which the file calls “Foot pedal' · only in Finder” \(rule)")
        #expect(device([], [("Main keyboard", hardware), ("Mouse", HardwareID(vendorID: 1, productID: 1))]) == "“Main keyboard” \(rule)")
        #expect(device([SavedDevice(id: "x", name: "Mine", match: candidate.devices[0].match)]) == "“Mine”")
        candidate.devices[0].match = DeviceMatch(vendorID: 0x1532)
        #expect(device([], [("Main keyboard", hardware)]) == "“Main keyboard” (any device with vendor 0x1532)")
    }

    @Test func reviewRevealsDeceptiveCharacters() {
        #expect(ReviewItem.revealed("a\u{202E}b\nc") == "a⟨U+202E⟩b⏎\nc")
    }

    @Test func refusesUnrelatedFiles() {
        #expect(throws: ConfigError.self) { try Config.readImport("{\"a\": 1}") }
        #expect(throws: ConfigError.self) { try Config.readImport("nope") }
    }
}

@MainActor
struct ConfigStoreTests {
    let folder = FileManager.default.temporaryDirectory.appending(path: "keys-test-\(UUID().uuidString)")

    func waitUntil(_ condition: () -> Bool) async throws {
        for _ in 0..<100 where !condition() { try await Task.sleep(for: .milliseconds(50)) }
        #expect(condition())
    }

    @Test func firstRunCreatesPrivateFile() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = ConfigStore(folder: folder)
        #expect(try store.start())
        let mode = try FileManager.default.attributesOfItem(atPath: store.file.path)[.posixPermissions] as? Int
        #expect(mode == 0o600)
        #expect(try !ConfigStore(folder: folder).start())
    }

    @Test func reloadsOutsideEditsAndSurvivesBrokenOnes() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = ConfigStore(folder: folder)
        try store.start()

        try sample.write(to: store.file, atomically: true, encoding: .utf8)
        try await waitUntil { store.config.configurations.count == 2 }

        // Written in place, as some editors do.
        let handle = try FileHandle(forWritingTo: store.file)
        try handle.truncate(atOffset: 20)
        try handle.close()
        try await waitUntil { store.problem != nil }
        #expect(store.config.configurations.count == 2, "the last good configuration keeps running")
        #expect(throws: ConfigError.self) { try store.update { $0.settings.paused = true } }
        #expect(try String(contentsOf: store.file, encoding: .utf8).count == 20, "a broken edit is never overwritten")

        try store.restore()
        #expect(store.problem == nil)
        #expect(store.config.configurations.count == 2)
        #expect(FileManager.default.fileExists(atPath: folder.appending(path: "config.broken.json").path))
    }

    @Test func brokenFileAtLaunchFallsBackToLastGood() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let first = ConfigStore(folder: folder)
        try first.start()
        try first.update { $0.addConfiguration(named: "Games") }
        try "{".write(to: first.file, atomically: true, encoding: .utf8)
        let second = ConfigStore(folder: folder)
        try second.start()
        #expect(second.problem != nil)
        #expect(second.config.configurations.map(\.name) == ["Everyday", "Games"])
    }

    @Test func appEditsBuildOnUnseenFileEdits() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = ConfigStore(folder: folder)
        try store.start()
        try sample.write(to: store.file, atomically: true, encoding: .utf8)
        try store.update { $0.settings.paused = true }  // Before the watcher has had a chance to run.
        #expect(store.config.configurations.count == 2)
        #expect(try Config.read(String(contentsOf: store.file, encoding: .utf8)).config.settings.paused)
    }

    @Test func refusesInvalidChanges() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = ConfigStore(folder: folder)
        try store.start()
        #expect(throws: ConfigError.self) { try store.update { $0.activeConfiguration = "nope" } }
        #expect(store.config.activeConfiguration == "everyday")
    }

    @Test func keepsBackupsOfOutsideEdits() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = ConfigStore(folder: folder)
        try store.start()
        try sample.write(to: store.file, atomically: true, encoding: .utf8)
        store.reload()
        let backup = try #require(store.backups.first)
        try store.restore(backup)
        #expect(store.config.configurations.count == 1)
    }

    @Test func writesThroughSymlinks() async throws {
        let real = folder.appending(path: "dotfiles"), link = folder.appending(path: "config")
        defer { try? FileManager.default.removeItem(at: folder) }
        for url in [real, link] { try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true) }
        try sample.write(to: real.appending(path: "keys.json"), atomically: true, encoding: .utf8)
        try FileManager.default.createSymbolicLink(at: link.appending(path: "config.json"), withDestinationURL: real.appending(path: "keys.json"))
        let store = ConfigStore(folder: link)
        try store.start()
        try store.update { $0.settings.paused = true }
        #expect(try FileManager.default.destinationOfSymbolicLink(atPath: store.file.path).hasSuffix("keys.json"))
        try sample.write(to: real.appending(path: "keys.json"), atomically: true, encoding: .utf8)
        try await waitUntil { !store.config.settings.paused }
    }
}
