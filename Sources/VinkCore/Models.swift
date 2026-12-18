import Foundation

public enum AgentStatus: String, Codable, CaseIterable, Sendable {
    case running = "running"
    case needsAction = "needs_action"
    case done = "done"
    case error = "error"

    /// Higher priority floats to the top and drives aggregate indicator state.
    public var sortPriority: Int {
        switch self {
        case .needsAction: return 4
        case .error: return 3
        case .running: return 2
        case .done: return 1
        }
    }

    public var displayName: String {
        switch self {
        case .running: return "Running"
        case .needsAction: return "Needs Action"
        case .done: return "Done"
        case .error: return "Error"
        }
    }

    public var shortLabel: String {
        switch self {
        case .running: return "Running"
        case .needsAction: return "Action"
        case .done: return "Done"
        case .error: return "Error"
        }
    }
}

public enum AgentIntegrationKind: String, CaseIterable, Identifiable, Sendable {
    case antigravity = "antigravity"
    case claudeCode = "claude"
    case codex = "codex"
    case cursor = "cursor"
    case openCode = "opencode"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .antigravity: return "Antigravity & IDE"
        case .claudeCode: return "Claude Code"
        case .codex: return "Codex"
        case .cursor: return "Cursor"
        case .openCode: return "OpenCode"
        }
    }

    public var subtitle: String {
        switch self {
        case .antigravity: return "~/.gemini/config/hooks.json"
        case .claudeCode: return "~/.claude/settings.json"
        case .codex: return "Passive watch on ~/.codex/sessions"
        case .cursor: return "~/.cursor/hooks.json"
        case .openCode: return "~/.config/opencode/plugins/vink.js"
        }
    }
}

public struct AgentSession: Codable, Identifiable, Equatable, Sendable {
    public var id: String
    public var agent: String
    public var bundleId: String?
    public var status: AgentStatus
    public var actionReason: String?
    public var title: String
    public var workspacePath: String?
    public var lastUserInput: String?
    public var lastMessagePreview: String?
    public var questionOptions: [String]?
    public var transcriptPath: String?
    public var currentTool: String?
    public var currentToolDetail: String?
    public var modelName: String?
    public var requestFeedbackPending: Bool
    public var startedAt: Date
    public var updatedAt: Date
    public var acknowledged: Bool

    public init(
        id: String,
        agent: String = "antigravity",
        bundleId: String? = "com.google.antigravity",
        status: AgentStatus = .running,
        actionReason: String? = nil,
        title: String = "Session",
        workspacePath: String? = nil,
        lastUserInput: String? = nil,
        lastMessagePreview: String? = nil,
        questionOptions: [String]? = nil,
        transcriptPath: String? = nil,
        currentTool: String? = nil,
        currentToolDetail: String? = nil,
        modelName: String? = nil,
        requestFeedbackPending: Bool = false,
        startedAt: Date = Date(),
        updatedAt: Date = Date(),
        acknowledged: Bool = false
    ) {
        self.id = id
        self.agent = agent
        self.bundleId = bundleId
        self.status = status
        self.actionReason = actionReason
        self.title = title
        self.workspacePath = workspacePath
        self.lastUserInput = lastUserInput
        self.lastMessagePreview = lastMessagePreview
        self.questionOptions = questionOptions
        self.transcriptPath = transcriptPath
        self.currentTool = currentTool
        self.currentToolDetail = currentToolDetail
        self.modelName = modelName
        self.requestFeedbackPending = requestFeedbackPending
        self.startedAt = startedAt
        self.updatedAt = updatedAt
        self.acknowledged = acknowledged
    }

    public var agentDisplayName: String {
        switch agent.lowercased() {
        case "antigravity": return "Antigravity"
        case "antigravity-ide": return "Antigravity IDE"
        case "antigravity-cli": return "Antigravity CLI"
        case "claude", "claude-code": return "Claude Code"
        case "codex": return "Codex"
        case "cursor": return "Cursor"
        case "opencode": return "OpenCode"
        default: return agent.isEmpty ? "Agent" : agent.capitalized
        }
    }

