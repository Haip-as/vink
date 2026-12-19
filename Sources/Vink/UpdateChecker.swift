import Foundation
import AppKit

struct AvailableUpdate: Equatable, Sendable {
    let version: String
    let releasePageURL: URL
    let dmgDownloadURL: URL?
    let releaseNotes: String?
}

/// Checks GitHub Releases (`Haip-as/vink`) for newer versions of Vink and lets
/// users download & open the latest Universal `.dmg` in one click.
@MainActor
final class UpdateChecker: ObservableObject {
    static let shared = UpdateChecker()

    @Published private(set) var availableUpdate: AvailableUpdate?
    @Published private(set) var isChecking = false
    @Published private(set) var isDownloading = false
    @Published private(set) var lastStatusMessage: String?

    private let repoSlug = "Haip-as/vink"
    private let lastCheckKey = "lastUpdateCheckTimestamp"

    var currentVersion: String {
        (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "1.0.0"
    }

    private init() {}

    func checkOnLaunchIfEnabled(_ enabled: Bool) {
        guard enabled else { return }
        let lastTs = UserDefaults.standard.double(forKey: lastCheckKey)
        let sixHours: TimeInterval = 6 * 3600
        if Date().timeIntervalSince1970 - lastTs < sixHours {
            return
        }
        checkNow(userInitiated: false)
    }

    func checkNow(userInitiated: Bool) {
        guard !isChecking else { return }
        isChecking = true
        if userInitiated {
            lastStatusMessage = "Checking GitHub Releases…"
        }

        Task {
            do {
                let latest = try await fetchLatestRelease()
                UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: lastCheckKey)
                isChecking = false

                if Self.isVersion(latest.version, newerThan: currentVersion) {
                    availableUpdate = latest
                    lastStatusMessage = "v\(latest.version) is available!"
                } else {
                    availableUpdate = nil
                    if userInitiated {
                        lastStatusMessage = "You're up to date (v\(currentVersion))."
                    }
                }
            } catch {
                isChecking = false
                if userInitiated {
                    lastStatusMessage = "Could not check for updates."
                }
            }
        }
    }

    func downloadAndOpenDMG() {
        guard let update = availableUpdate else { return }
        guard let dmgURL = update.dmgDownloadURL else {
            NSWorkspace.shared.open(update.releasePageURL)
            return
        }

        guard !isDownloading else { return }
        isDownloading = true
        lastStatusMessage = "Downloading Vink v\(update.version)…"

        Task {
            do {
                let (tempURL, _) = try await URLSession.shared.download(from: dmgURL)
                let downloadsDir = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
                    ?? FileManager.default.temporaryDirectory
                let destURL = downloadsDir.appendingPathComponent("Vink-\(update.version).dmg")
                try? FileManager.default.removeItem(at: destURL)
                try FileManager.default.moveItem(at: tempURL, to: destURL)

                isDownloading = false
                lastStatusMessage = "Downloaded to Downloads — opening DMG…"
                NSWorkspace.shared.open(destURL)
            } catch {
                isDownloading = false
                lastStatusMessage = "Download failed — opening release page…"
                NSWorkspace.shared.open(update.releasePageURL)
            }
        }
    }

    private func fetchLatestRelease() async throws -> AvailableUpdate {
        let url = URL(string: "https://api.github.com/repos/\(repoSlug)/releases/latest")!
        var req = URLRequest(url: url)
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        req.setValue("Vink/\(currentVersion)", forHTTPHeaderField: "User-Agent")
        req.timeoutInterval = 10

        let (data, response) = try await URLSession.shared.data(for: req)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let tag = json["tag_name"] as? String,
              let htmlURLStr = json["html_url"] as? String,
              let htmlURL = URL(string: htmlURLStr) else {
            throw URLError(.badServerResponse)
        }

        let cleanVersion = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
        var dmgURL: URL?
        if let assets = json["assets"] as? [[String: Any]] {
            for asset in assets {
                if let name = asset["name"] as? String,
                   name.lowercased().hasSuffix(".dmg"),
                   let dl = asset["browser_download_url"] as? String,
                   let parsed = URL(string: dl) {
                    dmgURL = parsed
                    break
                }
            }
        }

        return AvailableUpdate(
            version: cleanVersion,
            releasePageURL: htmlURL,
            dmgDownloadURL: dmgURL,
            releaseNotes: json["body"] as? String
        )
    }

    static func isVersion(_ lhs: String, newerThan rhs: String) -> Bool {
        let a = lhs.split(separator: ".").compactMap { Int($0) }
        let b = rhs.split(separator: ".").compactMap { Int($0) }
        let count = max(a.count, b.count)
        for i in 0..<count {
            let av = i < a.count ? a[i] : 0
            let bv = i < b.count ? b[i] : 0
            if av != bv { return av > bv }
        }
        return false
    }
}
