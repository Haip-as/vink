import Foundation

public enum SessionStorage {
    private static func makeEncoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }

    private static func makeDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }

    public static func ensureDirectories() throws {
        let fm = FileManager.default
        try fm.createDirectory(at: VinkPaths.sessionsDirectory, withIntermediateDirectories: true)
    }

    public static func sanitizedFileName(for id: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_"))
        let cleaned = id.unicodeScalars.map { allowed.contains($0) ? Character($0) : "_" }
        let name = String(cleaned)
        return name.isEmpty ? "session" : name
    }

    public static func sessionURL(for id: String) -> URL {
        VinkPaths.sessionsDirectory
            .appendingPathComponent("\(sanitizedFileName(for: id)).json")
    }

    public static func read(id: String) -> AgentSession? {
        let url = sessionURL(for: id)
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? makeDecoder().decode(AgentSession.self, from: data)
    }

    public static func write(_ session: AgentSession, notify: Bool = true) throws {
        try ensureDirectories()
        let url = sessionURL(for: session.id)
        let tmpURL = url.appendingPathExtension("tmp.\(ProcessInfo.processInfo.processIdentifier)")
        let data = try makeEncoder().encode(session)
        try data.write(to: tmpURL, options: .atomic)
        let fm = FileManager.default
        if fm.fileExists(atPath: url.path) {
            _ = try? fm.replaceItemAt(url, withItemAt: tmpURL)
        } else {
            try fm.moveItem(at: tmpURL, to: url)
        }
        if notify {
            postChangeNotification()
        }
    }

    public static func delete(id: String, notify: Bool = true) {
        let url = sessionURL(for: id)
        try? FileManager.default.removeItem(at: url)
        if notify {
            postChangeNotification()
        }
    }

    public static func loadAll() -> [AgentSession] {
        let fm = FileManager.default
        guard let files = try? fm.contentsOfDirectory(
            at: VinkPaths.sessionsDirectory,
            includingPropertiesForKeys: [.contentModificationDateKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }

        let decoder = makeDecoder()
        var sessions: [AgentSession] = []
        for file in files where file.pathExtension == "json" {
            if let data = try? Data(contentsOf: file),
               let session = try? decoder.decode(AgentSession.self, from: data) {
                sessions.append(session)
            }
        }
        return sortSessions(sessions)
    }

    public static func sortSessions(_ sessions: [AgentSession]) -> [AgentSession] {
        sessions.sorted { lhs, rhs in
            if lhs.status.sortPriority != rhs.status.sortPriority {
                return lhs.status.sortPriority > rhs.status.sortPriority
            }
            if lhs.acknowledged != rhs.acknowledged {
                return !lhs.acknowledged && rhs.acknowledged
            }
            return lhs.updatedAt > rhs.updatedAt
        }
    }

    public static func pruneOldCompleted(olderThan interval: TimeInterval = 24 * 3600) {
        let cutoff = Date().addingTimeInterval(-interval)
        for session in loadAll() where session.status == .done && session.updatedAt < cutoff {
            delete(id: session.id, notify: false)
        }
    }

    public static func postChangeNotification() {
        let center = CFNotificationCenterGetDarwinNotifyCenter()
        let name = CFNotificationName(VinkPaths.darwinNotificationName as CFString)
        CFNotificationCenterPostNotification(center, name, nil, nil, true)
    }
}
