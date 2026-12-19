import Foundation

public struct AgentIntegrationStatus: Identifiable, Equatable, Sendable {
    public let kind: AgentIntegrationKind
    public let isDetected: Bool
    public let isConnected: Bool

    public var id: String { kind.id }

    public init(kind: AgentIntegrationKind, isDetected: Bool, isConnected: Bool) {
        self.kind = kind
        self.isDetected = isDetected
        self.isConnected = isConnected
    }
}

public enum HookConfigManager {
    public static let hookKey = "vink"
    private static let markerSubstring = "vink-hook"

    // MARK: - Detection

    public static func isAgentDetected(_ kind: AgentIntegrationKind) -> Bool {
        let fm = FileManager.default
        let home = VinkPaths.homeDirectory.path
        switch kind {
        case .antigravity:
            return fm.fileExists(atPath: "/Applications/Antigravity.app")
                || fm.fileExists(atPath: "/Applications/Antigravity IDE.app")
                || fm.fileExists(atPath: "\(home)/.gemini/config")
        case .claudeCode:
            return fm.fileExists(atPath: "\(home)/.claude")
                || fm.fileExists(atPath: "/Applications/Claude.app")
        case .codex:
            return fm.fileExists(atPath: "\(home)/.codex")
                || fm.fileExists(atPath: "/Applications/Codex.app")
        case .cursor:
            return fm.fileExists(atPath: "\(home)/.cursor")
                || fm.fileExists(atPath: "/Applications/Cursor.app")
        case .openCode:
            return fm.fileExists(atPath: "\(home)/.config/opencode")
        }
    }

    public static func isConnected(_ kind: AgentIntegrationKind, codexWatcherEnabled: Bool = true) -> Bool {
        switch kind {
        case .antigravity:
            return isAntigravityHookInstalled()
        case .claudeCode:
            return isClaudeHookInstalled()
        case .codex:
            return codexWatcherEnabled && isAgentDetected(.codex)
        case .cursor:
            return isCursorHookInstalled()
        case .openCode:
            return FileManager.default.fileExists(atPath: VinkPaths.openCodePluginURL.path)
        }
    }

    public static func allStatuses(codexWatcherEnabled: Bool = true) -> [AgentIntegrationStatus] {
        AgentIntegrationKind.allCases.map { kind in
            AgentIntegrationStatus(
                kind: kind,
                isDetected: isAgentDetected(kind),
                isConnected: isConnected(kind, codexWatcherEnabled: codexWatcherEnabled)
            )
        }
    }

    public static func install(_ kind: AgentIntegrationKind, hookBinaryPath: String = VinkPaths.hookBinaryURL.path) throws {
        switch kind {
        case .antigravity:
            try installAntigravityHooks(hookBinaryPath: hookBinaryPath)
        case .claudeCode:
            try installClaudeHooks(hookBinaryPath: hookBinaryPath)
        case .codex:
            // Codex uses zero-config passive watching on ~/.codex/sessions (never modifies ~/.codex/config.toml)
            break
        case .cursor:
            try installCursorHooks(hookBinaryPath: hookBinaryPath)
        case .openCode:
            try installOpenCodePlugin(hookBinaryPath: hookBinaryPath)
        }
    }

    public static func uninstall(_ kind: AgentIntegrationKind) throws {
        switch kind {
        case .antigravity:
            try uninstallAntigravityHooks()
        case .claudeCode:
            try uninstallClaudeHooks()
        case .codex:
            break
        case .cursor:
            try uninstallCursorHooks()
        case .openCode:
            try? FileManager.default.removeItem(at: VinkPaths.openCodePluginURL)
        }
    }

    // MARK: - Antigravity & Antigravity IDE

    public static func isAntigravityHookInstalled() -> Bool {
        let url = VinkPaths.antigravityHooksConfigURL
        guard let data = try? Data(contentsOf: url),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let entry = json[hookKey] as? [String: Any] else {
            return false
        }
        if let enabled = entry["enabled"] as? Bool, !enabled {
            return false
        }
        return true
    }

    public static func installAntigravityHooks(hookBinaryPath: String = VinkPaths.hookBinaryURL.path) throws {
        let url = VinkPaths.antigravityHooksConfigURL
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)

