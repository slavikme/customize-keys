import Foundation

// MARK: - Managing configurations

extension Config {
    /// A readable id made from a name, such as `video-editing-2`.
    public static func identifier(from name: String, avoiding taken: some Collection<String>) -> String {
        let folded = name.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).lowercased()
        var base = folded.split { !($0.isASCII && ($0.isLetter || $0.isNumber)) }.joined(separator: "-")
        if base.isEmpty || base == "next" { base = "item" }
        var candidate = base, number = 2
        while taken.contains(candidate) { candidate = "\(base)-\(number)"; number += 1 }
        return candidate
    }

    static func uniqueName(_ name: String, avoiding taken: [String]) -> String {
        var candidate = name, number = 2
        while taken.contains(candidate) { candidate = "\(name) \(number)"; number += 1 }
        return candidate
    }

    @discardableResult
    public mutating func addConfiguration(named name: String) -> String {
        let id = Self.identifier(from: name, avoiding: configurations.map(\.id))
        configurations.append(Configuration(id: id, name: name))
        return id
    }

    @discardableResult
    public mutating func cloneConfiguration(_ id: String) -> String? {
        guard let index = configurations.firstIndex(where: { $0.id == id }) else { return nil }
        var copy = configurations[index]
        copy.name = Self.uniqueName("\(copy.name) copy", avoiding: configurations.map(\.name))
        copy.id = Self.identifier(from: copy.name, avoiding: configurations.map(\.id))
        configurations.insert(copy, at: index + 1)
        return copy.id
    }

    /// Deletes a configuration. The last one can't be deleted, and keys that switched to it now go to the next one.
    @discardableResult
    public mutating func deleteConfiguration(_ id: String) -> Bool {
        guard configurations.count > 1, configurations.contains(where: { $0.id == id }) else { return false }
        configurations.removeAll { $0.id == id }
        if activeConfiguration == id { activeConfiguration = configurations[0].id }
        let remaining = Set(configurations.map(\.id))
        for index in configurations.indices { configurations[index].redirectSwitches(validTargets: remaining) }
        return true
    }

    public mutating func activateNext() {
        guard let index = configurations.firstIndex(where: { $0.id == activeConfiguration }) else { return }
        activeConfiguration = configurations[(index + 1) % configurations.count].id
    }

    /// The saved entry for a connected device, adding one if this is its first customization.
    @discardableResult
    public mutating func saveDevice(_ hardware: HardwareID, name: String, hasTwin: Bool = false) -> String {
        if let known = device(for: hardware) { return known.id }
        let id = Self.identifier(from: name, avoiding: devices.map(\.id))
        devices.append(SavedDevice(id: id, name: name, match: hardware.match(hasTwin: hasTwin)))
        return id
    }
}

extension Configuration {
    mutating func redirectSwitches(validTargets: Set<String>, renamed: [String: String] = [:]) {
        func fix(_ action: KeyAction) -> KeyAction {
            switch action {
            case .switchConfiguration(let target) where target != "next":
                let target = renamed[target] ?? target
                return .switchConfiguration(validTargets.contains(target) ? target : "next")
            case .sequence(let steps): return .sequence(steps.map(fix))
            default: return action
            }
        }
        for index in mappings.indices { mappings[index].action = fix(mappings[index].action) }
    }
}

// MARK: - Export and import

/// Configurations read from a file but not yet added, so the user can review them first.
public struct ImportCandidate: Sendable, Equatable {
    public var configurations: [Configuration]
    public var devices: [SavedDevice]
    public var warnings: [String] = []

    public init(configurations: [Configuration], devices: [SavedDevice], warnings: [String] = []) {
        self.configurations = configurations; self.devices = devices; self.warnings = warnings
    }

    /// Everything these configurations could do. `saved` and `connected` are this Mac's own devices, whose names can be trusted.
    public func review(saved: [SavedDevice] = [], connected: [(name: String, hardware: HardwareID)] = []) -> [ReviewItem] {
        configurations.flatMap { configuration in
            configuration.mappings.flatMap { mapping in
                // An empty sequence does nothing, but can still stop the key's usual job, so it is listed too.
                (mapping.action.flattened.isEmpty ? [.nothing] : mapping.action.flattened).map { action in
                    ReviewItem(configuration: configuration.name, device: label(mapping.device, saved: saved, connected: connected), mapping: mapping, action: action)
                }
            }
        }
    }

