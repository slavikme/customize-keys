import Foundation

/// A problem in a config file, in words the user can act on.
public struct ConfigError: Error, Equatable, Sendable, LocalizedError {
    public var path: String
    public var message: String
    public init(path: String, message: String) { self.path = path; self.message = message }
    public var errorDescription: String? { path.isEmpty ? message : "\(path): \(message)" }
}

/// Reads one JSON object, remembering where it is and which fields were used.
final class ObjectReader {
    let path: String
    private let members: [JSONValue.Member]
    private var used: Set<String> = []
    private let warn: (String) -> Void

    init(_ value: JSONValue, path: String, warn: @escaping (String) -> Void) throws {
        guard case .object(let members) = value else {
            throw ConfigError(path: path, message: "should be an object, but is \(value.typeName)")
        }
        self.members = members; self.path = path; self.warn = warn
    }

    func at(_ key: String) -> String { path.isEmpty ? key : "\(path).\(key)" }

    func fail(_ key: String, _ message: String) -> ConfigError { ConfigError(path: at(key), message: message) }

    func value(_ key: String) -> JSONValue? {
        used.insert(key)
        let value = members.first { $0.key == key }?.value
        return value == .null ? nil : value
    }

    func string(_ key: String) throws -> String? {
        guard let value = value(key) else { return nil }
        guard case .string(let text) = value else { throw fail(key, "should be text in quotes, but is \(value.typeName)") }
        return text
    }

    func required(_ key: String) throws -> String {
        guard let text = try string(key) else { throw fail(key, "is missing") }
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw fail(key, "is empty") }
        return text
    }

    func bool(_ key: String, default fallback: Bool) throws -> Bool {
        guard let value = value(key) else { return fallback }
        guard case .bool(let flag) = value else { throw fail(key, "should be true or false, but is \(value.typeName)") }
        return flag
    }

    func number(_ key: String, in range: ClosedRange<Double>, default fallback: Double? = nil) throws -> Double {
        guard let value = value(key) else {
            if let fallback { return fallback }
            throw fail(key, "is missing")
        }
        guard case .number(let number) = value else { throw fail(key, "should be a number, but is \(value.typeName)") }
        guard range.contains(number) else {
            throw fail(key, "should be between \(range.lowerBound.formatted()) and \(range.upperBound.formatted())")
        }
        return number
    }

    func whole(_ key: String, in range: ClosedRange<Double>, default fallback: Double? = nil) throws -> Int {
        let number = try number(key, in: range, default: fallback)
        guard number == number.rounded() else { throw fail(key, "should be a whole number") }
        return Int(number)
    }

    func list<T>(_ key: String, _ body: (JSONValue, String) throws -> T) throws -> [T] {
        guard let value = value(key) else { return [] }
        guard case .array(let items) = value else { throw fail(key, "should be a list in [ ], but is \(value.typeName)") }
        return try items.enumerated().map { try body($1, "\(at(key))[\($0)]") }
    }

    func strings(_ key: String) throws -> [String] {
        try list(key) { value, path in
            guard case .string(let text) = value else { throw ConfigError(path: path, message: "should be text in quotes") }
            return text
        }
    }

    func choice<T: RawRepresentable & CaseIterable>(_ key: String, _: T.Type, default fallback: T? = nil) throws -> T where T.RawValue == String {
        if let fallback, value(key) == nil { return fallback }
        let text = try required(key)
        if let match = T.allCases.first(where: { $0.rawValue.lowercased() == text.lowercased() }) { return match }
        throw fail(key, "“\(text)” is not one of: \(T.allCases.map(\.rawValue).joined(separator: ", "))")
    }

    func hexOrNumber(_ value: JSONValue, _ path: String) throws -> Int {
        switch value {
        case .number(let number) where number == number.rounded() && (0...0xFFFF).contains(number): return Int(number)
        case .string(let text):
            let lower = text.lowercased()
            if let id = lower.hasPrefix("0x") ? Int(lower.dropFirst(2), radix: 16) : Int(lower), (0...0xFFFF).contains(id) { return id }
        default: break
        }
        throw ConfigError(path: path, message: "should be a USB ID such as \"0x1532\"")
    }

    /// Unknown fields are usually typos, so say so, but they are not worth refusing the file.
    func finish() {
        for key in unknown { warn("\(at(key)): unknown field, ignored") }
    }

    var unknown: [String] { members.map(\.key).filter { !used.contains($0) } }
}

