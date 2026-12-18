import Foundation

public enum TranscriptReader {
    /// Reads only the tail of a JSONL transcript file to keep hook execution < 2ms.
    private static func readTailLines(at path: String, maxBytes: UInt64 = 48_000) -> [String] {
        guard let handle = FileHandle(forReadingAtPath: path) else { return [] }
        defer { try? handle.close() }

        let fileSize = handle.seekToEndOfFile()
        if fileSize == 0 { return [] }
        let offset = fileSize > maxBytes ? fileSize - maxBytes : 0
        handle.seek(toFileOffset: offset)
        let data = handle.readDataToEndOfFile()
        guard let text = String(data: data, encoding: .utf8) else { return [] }
        var lines = text.components(separatedBy: .newlines).filter { !$0.isEmpty }
        if offset > 0 && !lines.isEmpty {
            lines.removeFirst() // first line may be partial
        }
        return lines
    }

    /// Cleans markdown noise and trims text into a crisp multi-line preview.
    public static func cleanPreview(_ raw: String, maxLength: Int = 260) -> String? {
        var text = raw
        // Strip fenced code blocks into a short placeholder
        if let regex = try? NSRegularExpression(pattern: "```[\\s\\S]*?```", options: []) {
            text = regex.stringByReplacingMatches(
                in: text,
                range: NSRange(text.startIndex..., in: text),
                withTemplate: "[code]"
            )
        }
        // Strip markdown links [label](url) -> label
        if let regex = try? NSRegularExpression(pattern: "\\[([^\\]]+)\\]\\([^\\)]+\\)", options: []) {
            text = regex.stringByReplacingMatches(
                in: text,
                range: NSRange(text.startIndex..., in: text),
                withTemplate: "$1"
            )
        }
        // Strip heading hashes, bold/italic markers, and collapse blank lines
        let cleanedLines = text
            .components(separatedBy: .newlines)
            .map { line -> String in
                var l = line.trimmingCharacters(in: .whitespaces)
                while l.hasPrefix("#") || l.hasPrefix(">") {
                    l.removeFirst()
                    l = l.trimmingCharacters(in: .whitespaces)
                }
                l = l.replacingOccurrences(of: "**", with: "")
                l = l.replacingOccurrences(of: "__", with: "")
                l = l.replacingOccurrences(of: "`", with: "")
                return l
            }
            .filter { !$0.isEmpty && $0 != "---" && $0 != "***" }

        let joined = cleanedLines.prefix(4).joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !joined.isEmpty else { return nil }
        if joined.count <= maxLength {
            return joined
        }
        let endIdx = joined.index(joined.startIndex, offsetBy: maxLength - 1)
        return String(joined[..<endIdx]).trimmingCharacters(in: .whitespacesAndNewlines) + "…"
    }

    /// Extracts the last assistant reply from an Antigravity `transcript.jsonl`.
    public static func lastAntigravityMessage(at path: String) -> String? {
        let lines = readTailLines(at: path)
        for line in lines.reversed() {
            guard let data = line.data(using: .utf8),
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                continue
            }
            let type = (obj["type"] as? String) ?? ""
            if type == "PLANNER_RESPONSE" {
                if let content = obj["content"] as? String, !content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    return cleanPreview(content)
                }
            }
        }
        return nil
    }

    /// Extracts the last assistant reply from a Claude Code `transcript.jsonl`.
    public static func lastClaudeMessage(at path: String) -> String? {
        let lines = readTailLines(at: path)
        for line in lines.reversed() {
            guard let data = line.data(using: .utf8),
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                continue
            }
            if let type = obj["type"] as? String, type == "assistant",
               let message = obj["message"] as? [String: Any] {
                if let contentStr = message["content"] as? String, !contentStr.isEmpty {
                    return cleanPreview(contentStr)
                }
                if let blocks = message["content"] as? [[String: Any]] {
                    let texts = blocks.compactMap { block -> String? in
                        guard (block["type"] as? String) == "text" else { return nil }
                        return block["text"] as? String
                    }
                    let combined = texts.joined(separator: "\n")
                    if !combined.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        return cleanPreview(combined)
                    }
                }
            }
        }
        return nil
    }
}
