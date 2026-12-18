import Foundation

public enum WorkflowRunner: String, Codable, CaseIterable, Identifiable, Sendable {
    case antigravity = "antigravity"
    case claudeCode = "claude"
    case codex = "codex"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .antigravity: return "Antigravity (agy)"
        case .claudeCode: return "Claude Code"
        case .codex: return "Codex"
        }
    }

    public var shortName: String {
        switch self {
        case .antigravity: return "Antigravity"
        case .claudeCode: return "Claude Code"
        case .codex: return "Codex"
        }
    }

    public var agentKey: String {
        switch self {
        case .antigravity: return "antigravity"
        case .claudeCode: return "claude"
        case .codex: return "codex"
        }
    }

    public var bundleId: String {
        switch self {
        case .antigravity: return "com.google.antigravity"
        case .claudeCode: return "com.anthropic.claudefordesktop"
        case .codex: return "com.openai.codex"
        }
    }

    public var cliExecutableName: String {
        switch self {
        case .antigravity: return "agy"
        case .claudeCode: return "claude"
        case .codex: return "codex"
        }
    }
}

public enum WorkflowExecutionMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case background = "background"
    case interactiveTerminal = "terminal"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .background: return "Background Report"
        case .interactiveTerminal: return "Interactive Terminal"
        }
    }

    public var description: String {
        switch self {
        case .background:
            return "Runs silently in the background via CLI. Progress shows in Vink and the full report opens in the Result Viewer."
        case .interactiveTerminal:
            return "Opens a live interactive CLI session in Terminal so you can watch and continue chatting directly."
        }
    }
}

public enum ScheduleKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case manual = "manual"
    case daily = "daily"
    case weekdays = "weekdays"
    case interval = "interval"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .manual: return "Manual only"
        case .daily: return "Every day"
        case .weekdays: return "Weekdays (Mon–Fri)"
        case .interval: return "Every N hours"
        }
    }
}

public struct WorkflowSchedule: Codable, Equatable, Sendable {
    public var kind: ScheduleKind
    public var enabled: Bool
    public var hour: Int
    public var minute: Int
    public var intervalHours: Int

    public init(
        kind: ScheduleKind = .manual,
        enabled: Bool = false,
        hour: Int = 9,
        minute: Int = 0,
        intervalHours: Int = 2
    ) {
        self.kind = kind
        self.enabled = enabled
        self.hour = hour
        self.minute = minute
        self.intervalHours = max(1, intervalHours)
    }

    public var summaryLabel: String? {
        guard kind != .manual && enabled else { return nil }
        let timeStr = String(format: "%02d:%02d", hour, minute)
        switch kind {
        case .manual: return nil
        case .daily: return "Daily \(timeStr)"
        case .weekdays: return "Mon–Fri \(timeStr)"
        case .interval: return "Every \(intervalHours)h"
        }
    }
}

public struct AgentWorkflow: Codable, Identifiable, Equatable, Sendable {
    public var id: String
    public var name: String
    public var icon: String
    public var prompt: String
    public var runner: WorkflowRunner
    public var executionMode: WorkflowExecutionMode
    public var workspacePath: String
    public var schedule: WorkflowSchedule
    public var lastRunAt: Date?
    public var lastRunStatus: AgentStatus?

