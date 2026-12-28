import Foundation
import KeysCore
import Testing

/// Holds the app to the promises in PRIVACY.md.
struct PrivacyTests {
    private static let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()

    private func sources() throws -> [(name: String, text: String)] {
        let files = try #require(FileManager.default.enumerator(at: Self.root.appending(path: "Sources"), includingPropertiesForKeys: nil))
        return try files.compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" }.map { ($0.lastPathComponent, try String(contentsOf: $0, encoding: .utf8)) }
    }

    @Test func hasNoNetworkCode() throws {
        let files = try sources()
        #expect(files.count > 20)
        for (name, text) in files {
            for word in ["URLSession", "URLRequest", "NSURLConnection", "import Network", "NWConnection", "CFSocket", "CFStream", "import WebKit", "import CloudKit", "NSUbiquitous", "contentsOf: URL(string"] {
                #expect(!text.contains(word), "\(name) uses \(word). PRIVACY.md promises that the app has no network code")
            }
        }
    }

    @Test func writesNothingToALog() throws {
        for (name, text) in try sources() {
            for word in ["NSLog(", "os_log(", "Logger(", "debugPrint(", "import OSLog"] { #expect(!text.contains(word), "\(name) uses \(word)") }
            // The permission check answers the copy of the app that started it. The renderer is only in debug builds.
            if !["PermissionService.swift", "ScreenRenderer.swift"].contains(name) { #expect(!text.contains(" print("), "\(name) prints") }
        }
    }

    /// The typed serial number may only be known to these, so it can't end up in the config, an export or `status.json`.
    @Test func keepsTheSerialNumberApart() throws {
        for (name, text) in try sources() where !["SerialNumber.swift", "DeviceDrawing.swift", "SVGReader.swift", "DeviceInfo.swift", "AppModel.swift"].contains(name) {
            // The renderer puts a made-up one in its samples. It is only in debug builds, and still may not read any.
            #expect(!text.contains("SerialNumber.") && (!text.contains("setSerial(") || name == "ScreenRenderer.swift") && !text.contains("serial(of:"), "\(name) uses the serial number")
        }
        let model = try #require(sources().first { $0.name == "AppModel.swift" }).text
        let status = try #require(model.components(separatedBy: "func statusText()").last?.components(separatedBy: "\n    }\n").first)
        #expect(status.contains("connectedDevices") && !status.contains("serials") && !status.contains("serial(of:"))
    }
}
