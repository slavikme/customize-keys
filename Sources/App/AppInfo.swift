import Foundation

/// The app's name and places, all taken from Branding.xcconfig.
enum AppInfo {
    private static func info(_ key: String) -> String? { Bundle.main.object(forInfoDictionaryKey: key) as? String }
    static let name = info("CFBundleDisplayName") ?? "CustomizeKeys"
    static let version = info("CFBundleShortVersionString") ?? ""
    static var configFolder: URL {
        FileManager.default.homeDirectoryForCurrentUser.appending(path: ".config").appending(path: info("AppConfigFolder") ?? "customize-keys")
    }
}