    public init(
        id: String = UUID().uuidString,
        name: String,
        icon: String = "sparkles",
        prompt: String,
        runner: WorkflowRunner = .antigravity,
        executionMode: WorkflowExecutionMode = .background,
        workspacePath: String = "",
        schedule: WorkflowSchedule = WorkflowSchedule(),
        lastRunAt: Date? = nil,
        lastRunStatus: AgentStatus? = nil
    ) {
        self.id = id
        self.name = name
        self.icon = icon
        self.prompt = prompt
        self.runner = runner
        self.executionMode = executionMode
        self.workspacePath = workspacePath
        self.schedule = schedule
        self.lastRunAt = lastRunAt
        self.lastRunStatus = lastRunStatus
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, icon, prompt, runner, executionMode, workspacePath, schedule, lastRunAt, lastRunStatus
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        icon = try c.decodeIfPresent(String.self, forKey: .icon) ?? "sparkles"
        prompt = try c.decode(String.self, forKey: .prompt)
        runner = try c.decodeIfPresent(WorkflowRunner.self, forKey: .runner) ?? .antigravity
        executionMode = try c.decodeIfPresent(WorkflowExecutionMode.self, forKey: .executionMode) ?? .background
        workspacePath = try c.decodeIfPresent(String.self, forKey: .workspacePath) ?? ""
        schedule = try c.decodeIfPresent(WorkflowSchedule.self, forKey: .schedule) ?? WorkflowSchedule()
        lastRunAt = try c.decodeIfPresent(Date.self, forKey: .lastRunAt)
        lastRunStatus = try c.decodeIfPresent(AgentStatus.self, forKey: .lastRunStatus)
    }

    public static let availableIcons: [String] = [
        "arrow.triangle.branch",
        "ladybug",
        "sun.max",
        "checklist",
        "magnifyingglass",
        "hammer",
        "sparkles",
        "doc.text",
        "bolt"
    ]

    /// Optional example drafts used only when the user clicks an example chip — never pre-saved.
    public static func exampleDraft(kind: String) -> AgentWorkflow {
        switch kind {
        case "pr":
            return AgentWorkflow(
                name: "Review Active PRs",
                icon: "arrow.triangle.branch",
                prompt: "Check all currently open Pull Requests in this project, summarize what each changes, and highlight risks or improvements to review first.",
                runner: .antigravity,
                executionMode: .background
            )
        case "bugs":
            return AgentWorkflow(
                name: "Find Next Bug or Task",
                icon: "ladybug",
                prompt: "Check the project board / open issues and suggest the top 3 highest-priority bugs or tasks I should pick up next, with brief context for each.",
                runner: .antigravity,
                executionMode: .background
            )
        default:
            return AgentWorkflow(
                name: "Morning Standup Brief",
                icon: "sun.max",
                prompt: "Summarize recent commits, open PRs, and unfinished work from the past 24 hours into a concise standup brief.",
                runner: .antigravity,
                executionMode: .background,
                schedule: WorkflowSchedule(kind: .weekdays, enabled: true, hour: 8, minute: 45)
            )
        }
    }
}

public enum WorkflowStorage {
    public static var workflowsFileURL: URL {
        VinkPaths.baseDirectory.appendingPathComponent("workflows.json")
    }

    public static var runsDirectoryURL: URL {
        VinkPaths.baseDirectory.appendingPathComponent("workflow-runs", isDirectory: true)
    }

    public static func outputURL(for workflowId: String) -> URL {
        runsDirectoryURL.appendingPathComponent("\(SessionStorage.sanitizedFileName(for: workflowId)).md")
    }

    private static func makeEncoder() -> JSONEncoder {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        enc.dateEncodingStrategy = .iso8601
        return enc
    }

    private static func makeDecoder() -> JSONDecoder {
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        return dec
    }

    public static func loadAll() -> [AgentWorkflow] {
        let fm = FileManager.default
        guard fm.fileExists(atPath: workflowsFileURL.path),
              let data = try? Data(contentsOf: workflowsFileURL),
              let list = try? makeDecoder().decode([AgentWorkflow].self, from: data) else {
            return []
        }
        return list
    }

    public static func saveAll(_ workflows: [AgentWorkflow]) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: VinkPaths.baseDirectory, withIntermediateDirectories: true)
        let data = try makeEncoder().encode(workflows)
        try data.write(to: workflowsFileURL, options: .atomic)
    }

    public static func saveOutput(_ markdown: String, for workflowId: String) {
        let fm = FileManager.default
        try? fm.createDirectory(at: runsDirectoryURL, withIntermediateDirectories: true)
        try? markdown.write(to: outputURL(for: workflowId), atomically: true, encoding: .utf8)
    }

    public static func loadOutput(for workflowId: String) -> String? {
        try? String(contentsOf: outputURL(for: workflowId), encoding: .utf8)
    }
}