    public var resolvedBundleId: String? {
        if let bundleId, !bundleId.isEmpty {
            return bundleId
        }
        switch agent.lowercased() {
        case "antigravity": return "com.google.antigravity"
        case "antigravity-ide": return "com.google.antigravity-ide"
        case "claude", "claude-code": return "com.anthropic.claudefordesktop"
        case "codex": return "com.openai.codex"
        case "cursor": return "com.todesktop.230313mzl4w4u92"
        default: return nil
        }
    }

    public var isUnreadAttention: Bool {
        switch status {
        case .needsAction, .error, .done:
            return !acknowledged
        case .running:
            return false
        }
    }

    public var subtitle: String {
        switch status {
        case .needsAction:
            return actionReason ?? "Waiting for your input"
        case .error:
            return actionReason ?? "Stopped with an error"
        case .running:
            if let tool = currentTool, !tool.isEmpty {
                if tool == "background_task" {
                    return currentToolDetail ?? "Background task running..."
                }
                let prettyTool = Self.prettyToolName(tool)
                if let detail = currentToolDetail, !detail.isEmpty {
                    return "\(prettyTool): \(detail)"
                }
                return prettyTool
            }
            return "Thinking..."
        case .done:
            if let reason = actionReason, !reason.isEmpty {
                let lower = reason.lowercased()
                if lower != "done" && lower != "ferdig" {
                    return reason
                }
            }
            return ""
        }
    }

    private static func prettyToolName(_ raw: String) -> String {
        switch raw.lowercased() {
        case "run_command", "bash", "shell": return "Running"
        case "read_file", "view_file", "read": return "Reading"
        case "write_file", "write": return "Writing"
        case "edit_file", "edit", "multiedit": return "Editing"
        case "search_web", "websearch", "webfetch": return "Searching web"
        case "grep", "glob", "find_by_name": return "Searching files"
        case "ask_question": return "Asking question"
        case "invoke_subagent", "task": return "Running subagent"
        case "background_task": return "Background task"
        default:
            return raw.replacingOccurrences(of: "_", with: " ").capitalized
        }
    }
}

public enum VinkPaths {
    public static let darwinNotificationName = "com.vink.sessionsDidChange"

    public static var homeDirectory: URL {
        FileManager.default.homeDirectoryForCurrentUser
    }

    public static var baseDirectory: URL {
        homeDirectory.appendingPathComponent(".vink", isDirectory: true)
    }

    public static var sessionsDirectory: URL {
        baseDirectory.appendingPathComponent("sessions", isDirectory: true)
    }

    public static var binDirectory: URL {
        baseDirectory.appendingPathComponent("bin", isDirectory: true)
    }

    public static var hookBinaryURL: URL {
        binDirectory.appendingPathComponent("vink-hook")
    }

    public static var antigravityHooksConfigURL: URL {
        homeDirectory
            .appendingPathComponent(".gemini", isDirectory: true)
            .appendingPathComponent("config", isDirectory: true)
            .appendingPathComponent("hooks.json")
    }

    public static var claudeSettingsURL: URL {
        homeDirectory
            .appendingPathComponent(".claude", isDirectory: true)
            .appendingPathComponent("settings.json")
    }

    public static var codexSessionsDirectory: URL {
        homeDirectory
            .appendingPathComponent(".codex", isDirectory: true)
            .appendingPathComponent("sessions", isDirectory: true)
    }

    public static var cursorHooksConfigURL: URL {
        homeDirectory
            .appendingPathComponent(".cursor", isDirectory: true)
            .appendingPathComponent("hooks.json")
    }

    public static var openCodePluginURL: URL {
        homeDirectory
            .appendingPathComponent(".config", isDirectory: true)
            .appendingPathComponent("opencode", isDirectory: true)
            .appendingPathComponent("plugins", isDirectory: true)
            .appendingPathComponent("vink.js")
    }
}
