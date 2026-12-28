import Foundation

/// Every device with a drawing: those shipped with the app, and the user's own.
public struct DeviceLibrary: Sendable {
    public struct Entry: Sendable {
        public let file: DeviceFile
        /// By layout id. Every layout in `file` has one.
        public let drawings: [String: DeviceDrawing]
        /// The other side, for the layouts that have one.
        public let backs: [String: DeviceDrawing]

        /// The first layout if this one is nil or no longer exists.
        public func layout(_ id: String?) -> DeviceFile.Layout? { file.layouts.first { $0.id == id } ?? file.layouts.first }
        public func drawing(_ layout: String?) -> DeviceDrawing? { self.layout(layout).flatMap { drawings[$0.id] } }
        public func back(_ layout: String?) -> DeviceDrawing? { self.layout(layout).flatMap { backs[$0.id] } }
    }

    /// Why one folder was left out.
    public struct Problem: Equatable, Sendable {
        public let folder: String, message: String

        /// Both can hold text from a stranger's file, and end up in `status.json`, which AI tools read.
        init(folder: String, message: String) {
            // By scalar, because a single character can carry thousands of invisible ones.
            func short(_ text: String, _ length: Int) -> String {
                let scalars = text.unicodeScalars
                return ReviewItem.revealed(scalars.count > length ? String(String.UnicodeScalarView(scalars.prefix(length))) + "…" : text)
            }
            self.folder = short(folder, 60); self.message = short(message, 300)
        }
    }

    public let entries: [Entry]
    public let problems: [Problem]

    /// Looks for one device in each folder inside `folders`. Later ones win if two describe the same device.
    public init(folders: [URL]) {
        var entries: [Entry] = [], problems: [Problem] = []
        for parent in folders {
            var found: [Entry] = []
            for folder in Self.subfolders(of: parent) {
                do {
                    let entry = try Self.read(folder, in: parent)
                    if let other = found.first(where: { $0.file.id == entry.file.id || $0.file.sharesHardware(with: entry.file) }) {
                        throw ConfigError(path: "device.json", message: "has the same id or USB IDs as “\(other.file.id)”")
                    }
                    found.append(entry)
                } catch {
                    problems.append(Problem(folder: folder.lastPathComponent, message: error.localizedDescription))
                }
            }
            entries.removeAll { old in found.contains { $0.file.id == old.file.id } }
            entries += found
        }
        self.entries = entries; self.problems = problems
    }

    /// Reports changes in these folders, including ones that don't exist yet, for as long as the result is kept.
    @MainActor public static func watch(_ folders: [URL], action: @escaping @MainActor () -> Void) -> FolderWatcher {
        // A folder that doesn't exist yet is only found by its real path. Foundation leaves "/private" out of those.
        func real(_ url: URL) -> URL? { realpath(url.path, nil).map { path in defer { free(path) }; return URL(filePath: String(cString: path)) } }
        let named = folders.map { (real($0.deletingLastPathComponent()) ?? $0.deletingLastPathComponent()).appending(path: $0.lastPathComponent) }
        return FolderWatcher(folders: Set(named + named.compactMap(real)), action: action)
    }

    public func entry(for hardware: HardwareID) -> Entry? {
        entries.last { $0.file.matches(vendorID: hardware.vendorID, productIDs: hardware.productID.map { [$0] } ?? []) }
    }

    /// For a saved device that isn't connected.
    public func entry(for match: DeviceMatch) -> Entry? {
        entries.last { $0.file.matches(vendorID: match.vendorID, productIDs: match.productIDs) }
    }

    // MARK: Reading

    private static func subfolders(of parent: URL) -> [URL] {
        let items = try? FileManager.default.contentsOfDirectory(at: parent.resolvingSymlinksInPath(), includingPropertiesForKeys: nil, options: .skipsHiddenFiles)
        // Following links here means a linked folder is reported, not silently skipped.
        return (items ?? []).filter { (try? $0.resolvingSymlinksInPath().resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    private static func read(_ folder: URL, in parent: URL) throws -> Entry {
        guard isInside(folder, parent) else { throw ConfigError(path: "", message: "it is a link to another place. Copy the folder here instead") }
        guard let text = String(data: try contents("device.json", in: folder), encoding: .utf8) else {
            throw ConfigError(path: "device.json", message: "should be saved as UTF-8 text")
        }
        let file: DeviceFile
        do { file = try DeviceFile.read(text) } catch { throw ConfigError(path: "device.json", message: error.localizedDescription) }
        func draw(_ name: String) throws -> DeviceDrawing {
            do { return try DeviceDrawing(svg: try contents(name, in: folder)) } catch let error as DrawingError {
                throw ConfigError(path: name, message: error.localizedDescription)
            }
        }
        var drawings: [String: DeviceDrawing] = [:], backs: [String: DeviceDrawing] = [:]
        for layout in file.layouts {
            let drawing = try draw(layout.file)
            guard !drawing.controls.isEmpty else { throw ConfigError(path: layout.file, message: "has no controls. Each needs a <g> with data-key") }
            drawings[layout.id] = drawing
            guard let name = layout.back else { continue }
            let back = try draw(name)
            guard back.controls.isEmpty else { throw ConfigError(path: name, message: "can't have controls, because it shows the back") }
            guard back.bounds.size == drawing.bounds.size else { throw ConfigError(path: name, message: "should have the same viewBox size as \(layout.file)") }
            backs[layout.id] = back
        }
        return Entry(file: file, drawings: drawings, backs: backs)
    }

    private static func contents(_ name: String, in folder: URL) throws -> Data {
        let url = folder.appending(path: name).resolvingSymlinksInPath()
        guard isInside(folder.appending(path: name), folder) else { throw ConfigError(path: name, message: "is a link to another place") }
        // Looked at before reading, so a huge file or a pipe can't hold up the app.
        guard let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]), values.isRegularFile == true else { throw ConfigError(path: name, message: "is missing") }
        guard values.fileSize ?? 0 <= 1_000_000 else { throw ConfigError(path: name, message: "is larger than 1 MB") }
        return try Data(contentsOf: url)
    }

    /// Whether an item is really in this folder once links are followed.
    private static func isInside(_ item: URL, _ folder: URL) -> Bool {
        item.resolvingSymlinksInPath().pathComponents.dropLast() == folder.resolvingSymlinksInPath().pathComponents[...]
    }
}