    /// Says which device a key is really on. The file chooses its own device names, so one is never shown as fact.
    private func label(_ id: String, saved: [SavedDevice], connected: [(name: String, hardware: HardwareID)]) -> String {
        func quoted(_ name: String) -> String { "“\(name.replacing("“", with: "'").replacing("”", with: "'"))”" }
        guard let device = devices.first(where: { $0.id == id }) else { return "unknown device \(quoted(id))" }
        // `add` reuses this entry, so its name is the one the user gave it.
        if let known = saved.first(where: { $0.match == device.match }) { return quoted(known.name) }

        let match = device.match
        func hex(_ number: Int) -> String { "0x" + String(format: "%04X", number) }
        var rules: [String] = []
        if let vendor = match.vendorID { rules.append("vendor \(hex(vendor))") }
        if !match.productIDs.isEmpty { rules.append("product \(match.productIDs.map(hex).joined(separator: " or "))") }
        if let product = match.product { rules.append("model \(quoted(product))") }
        if let serial = match.serial { rules.append("serial \(quoted(serial))") }
        let rule = rules.isEmpty ? "matches nothing" : "any device with " + rules.joined(separator: ", ")

        let names = connected.filter { match.matches($0.hardware) }.map { quoted($0.name) }
        return names.isEmpty ? "a device that isn't connected, which the file calls \(quoted(device.name)) (\(rule))" : "\(names.joined(separator: " and ")) (\(rule))"
    }
}

public struct ReviewItem: Hashable, Sendable {
    public enum Risk: Int, Comparable, Sendable {
        case low, medium, high
        public static func < (a: Risk, b: Risk) -> Bool { a.rawValue < b.rawValue }
    }

    public var configuration: String
    public var device: String
    public var mapping: Mapping
    public var action: KeyAction

    /// High for anything that could end up running code, directly or by opening or typing into another app.
    public var risk: Risk {
        switch action {
        case .runCommand, .runAppleScript, .runShortcut, .openFile, .typeText: .high
        case .openURL(let url): ["http", "https", "mailto"].contains(url.prefix { $0 != ":" }.lowercased()) ? .medium : .high
        case .openApp(let app, _):
            app.contains("/") && (app.contains("/../") || !["/Applications/", "/System/Applications/"].contains(where: app.hasPrefix)) ? .high : .medium
        // Harmless alone, but a sequence can open an app and then drive it.
        case .pressKeys, .tapModifier, .click: mapping.action.kind == .sequence ? .high : .medium
        default: .low
        }
    }

    /// The key that really triggers this, whatever the file named it.
    public var trigger: String {
        var parts = [mapping.key.displayName]
        if mapping.gesture != .press { parts.append(mapping.gesture.label) }
        parts.append("on \(device)")
        if mapping.blockOriginal, mapping.key.canBlockWithMapping || mapping.key.blockableMouseButton != nil { parts.append("replaces its usual job") }
        if !mapping.onlyInApps.isEmpty { parts.append("only in " + mapping.onlyInApps.joined(separator: ", ")) }
        return Self.revealed(parts.joined(separator: " · "))
    }

    /// The user could set this off without meaning to, because the key is already used for something else.
    /// Only F13 to F24 and vendor keys with no job of their own are normally free.
    public var isEverydayKey: Bool {
        switch mapping.key {
        case .vendor(let module, let key): VendorCatalog.key(module: module, id: key)?.nativeMedia != nil
        case .report: false
        case .usage(KeyID.keyboardPage, 0x68...0x73): false
        case .usage, .step: true
        }
    }

    /// The complete, unshortened thing that would run, with invisible characters made visible.
    public var detail: String {
        let raw = switch action {
        case .runCommand(let text), .runAppleScript(let text), .typeText(let text), .openFile(let text), .openURL(let text),
             .runShortcut(let text), .showMessage(let text), .openApp(let text, _): text
        default: action.summary()
        }
        return Self.revealed(raw)
    }

