import Foundation

/// Manages automatic launch at login via a lightweight user LaunchAgent
/// (`~/Library/LaunchAgents/com.vink.app.plist`), which works reliably for
/// ad-hoc signed and open-source macOS builds without requiring Developer ID notarization.
enum LaunchAtLoginManager {
    private static let label = "com.vink.app"

    private static var plistURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library", isDirectory: true)
            .appendingPathComponent("LaunchAgents", isDirectory: true)
            .appendingPathComponent("\(label).plist")
    }

    static var isEnabled: Bool {
        FileManager.default.fileExists(atPath: plistURL.path)
    }

    static func setEnabled(_ enabled: Bool) {
        let fm = FileManager.default
        if enabled {
            let appPath = resolvedAppBundlePath()
            let plist: [String: Any] = [
                "Label": label,
                "ProgramArguments": ["/usr/bin/open", "-a", appPath],
                "RunAtLoad": true,
                "KeepAlive": false
            ]
            do {
                try fm.createDirectory(at: plistURL.deletingLastPathComponent(), withIntermediateDirectories: true)
                let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
                try data.write(to: plistURL, options: .atomic)
            } catch {
                NSLog("Vink failed to enable Launch at Login: \(error.localizedDescription)")
            }
        } else {
            try? fm.removeItem(at: plistURL)
        }
    }

    private static func resolvedAppBundlePath() -> String {
        let bundlePath = Bundle.main.bundleURL.path
        if bundlePath.hasSuffix(".app") {
            return bundlePath
        }
        let userApp = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Applications/Vink.app").path
        return userApp
    }
}
