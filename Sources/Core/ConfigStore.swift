import CoreServices
import Foundation

/// Owns the config file: creates it, watches it, and only ever replaces the running
/// configuration with one that is valid.
@MainActor
public final class ConfigStore {
    public let folder: URL
    public var file: URL { folder.appending(path: "config.json") }
    var backupFolder: URL { folder.appending(path: "backups") }
    private var lastGoodFile: URL { backupFolder.appending(path: "last-good.json") }

    /// The running configuration. Always valid.
    public private(set) var config = Config()
    /// Why the file on disk isn't being used, if it isn't.
    public private(set) var problem: ConfigError?
    public private(set) var warnings: [String] = []
    /// Called after every load, successful or not.
    public var onChange: () -> Void = {}

    private var loadedText: String?
    private var lastBackup = Date.distantPast
    private var watcher: FolderWatcher?

    public init(folder: URL) { self.folder = folder }

    /// Creates the folder and file if needed, loads, and starts watching. True if this is a first run.
    @discardableResult
    public func start() throws -> Bool {
        let manager = FileManager.default
        // The file can hold commands, so other users of this Mac shouldn't read or change it.
        try manager.createDirectory(at: backupFolder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let isNew = !manager.fileExists(atPath: file.path)
        if isNew { try write(config.text()) }
        reload()
        if problem != nil, loadedText == nil, let text = try? String(contentsOf: lastGoodFile, encoding: .utf8),
           let reading = try? Config.read(text) {
            config = reading.config
            onChange()
        }
        // An edit to a symlinked config happens in the real file's folder, so watch that too.
        watcher = FolderWatcher(folders: Set([folder, target.deletingLastPathComponent()])) { [weak self] in self?.reload() }
        return isNew
    }

    /// Writes through a symlink instead of replacing it, for people who keep their config in a dotfiles folder.
    private var target: URL { file.resolvingSymlinksInPath() }

    /// Re-reads the file if it changed.
    public func reload() {
        let text: String
        do { text = try String(contentsOf: file, encoding: .utf8) } catch {
            report(ConfigError(path: "", message: FileManager.default.fileExists(atPath: file.path)
                ? "The config file can't be read: \(error.localizedDescription)"
                : "The config file is missing. The last working version is still in use"))
            return
        }
        guard text != loadedText || problem != nil else { return }
        do {
            let reading = try Config.read(text)
            let isExternal = loadedText != nil && text != loadedText
            if isExternal { backUp(force: true) }
            accept(reading, text: text)
        } catch {
            report(error as? ConfigError ?? ConfigError(path: "", message: error.localizedDescription))
        }
    }

    private func report(_ error: ConfigError) {
        guard problem != error else { return }
        problem = error
        onChange()
    }

    private func accept(_ reading: ConfigReading, text: String) {
        config = reading.config
        warnings = reading.warnings
        problem = nil
        loadedText = text
        try? Self.secureWrite(text, to: lastGoodFile)
        onChange()
    }

    /// Applies a change made in the app, on top of whatever is in the file right now.
    public func update(_ change: (inout Config) -> Void) throws {
        reload()
        if let problem, FileManager.default.fileExists(atPath: file.path) {
            throw ConfigError(path: problem.path, message: "Fix the config file first, so your edit in it isn't lost. \(problem.message)")
        }
        var next = config
        change(&next)
        guard next != config || problem != nil else { return }
        try next.validate()
        let text = next.text()
        backUp(force: false)
        try write(text)
        accept(ConfigReading(config: next, warnings: []), text: text)
    }

    private func write(_ text: String) throws { try Self.secureWrite(text, to: target) }

    /// Writes files only this user can read, and never leaves a half-written one.
    public static func secureWrite(_ text: String, to url: URL) throws {
        try Data(text.utf8).write(to: url, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }

    // MARK: Backups

    public struct Backup: Identifiable, Hashable, Sendable {
        public var id: URL { url }
        public let url: URL
        public let date: Date
    }

    public var backups: [Backup] {
        let files = (try? FileManager.default.contentsOfDirectory(at: backupFolder, includingPropertiesForKeys: nil)) ?? []
        return files.compactMap { url in
            guard url.pathExtension == "json", let time = Double(url.deletingPathExtension().lastPathComponent) else { return nil }
            return Backup(url: url, date: Date(timeIntervalSince1970: time / 1000))
        }.sorted { $0.date > $1.date }
    }

    /// Saves the version about to be replaced. A burst of edits in the app shares one backup.
    private func backUp(force: Bool) {
        guard let loadedText, force || Date.now.timeIntervalSince(lastBackup) > 60 else { return }
        lastBackup = .now
        let name = String(Int64(Date.now.timeIntervalSince1970 * 1000))
        try? Self.secureWrite(loadedText, to: backupFolder.appending(path: "\(name).json"))
        for old in backups.dropFirst(20) { try? FileManager.default.removeItem(at: old.url) }
    }

    /// Puts an older version back, or the last working one if `backup` is nil. The replaced file is kept as a backup.
    public func restore(_ backup: Backup? = nil) throws {
        let text = try String(contentsOf: backup?.url ?? lastGoodFile, encoding: .utf8)
        var reading = try Config.read(text)
        // Going back in time shouldn't bring the welcome screens back.
        reading.config.settings.onboardingCompleted = config.settings.onboardingCompleted
        if problem != nil, let broken = try? String(contentsOf: file, encoding: .utf8) {
            try Self.secureWrite(broken, to: folder.appending(path: "config.broken.json"))
        }
        backUp(force: true)
        let restored = reading.config.text()
        try write(restored)
        accept(reading, text: restored)
    }
}

/// Reports changes to files in some folders, however an editor saves them.
@MainActor
private final class FolderWatcher {
    private nonisolated(unsafe) var stream: FSEventStreamRef?
    @MainActor private final class Box { let action: @MainActor () -> Void; init(_ action: @escaping @MainActor () -> Void) { self.action = action } }

    init(folders: Set<URL>, action: @escaping @MainActor () -> Void) {
        var context = FSEventStreamContext(version: 0, info: Unmanaged.passRetained(Box(action)).toOpaque(), retain: nil,
                                           release: { Unmanaged<Box>.fromOpaque($0!).release() }, copyDescription: nil)
        let callback: FSEventStreamCallback = { _, info, _, _, _, _ in
            let box = Unmanaged<Box>.fromOpaque(info!).takeUnretainedValue()
            MainActor.assumeIsolated { box.action() }
        }
        stream = FSEventStreamCreate(nil, callback, &context, folders.map(\.path) as CFArray, FSEventStreamEventId(kFSEventStreamEventIdSinceNow),
                                     0.1, FSEventStreamCreateFlags(kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagNoDefer))
        guard let stream else { return }
        FSEventStreamSetDispatchQueue(stream, .main)
        FSEventStreamStart(stream)
    }

    deinit {
        guard let stream else { return }
        FSEventStreamStop(stream)
        FSEventStreamInvalidate(stream)
        FSEventStreamRelease(stream)
    }
}