        var root: [String: Any] = [:]
        if let data = try? Data(contentsOf: url),
           let existing = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            root = existing
        }

        let command = "\"\(hookBinaryPath)\" --antigravity"
        let flatHandler: [[String: Any]] = [
            ["type": "command", "command": command, "timeout": 5]
        ]
        let preToolHandler: [[String: Any]] = [
            ["matcher": "*", "hooks": [["type": "command", "command": command, "timeout": 60]]]
        ]
        let postToolHandler: [[String: Any]] = [
            ["matcher": "*", "hooks": flatHandler]
        ]

        root[hookKey] = [
            "enabled": true,
            "SessionStart": flatHandler,
            "PreInvocation": flatHandler,
            "PreToolUse": preToolHandler,
            "PostToolUse": postToolHandler,
            "PostInvocation": flatHandler,
            "Stop": flatHandler
        ]

        try writeJSON(root, to: url)
    }

    public static func uninstallAntigravityHooks() throws {
        let url = VinkPaths.antigravityHooksConfigURL
        guard let data = try? Data(contentsOf: url),
              var root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return
        }
        root.removeValue(forKey: hookKey)
        try writeJSON(root, to: url)
    }

    // MARK: - Claude Code (~/.claude/settings.json)

    public static func isClaudeHookInstalled() -> Bool {
        let url = VinkPaths.claudeSettingsURL
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { return false }
        return text.contains(markerSubstring)
    }

    public static func installClaudeHooks(hookBinaryPath: String = VinkPaths.hookBinaryURL.path) throws {
        let url = VinkPaths.claudeSettingsURL
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)

        var root: [String: Any] = [:]
        if let data = try? Data(contentsOf: url),
           let existing = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            root = existing
        }

        var hooks = (root["hooks"] as? [String: Any]) ?? [:]
        let command = "\"\(hookBinaryPath)\" --claude"
        let hookObj: [String: Any] = ["type": "command", "command": command]

        let eventsWithMatcher = ["PreToolUse", "PostToolUse"]
        let eventsPlain = ["SessionStart", "UserPromptSubmit", "Notification", "Stop", "SessionEnd"]

        for event in eventsWithMatcher {
            var list = (hooks[event] as? [[String: Any]]) ?? []
            list.removeAll { containsMarker($0) }
            list.append(["matcher": "*", "hooks": [hookObj]])
            hooks[event] = list
        }
        for event in eventsPlain {
            var list = (hooks[event] as? [[String: Any]]) ?? []
            list.removeAll { containsMarker($0) }
            list.append(["hooks": [hookObj]])
            hooks[event] = list
        }

        root["hooks"] = hooks
        try writeJSON(root, to: url)
    }

    public static func uninstallClaudeHooks() throws {
        let url = VinkPaths.claudeSettingsURL
        guard let data = try? Data(contentsOf: url),
              var root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              var hooks = root["hooks"] as? [String: Any] else {
            return
        }

        for (key, value) in hooks {
            if var list = value as? [[String: Any]] {
                list.removeAll { containsMarker($0) }
                if list.isEmpty {
                    hooks.removeValue(forKey: key)
                } else {
                    hooks[key] = list
                }
            }
        }
        if hooks.isEmpty {
            root.removeValue(forKey: "hooks")
        } else {
            root["hooks"] = hooks
        }
        try writeJSON(root, to: url)
    }

    // MARK: - Cursor (~/.cursor/hooks.json)

    public static func isCursorHookInstalled() -> Bool {
        let url = VinkPaths.cursorHooksConfigURL
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { return false }
        return text.contains(markerSubstring)
    }

    public static func installCursorHooks(hookBinaryPath: String = VinkPaths.hookBinaryURL.path) throws {
        let url = VinkPaths.cursorHooksConfigURL
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)

        var root: [String: Any] = ["version": 1]
        if let data = try? Data(contentsOf: url),
           let existing = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            root = existing
            if root["version"] == nil { root["version"] = 1 }
        }

        var hooks = (root["hooks"] as? [String: Any]) ?? [:]
        let command = "\"\(hookBinaryPath)\" --cursor"
        let entry: [String: Any] = ["command": command]

        let events = ["beforeSubmitPrompt", "beforeShellExecution", "beforeMCPExecution", "afterFileEdit", "stop"]
        for event in events {
            var list = (hooks[event] as? [[String: Any]]) ?? []
            list.removeAll { containsMarker($0) }
            list.append(entry)
            hooks[event] = list
        }

        root["hooks"] = hooks
        try writeJSON(root, to: url)
    }

    public static func uninstallCursorHooks() throws {
        let url = VinkPaths.cursorHooksConfigURL
        guard let data = try? Data(contentsOf: url),
              var root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              var hooks = root["hooks"] as? [String: Any] else {
            return
        }

        for (key, value) in hooks {
            if var list = value as? [[String: Any]] {
                list.removeAll { containsMarker($0) }
                if list.isEmpty {
                    hooks.removeValue(forKey: key)
                } else {
                    hooks[key] = list
                }
            }
        }
        root["hooks"] = hooks
        try writeJSON(root, to: url)
    }

    // MARK: - OpenCode (~/.config/opencode/plugins/vink.js)

    public static func installOpenCodePlugin(hookBinaryPath: String = VinkPaths.hookBinaryURL.path) throws {
        let url = VinkPaths.openCodePluginURL
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)

        let js = """
        // Vink plugin for OpenCode (auto-generated)
        import { execFile } from "node:child_process";
        import path from "node:path";

        const HOOK_BIN = \(jsonStringLiteral(hookBinaryPath));

        function report(args) {
          execFile(HOOK_BIN, args, { timeout: 3000 }, () => {});
        }

        export const VinkPlugin = async ({ directory }) => {
          const title = directory ? path.basename(directory) : "OpenCode";
          const baseArgs = (sessionId, status, detail) => {
            const args = [
              "--report",
              "--agent", "opencode",
              "--id", `opencode-${sessionId || "default"}`,
              "--status", status,
              "--title", title,
              "--workspace", directory || ""
            ];
            if (detail) args.push("--detail", detail);
            return args;
          };

          return {
            event: async ({ event }) => {
              const sid = event?.properties?.sessionID || event?.properties?.info?.id || "default";
              switch (event?.type) {
                case "session.status": {
                  const st = event?.properties?.status?.type;
                  if (st === "busy") report(baseArgs(sid, "running", "Working..."));
                  else if (st === "idle") report(baseArgs(sid, "done", ""));
                  break;
                }
                case "session.idle":
                  report(baseArgs(sid, "done", ""));
                  break;
                case "session.error":
                  report(baseArgs(sid, "error", "Session error"));
                  break;
                case "permission.updated":
                  report(baseArgs(sid, "needs_action", "Permission requested"));
                  break;
              }
            }
          };
        };
        """
        try js.write(to: url, atomically: true, encoding: .utf8)
    }

    // MARK: - Snippets & Helpers

    public static func genericCLISnippet(hookBinaryPath: String = VinkPaths.hookBinaryURL.path) -> String {
        """
        # Report status from any custom agent or shell script:
        \(hookBinaryPath) --report --agent custom --id "task-1" --status running --title "My Project" --detail "Running tests"
        \(hookBinaryPath) --report --agent custom --id "task-1" --status needs_action --title "My Project" --detail "Needs approval"
        \(hookBinaryPath) --report --agent custom --id "task-1" --status done --title "My Project" --preview "All 42 tests passed."
        """
    }

    private static func containsMarker(_ dict: [String: Any]) -> Bool {
        guard let data = try? JSONSerialization.data(withJSONObject: dict),
              let str = String(data: data, encoding: .utf8) else {
            return false
        }
        return str.contains(markerSubstring)
    }

    private static func writeJSON(_ obj: [String: Any], to url: URL) throws {
        let data = try JSONSerialization.data(withJSONObject: obj, options: [.prettyPrinted, .sortedKeys])
        try data.write(to: url, options: .atomic)
    }

    private static func jsonStringLiteral(_ value: String) -> String {
        let escaped = value
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        return "\"\(escaped)\""
    }
}