public struct ConfigReading: Sendable {
    public var config: Config
    public var warnings: [String]
}

extension Config {
    public static func read(_ text: String) throws -> ConfigReading {
        let json: JSONValue
        do { json = try JSONValue.parse(text) } catch let error as JSONSyntaxError {
            throw ConfigError(path: "line \(error.line), column \(error.column)", message: error.message)
        }
        var warnings: [String] = []
        let config = try withoutActuallyEscaping({ (text: String) in warnings.append(text) }) { warn in
            try Config(json: json, warn: warn)
        }
        return ConfigReading(config: config, warnings: warnings)
    }

    private init(json: JSONValue, warn: @escaping (String) -> Void) throws {
        let root = try ObjectReader(json, path: "", warn: warn)
        _ = root.value("$schema")
        let version = try root.whole("version", in: 1...Double(Int32.max))
        guard version <= Self.currentVersion else {
            throw root.fail("version", "this file was made by a newer version of the app (format \(version))")
        }

        var settings = AppSettings()
        if let value = root.value("settings") {
            let reader = try ObjectReader(value, path: "settings", warn: warn)
            settings.paused = try reader.bool("paused", default: false)
            settings.onboardingCompleted = try reader.bool("onboardingCompleted", default: false)
            settings.notifications = try reader.bool("notifications", default: true)
            reader.finish()
        }

        let devices = try root.list("devices") { try SavedDevice(json: $0, path: $1, warn: warn) }
        let configurations = try root.list("configurations") { try Configuration(json: $0, path: $1, warn: warn) }
        let active = try root.required("activeConfiguration")
        root.finish()

        self.init(activeConfiguration: active, devices: devices, configurations: configurations)
        self.settings = settings
        try validate()
    }

    /// Checks everything that one object can't know about another.
    public func validate() throws {
        try Self.unique(devices.map(\.id), "devices")
        try Self.unique(configurations.map(\.id), "configurations")
        guard !configurations.isEmpty else { throw ConfigError(path: "configurations", message: "needs at least one configuration") }
        guard active != nil else {
            throw ConfigError(path: "activeConfiguration", message: "“\(activeConfiguration)” does not match the id of any configuration")
        }
        for (index, configuration) in configurations.enumerated() {
            let path = "configurations[\(index)]"
            try configuration.validate(path: path, devices: Set(devices.map(\.id)))
            for (position, mapping) in configuration.mappings.enumerated() {
                for case .switchConfiguration(let target) in mapping.action.flattened where target != "next" {
                    guard configurations.contains(where: { $0.id == target }) else {
                        throw ConfigError(path: "\(path).mappings[\(position)].action.configuration",
                                          message: "“\(target)” does not match the id of any configuration")
                    }
                }
            }
        }
    }

    static func unique(_ ids: [String], _ path: String) throws {
        var seen: Set<String> = []
        for (index, id) in ids.enumerated() where !seen.insert(id).inserted {
            throw ConfigError(path: "\(path)[\(index)].id", message: "“\(id)” is used twice")
        }
    }

    public func text(schema: String? = "./config.schema.json") -> String {
        JSONValue.fields([
            ("$schema", schema.map(JSONValue.string)),
            ("version", .number(Double(Self.currentVersion))),
            ("settings", .fields([
                ("paused", .bool(settings.paused)),
                ("notifications", .bool(settings.notifications)),
                ("onboardingCompleted", .bool(settings.onboardingCompleted)),
            ])),
            ("activeConfiguration", .string(activeConfiguration)),
            ("devices", .array(devices.map(\.json))),
            ("configurations", .array(configurations.map(\.json))),
        ]).serialized()
    }
}

extension SavedDevice {
    init(json: JSONValue, path: String, warn: @escaping (String) -> Void) throws {
        let reader = try ObjectReader(json, path: path, warn: warn)
        let id = try reader.required("id")
        let name = try reader.string("name") ?? id
        guard let value = reader.value("match") else { throw reader.fail("match", "is missing, so the device can't be recognised") }
        let match = try ObjectReader(value, path: "\(path).match", warn: warn)
        let vendor = try match.value("vendorID").map { try match.hexOrNumber($0, match.at("vendorID")) }
        let products = try match.list("productIDs", match.hexOrNumber)
        let result = DeviceMatch(vendorID: vendor, productIDs: products, product: try match.string("product"), serial: try match.string("serial"))
        guard !result.isEmpty else { throw reader.fail("match", "needs at least one of vendorID, productIDs, product or serial") }
        match.finish()
        let lighting = try reader.value("lighting").map { try Lighting(json: $0, path: "\(path).lighting", warn: warn) }
        let layout = try reader.string("layout")
        reader.finish()
        self.init(id: id, name: name, match: result, lighting: lighting, layout: layout)
    }