    /// Text-direction and control characters could make a command look like a different one.
    public static func revealed(_ text: String) -> String {
        text.unicodeScalars.map { scalar in
            switch scalar.properties.generalCategory {
            case .control where scalar == "\n": "⏎\n"
            case .control, .format, .lineSeparator, .paragraphSeparator, .privateUse, .unassigned: "⟨U+\(String(format: "%04X", scalar.value))⟩"
            // Invisible, and able to hide text. U+FE0F is only part of ordinary emoji.
            case _ where scalar.properties.isDefaultIgnorableCodePoint && scalar != "\u{FE0F}": "⟨U+\(String(format: "%04X", scalar.value))⟩"
            default: String(scalar)
            }
        }.joined()
    }
}

extension Config {
    static let exportMarker = "customizeKeysExport"

    public func export(_ id: String) -> String? {
        guard let configuration = configurations.first(where: { $0.id == id }) else { return nil }
        let used = Set(configuration.mappings.map(\.device))
        return JSONValue.fields([
            (Self.exportMarker, .number(1)),
            ("devices", .array(devices.filter { used.contains($0.id) }.map { SavedDevice(id: $0.id, name: $0.name, match: $0.match).json })),
            ("configurations", .array([configuration.json])),
        ]).serialized()
    }

    /// Reads an exported configuration, or every configuration in a whole config file.
    public static func readImport(_ text: String) throws -> ImportCandidate {
        let json: JSONValue
        do { json = try JSONValue.parse(text) } catch let error as JSONSyntaxError {
            throw ConfigError(path: "line \(error.line), column \(error.column)", message: error.message)
        }
        guard let list = json["configurations"], case .array(let items) = list, !items.isEmpty else {
            throw ConfigError(path: "", message: "This file doesn't contain a configuration")
        }
        if case .number(let version)? = json[exportMarker], version > 1 {
            throw ConfigError(path: exportMarker, message: "this file was made by a newer version of the app")
        }
        guard json[exportMarker] != nil || json["version"] != nil else {
            throw ConfigError(path: "", message: "This file wasn't exported from this app")
        }
        var warnings: [String] = []
        return try withoutActuallyEscaping({ (text: String) in warnings.append(text) }) { warn in
            var devices: [SavedDevice] = []
            if case .array(let values)? = json["devices"] {
                devices = try values.enumerated().map { try SavedDevice(json: $1, path: "devices[\($0)]", warn: warn) }
                // An import is only about keys. Lighting isn't in the review, so it must not come along.
                for index in devices.indices { devices[index].lighting = nil; devices[index].layout = nil }
            }
            try unique(devices.map(\.id), "devices")
            let configurations = try items.enumerated().map { try Configuration(json: $1, path: "configurations[\($0)]", warn: warn) }
            try unique(configurations.map(\.id), "configurations")
            for (index, configuration) in configurations.enumerated() {
                try configuration.validate(path: "configurations[\(index)]", devices: Set(devices.map(\.id)))
            }
            return ImportCandidate(configurations: configurations, devices: devices)
        }.adding(warnings)
    }

    /// Adds reviewed configurations. Nothing is activated.
    public mutating func add(_ candidate: ImportCandidate) -> [String] {
        var deviceIDs: [String: String] = [:]
        for device in candidate.devices {
            if let known = devices.first(where: { $0.match == device.match }) { deviceIDs[device.id] = known.id; continue }
            var device = device
            let original = device.id
            if devices.contains(where: { $0.id == original }) { device.id = Self.identifier(from: original, avoiding: devices.map(\.id)) }
            deviceIDs[original] = device.id
            devices.append(device)
        }
        var renamed: [String: String] = [:]
        var added: [Configuration] = []
        for var configuration in candidate.configurations {
            let original = configuration.id
            configuration.name = Self.uniqueName(configuration.name, avoiding: configurations.map(\.name) + added.map(\.name))
            configuration.id = Self.identifier(from: configuration.name, avoiding: configurations.map(\.id) + added.map(\.id))
            renamed[original] = configuration.id
            for index in configuration.mappings.indices {
                let device = configuration.mappings[index].device
                configuration.mappings[index].device = deviceIDs[device] ?? device
            }
            added.append(configuration)
        }
        for index in added.indices {
            // Only follow links inside the import. An outside id that happens to exist here is a different configuration.
            added[index].redirectSwitches(validTargets: Set(renamed.values), renamed: renamed)
        }
        configurations += added
        return added.map(\.id)
    }
}

extension ImportCandidate {
    fileprivate func adding(_ warnings: [String]) -> ImportCandidate { var copy = self; copy.warnings = warnings; return copy }
}
