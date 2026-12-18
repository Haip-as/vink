import Foundation
import VinkCore

/// Passive zero-config watcher for Codex sessions under `~/.codex/sessions/YYYY/MM/DD/*.jsonl`.
/// Never modifies `~/.codex/config.toml` (so existing `notify` hooks like Codex Computer Use keep working).
final class CodexWatcher {
    private var lastProcessedModDates: [String: Date] = [:]
    private let fm = FileManager.default

    func scanIfEnabled(_ enabled: Bool) {
        guard enabled else { return }
        let root = VinkPaths.codexSessionsDirectory
        guard fm.fileExists(atPath: root.path) else { return }

        let now = Date()
        let recentCutoff = now.addingTimeInterval(-10 * 60) // Only watch sessions active in the last 10 min

        let calendar = Calendar.current
        let candidateDates = [now, calendar.date(byAdding: .day, value: -1, to: now)].compactMap { $0 }

        var filesToInspect: [(url: URL, modDate: Date)] = []
        for date in candidateDates {
            let comps = calendar.dateComponents([.year, .month, .day], from: date)
            guard let y = comps.year, let m = comps.month, let d = comps.day else { continue }
            let dayDir = root
                .appendingPathComponent(String(format: "%04d", y), isDirectory: true)
                .appendingPathComponent(String(format: "%02d", m), isDirectory: true)
                .appendingPathComponent(String(format: "%02d", d), isDirectory: true)

            guard let entries = try? fm.contentsOfDirectory(
                at: dayDir,
                includingPropertiesForKeys: [.contentModificationDateKey],
                options: [.skipsHiddenFiles]
            ) else { continue }

            for url in entries where url.pathExtension == "jsonl" {
                let values = try? url.resourceValues(forKeys: [.contentModificationDateKey])
                guard let mod = values?.contentModificationDate, mod >= recentCutoff else { continue }
                if lastProcessedModDates[url.path] != mod {
                    filesToInspect.append((url, mod))
                }
            }
        }

        for item in filesToInspect {
            lastProcessedModDates[item.url.path] = item.modDate
            parseCodexRollout(at: item.url, modDate: item.modDate)
        }
    }

    private func parseCodexRollout(at url: URL, modDate: Date) {
        guard let handle = FileHandle(forReadingAtPath: url.path) else { return }
        defer { try? handle.close() }

        // Read first 4KB for session_meta
        let headData = handle.readData(ofLength: 4096)
        let headText = String(data: headData, encoding: .utf8) ?? ""
        let firstLine = headText.components(separatedBy: .newlines).first ?? ""

        var sessionId = url.deletingPathExtension().lastPathComponent
        var cwd: String?
        var originator: String?

        if let data = firstLine.data(using: .utf8),
           let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let payload = obj["payload"] as? [String: Any] {
            if let sid = (payload["session_id"] as? String) ?? (payload["id"] as? String), !sid.isEmpty {
                sessionId = sid
            }
            cwd = payload["cwd"] as? String
            originator = payload["originator"] as? String
        }

        // Read tail 48KB for latest events
        let fileSize = handle.seekToEndOfFile()
        let offset = fileSize > 48_000 ? fileSize - 48_000 : 0
        handle.seek(toFileOffset: offset)
        let tailData = handle.readDataToEndOfFile()
        guard let tailText = String(data: tailData, encoding: .utf8) else { return }
        var lines = tailText.components(separatedBy: .newlines).filter { !$0.isEmpty }
        if offset > 0 && !lines.isEmpty { lines.removeFirst() }

        var status: AgentStatus = .running
        var actionReason: String?
        var lastPrompt: String?
        var lastPreview: String?
        var sawKnownEvent = false

        for line in lines {
            guard let data = line.data(using: .utf8),
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let type = obj["type"] as? String,
                  let payload = obj["payload"] as? [String: Any] else {
                continue
            }

            if type == "event_msg", let evType = payload["type"] as? String {
                switch evType {
                case "task_started":
                    status = .running
                    actionReason = nil
                    sawKnownEvent = true
                case "task_complete", "turn_complete":
                    status = .done
                    actionReason = nil
                    if let msg = (payload["last_agent_message"] as? String) ?? (payload["message"] as? String) {
                        lastPreview = TranscriptReader.cleanPreview(msg)
                    }
                    sawKnownEvent = true
                case "turn_aborted":
                    status = .done
                    actionReason = "Interrupted"
                    sawKnownEvent = true
                case "agent_message":
                    if let msg = payload["message"] as? String {
                        lastPreview = TranscriptReader.cleanPreview(msg)
                    }
                case "user_message":
                    if let msg = payload["message"] as? String, !msg.isEmpty {
                        lastPrompt = String(msg.prefix(110))
                    }
                case "item_completed":
                    if let item = payload["item"] as? [String: Any],
                       let itemType = item["type"] as? String,
                       itemType == "UserMessage",
                       let content = item["content"] as? [[String: Any]],
                       let text = content.first?["text"] as? String, !text.isEmpty {
                        lastPrompt = String(text.prefix(110))
                    }
                default:
                    break
                }
            } else if type == "response_item",
                      (payload["role"] as? String) == "assistant",
                      let content = payload["content"] as? [[String: Any]] {
                let text = content.compactMap { $0["text"] as? String }.joined(separator: "\n")
                if !text.isEmpty {
                    lastPreview = TranscriptReader.cleanPreview(text)
                }
            }
        }

        guard sawKnownEvent else { return }

        let fullId = "codex-\(sessionId)"
        let existing = SessionStorage.read(id: fullId)
        let title: String
        if let cwd, !cwd.isEmpty {
            title = URL(fileURLWithPath: cwd).lastPathComponent
        } else {
            title = "Codex"
        }

        let bundleId: String
        switch (originator ?? "").lowercased() {
        case "zed": bundleId = "dev.zed.Zed"
        case "vscode", "code": bundleId = "com.microsoft.VSCode"
        case "cursor": bundleId = "com.todesktop.230313mzl4w4u92"
        default: bundleId = "com.openai.codex"
        }

        var session = existing ?? AgentSession(
            id: fullId,
            agent: "codex",
            bundleId: bundleId,
            status: status,
            title: title,
            workspacePath: cwd,
            startedAt: modDate,
            updatedAt: modDate
        )

        if existing?.status != status && status == .running {
            session.startedAt = modDate
        }
        let statusChanged = existing?.status != status
        session.status = status
        session.actionReason = actionReason
        session.title = title
        session.bundleId = bundleId
        if let cwd { session.workspacePath = cwd }
        if let lastPrompt { session.lastUserInput = lastPrompt }
        if let lastPreview { session.lastMessagePreview = lastPreview }
        session.updatedAt = modDate
        if statusChanged {
            session.acknowledged = (actionReason == "Interrupted")
        }

        try? SessionStorage.write(session, notify: false)
    }
}