    var json: JSONValue {
        func hex(_ id: Int) -> JSONValue { .string("0x" + String(format: "%04X", id)) }
        return .fields([
            ("id", .string(id)), ("name", .string(name)),
            ("match", .fields([
                ("vendorID", match.vendorID.map(hex)),
                ("productIDs", match.productIDs.isEmpty ? nil : .array(match.productIDs.map(hex))),
                ("product", match.product.map(JSONValue.string)),
                ("serial", match.serial.map(JSONValue.string)),
            ])),
            ("layout", layout.map(JSONValue.string)),
            ("lighting", lighting?.json),
        ])
    }
}

extension Lighting {
    init(json: JSONValue, path: String, warn: @escaping (String) -> Void) throws {
        let reader = try ObjectReader(json, path: path, warn: warn)
        self.init(on: try reader.bool("on", default: true), brightness: try reader.whole("brightness", in: 0...100, default: 100))
        if let text = try reader.string("color") {
            guard let color = RGB(text) else { throw reader.fail("color", "“\(text)” is not a color. Write it like #FF8800") }
            self.color = color
        }
        if let keys = reader.value("keys") {
            guard case .object(let members) = keys else { throw reader.fail("keys", "should be an object like { \"keyboard.w\": \"#FF0000\" }, but is \(keys.typeName)") }
            for member in members {
                guard let key = KeyID(member.key) else { throw reader.fail("keys", "“\(member.key)” is not a known key") }
                guard case .string(let text) = member.value, let color = RGB(text) else { throw reader.fail("keys.\(member.key)", "is not a color. Write it like \"#FF8800\"") }
                self.keys[key] = color
            }
            // Colours for single keys replace any effect, so the other keys need a colour too.
            if !self.keys.isEmpty, color == nil { color = .white }
        }
        reader.finish()
    }

    var json: JSONValue {
        let keys = keys.map { (name: $0.description, color: $1) }.sorted { $0.name < $1.name }
        return .fields([
            ("on", .bool(on)), ("color", color.map { .string($0.text) }), ("brightness", .number(Double(brightness))),
            ("keys", keys.isEmpty ? nil : .object(keys.map { .init($0.name, .string($0.color.text)) })),
        ])
    }
}

extension Configuration {
    init(json: JSONValue, path: String, warn: @escaping (String) -> Void) throws {
        let reader = try ObjectReader(json, path: path, warn: warn)
        let id = try reader.required("id")
        guard id != "next" else { throw reader.fail("id", "“next” is reserved") }
        self.init(id: id, name: try reader.string("name") ?? id, summary: try reader.string("description"),
                  mappings: try reader.list("mappings") { try Mapping(json: $0, path: $1, warn: warn) })
        reader.finish()
    }

    func validate(path: String, devices: Set<String>) throws {
        try Config.unique(mappings.map(\.id), "\(path).mappings")
        for (index, mapping) in mappings.enumerated() where !devices.contains(mapping.device) {
            throw ConfigError(path: "\(path).mappings[\(index)].device", message: "“\(mapping.device)” does not match the id of any device")
        }
    }

    var json: JSONValue {
        .fields([("id", .string(id)), ("name", .string(name)), ("description", summary.map(JSONValue.string)),
                 ("mappings", .array(mappings.map(\.json)))])
    }
}

extension Mapping {
    init(json: JSONValue, path: String, warn: @escaping (String) -> Void) throws {
        let reader = try ObjectReader(json, path: path, warn: warn)
        let keyText = try reader.required("key")
        guard let key = KeyID(keyText) else {
            throw reader.fail("key", "“\(keyText)” is not a known key. Examples: keyboard.f5, media.playPause, button.4, razer.m1")
        }
        guard !key.isLightOnly else { throw reader.fail("key", "“\(keyText)” can have a color, but can't be customized") }
        let device = try reader.required("device")
        let gesture = try reader.choice("gesture", Gesture.self, default: .press)
        guard !(key.isMomentary && gesture == .hold) else { throw reader.fail("gesture", "a wheel can't be held") }
        guard let action = reader.value("action") else { throw reader.fail("action", "is missing") }
        let apps = try reader.strings("onlyInApps")
        // Mappings written by hand may leave the id out. The content decides it, so it is stable.
        let id = try reader.string("id") ?? ([device, key.description, gesture.rawValue] + apps.sorted()).joined(separator: "/")
        self.init(id: id, device: device, key: key, name: try reader.string("name") ?? key.displayName, gesture: gesture,
                  action: try KeyAction(json: action, path: "\(path).action", warn: warn),
                  summary: try reader.string("description"),
                  blockOriginal: try reader.bool("blockOriginal", default: false),
                  onlyInApps: apps, enabled: try reader.bool("enabled", default: true))
        reader.finish()
    }

