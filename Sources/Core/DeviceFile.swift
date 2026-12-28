import Foundation

/// `device.json`: what a device is, how to recognise it, and which drawings it has.
/// It never unlocks commands. Lighting also needs the model in `RazerProtocol.models`.
public struct DeviceFile: Equatable, Sendable {
    /// One printed version of a device, since the same USB ID can be sold with different keys.
    public struct Layout: Equatable, Sendable, Identifiable {
        public let id: String, name: String
        /// Next to `device.json`.
        public let file: String
    }

    public static let currentFormat = 1
    /// Each one is a file to read and keep in memory.
    static let maximumLayouts = 20
    /// Far more than any keyboard has. Row and column numbers must fit in the commands sent to it.
    static let maximumLights = (rows: 16, columns: 32)

    public let id: String, name: String, maker: String
    public let kind: DeviceKind
    public let match: [DeviceMatch]
    /// The first is used unless the user chooses another. Never empty.
    public let layouts: [Layout]
    /// Where each key's light is, if that has been measured.
    public let lights: KeyLights?

    /// Throws a `ConfigError` that says where the problem is.
    public static func read(_ text: String) throws -> DeviceFile {
        let json: JSONValue
        do { json = try JSONValue.parse(text) } catch let error as JSONSyntaxError {
            throw ConfigError(path: "line \(error.line), column \(error.column)", message: error.message)
        }
        return try DeviceFile(json: json)
    }

    private init(json: JSONValue) throws {
        let root = try Self.reader(json, "")
        let format = try root.whole("format", in: 1...Double(Int32.max))
        guard format == Self.currentFormat else { throw root.fail("format", "this file was made for a newer version of the app (format \(format))") }
        id = try Self.id(root)
        name = try root.required("name"); maker = try root.required("maker")
        kind = try root.choice("kind", DeviceKind.self)

        match = try root.list("match") { value, path in
            let reader = try Self.reader(value, path)
            guard let vendor = reader.value("vendorID") else { throw reader.fail("vendorID", "is missing") }
            let result = DeviceMatch(vendorID: try reader.hexOrNumber(vendor, reader.at("vendorID")), productIDs: try reader.list("productIDs", reader.hexOrNumber))
            guard !result.productIDs.isEmpty else { throw reader.fail("productIDs", "needs at least one USB product ID") }
            try Self.finish(reader)
            return result
        }
        guard !match.isEmpty else { throw root.fail("match", "needs at least one entry") }

        layouts = try root.list("layouts") { value, path in
            let reader = try Self.reader(value, path)
            let result = Layout(id: try Self.id(reader), name: try reader.required("name"), file: try reader.required("file"))
            // Only a plain name, so a file from someone else can't point outside its own folder.
            guard result.file.wholeMatch(of: /[A-Za-z0-9][A-Za-z0-9 ._-]*\.svg/) != nil else { throw reader.fail("file", "should be the name of an .svg file next to device.json") }
            try Self.finish(reader)
            return result
        }
        guard !layouts.isEmpty else { throw root.fail("layouts", "needs at least one entry") }
        guard layouts.count <= Self.maximumLayouts else { throw root.fail("layouts", "can't have more than \(Self.maximumLayouts) entries") }
        guard Set(layouts.map(\.id)).count == layouts.count else { throw root.fail("layouts", "two entries have the same id") }
        guard Set(layouts.map { $0.file.lowercased() }).count == layouts.count else { throw root.fail("layouts", "two entries have the same file") }

        if root.value("lights") == nil { lights = nil } else {
            let rows = try root.strings("lights")
            guard !rows.contains(where: { $0.contains(where: \.isNewline) }), let lights = KeyLights(rows.joined(separator: "\n")) else {
                throw root.fail("lights", "should be rows with the same number of known keys or -, and no key twice")
            }
            guard lights.rows.count <= Self.maximumLights.rows, lights.columns <= Self.maximumLights.columns else {
                throw root.fail("lights", "can't have more than \(Self.maximumLights.rows) rows or \(Self.maximumLights.columns) columns")
            }
            self.lights = lights
        }
        try Self.finish(root)
    }

    public func matches(vendorID: Int?, productIDs: [Int]) -> Bool {
        match.contains { $0.vendorID == vendorID && !Set($0.productIDs).isDisjoint(with: productIDs) }
    }

    func sharesHardware(with other: DeviceFile) -> Bool { other.match.contains { matches(vendorID: $0.vendorID, productIDs: $0.productIDs) } }

    // MARK: Reading

    /// Unlike in the user's config, an unknown field is an error, because nobody would see a warning.
    private static func reader(_ json: JSONValue, _ path: String) throws -> ObjectReader { try ObjectReader(json, path: path, warn: { _ in }) }

    private static func finish(_ reader: ObjectReader) throws {
        if let unknown = reader.unknown.first { throw reader.fail(unknown, "is not a known field") }
    }

    private static func id(_ reader: ObjectReader) throws -> String {
        let id = try reader.required("id")
        guard id.wholeMatch(of: /[a-z0-9-]+/) != nil else { throw reader.fail("id", "can only have a to z, 0 to 9 and -") }
        return id
    }
}