    var json: JSONValue {
        .fields([
            ("id", .string(id)), ("device", .string(device)), ("key", .string(key.description)), ("name", .string(name)),
            ("gesture", gesture == .press ? nil : .string(gesture.rawValue)),
            ("action", action.json), ("description", summary.map(JSONValue.string)),
            ("blockOriginal", blockOriginal ? .bool(true) : nil),
            ("onlyInApps", onlyInApps.isEmpty ? nil : .array(onlyInApps.map(JSONValue.string))),
            ("enabled", enabled ? nil : .bool(false)),
        ])
    }
}

extension KeyAction {
    init(json: JSONValue, path: String, warn: @escaping (String) -> Void) throws {
        let reader = try ObjectReader(json, path: path, warn: warn)
        switch try reader.choice("type", Kind.self) {
        case .openApp: self = .openApp(app: try reader.required("app"), hideIfActive: try reader.bool("hideIfActive", default: false))
        case .openFile: self = .openFile(path: try reader.required("path"))
        case .openURL:
            let text = try reader.required("url")
            guard let url = URL(string: text), url.scheme != nil else { throw reader.fail("url", "should be a full address, such as https://example.com") }
            self = .openURL(text)
        case .pressKeys:
            let text = try reader.required("keys")
            guard let combo = KeyCombo(text) else { throw reader.fail("keys", "can't understand “\(text)”. Write it like cmd+shift+4") }
            self = .pressKeys(combo)
        case .tapModifier: self = .tapModifier(try reader.choice("modifier", ModifierKey.self), times: try reader.whole("times", in: 1...5, default: 2))
        case .typeText: self = .typeText(try reader.required("text"))
        case .click: self = .click(try reader.choice("button", MouseButton.self, default: .left), count: try reader.whole("count", in: 1...2, default: 1))
        case .media: self = .media(try reader.choice("command", MediaCommand.self))
        case .system: self = .system(try reader.choice("command", SystemCommand.self))
        case .runCommand: self = .runCommand(try reader.required("command"))
        case .runShortcut: self = .runShortcut(try reader.required("name"))
        case .runAppleScript: self = .runAppleScript(try reader.required("script"))
        case .switchConfiguration: self = .switchConfiguration(try reader.required("configuration"))
        case .showMessage: self = .showMessage(try reader.required("text"))
        case .wait: self = .wait(seconds: try reader.number("seconds", in: 0...60))
        case .sequence: self = .sequence(try reader.list("steps") { try KeyAction(json: $0, path: $1, warn: warn) })
        case .nothing: self = .nothing
        }
        reader.finish()
    }

    public var json: JSONValue {
        let fields: [(String, JSONValue?)] = switch self {
        case .openApp(let app, let hide): [("app", .string(app)), ("hideIfActive", hide ? .bool(true) : nil)]
        case .openFile(let path): [("path", .string(path))]
        case .openURL(let url): [("url", .string(url))]
        case .pressKeys(let combo): [("keys", .string(combo.description))]
        case .tapModifier(let key, let times): [("modifier", .string(key.rawValue)), ("times", .number(Double(times)))]
        case .typeText(let text), .showMessage(let text): [("text", .string(text))]
        case .click(let button, let count): [("button", .string(button.rawValue)), ("count", .number(Double(count)))]
        case .media(let command): [("command", .string(command.rawValue))]
        case .system(let command): [("command", .string(command.rawValue))]
        case .runCommand(let command): [("command", .string(command))]
        case .runShortcut(let name): [("name", .string(name))]
        case .runAppleScript(let script): [("script", .string(script))]
        case .switchConfiguration(let target): [("configuration", .string(target))]
        case .wait(let seconds): [("seconds", .number(seconds))]
        case .sequence(let steps): [("steps", .array(steps.map(\.json)))]
        case .nothing: []
        }
        return .fields([("type", .string(kind.rawValue))] + fields)
    }
}
