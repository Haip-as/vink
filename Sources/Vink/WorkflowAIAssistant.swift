import Foundation
import VinkCore

struct GeneratedWorkflowDraft: Sendable {
    var name: String?
    var icon: String?
    var prompt: String
    var cronExpression: String?
}

enum WorkflowAIAssistantError: LocalizedError {
    case noRunnerInstalled
    case executionFailed(String)
    case emptyResponse

    var errorDescription: String? {
        switch self {
        case .noRunnerInstalled:
            return "No supported CLI found (agy, claude, or codex). Install one first."
        case .executionFailed(let msg):
            return msg
        case .emptyResponse:
            return "The AI returned an empty response. Try rephrasing your goal."
        }
    }
}

/// Uses the user's own local coding agent CLI (`agy`, `claude`, or `codex`) with zero extra API keys
/// to generate complete workflows (name, icon, crisp prompt, and optional 5-field cron) or polish existing prompts.
enum WorkflowAIAssistant {
    static func generate(
        goal: String,
        preferredRunner: WorkflowRunner,
        workspacePath: String
    ) async throws -> GeneratedWorkflowDraft {
        let (runner, execPath) = try resolveBestRunner(preferred: preferredRunner)
        let allowedIcons = AgentWorkflow.availableIcons.joined(separator: ", ")
        let repoHint = workspacePath.isEmpty
            ? "not specified"
            : URL(fileURLWithPath: workspacePath).lastPathComponent

        let metaPrompt = """
        You are helping a developer configure an automated coding-agent workflow in Vink (a macOS agent launcher).
        Do NOT call any tools, do NOT read files, and do NOT run shell commands. Respond ONLY with a single raw JSON object.

        User's goal: "\(goal)"
        Target project folder: \(repoHint)

        Return ONLY valid JSON with these keys:
        {
          "name": "Short 2-5 word title in the same language as the user's goal",
          "icon": "One of: \(allowedIcons)",
          "prompt": "A crisp, well-structured, actionable prompt for a coding agent (clear goal, what to inspect, concrete output format in concise bullet points, and clear scope/guardrails so it stays focused and read-only unless edits were requested). Write in the same language as the user's goal.",
          "cron": "Standard 5-field cron expression (min hour dom month dow, e.g. '0 8-16 * * 1-5' for hourly Mon-Fri 08:00-16:00) ONLY if the user mentioned a schedule/cadence, otherwise empty string \"\""
        }
        """

        let raw = try await runSilentCLI(runner: runner, executablePath: execPath, prompt: metaPrompt)
        return parseDraft(from: raw)
    }

    static func improvePrompt(
        existingPrompt: String,
        workflowName: String,
        preferredRunner: WorkflowRunner
    ) async throws -> String {
        let (runner, execPath) = try resolveBestRunner(preferred: preferredRunner)

        let metaPrompt = """
        You are an expert at writing crisp, high-signal prompts for autonomous coding agents.
        Do NOT call any tools, do NOT read files, and do NOT run shell commands.
        Rewrite the draft workflow prompt below so it is concrete, structured, unambiguous, specifies a concise scannable output format, and stays safe/focused. Keep the same language as the draft.
        Return ONLY the improved prompt text — no preamble, no markdown code fences.

        Workflow name: \(workflowName.isEmpty ? "Untitled" : workflowName)
        Draft prompt:
        \(existingPrompt)
        """

        let raw = try await runSilentCLI(runner: runner, executablePath: execPath, prompt: metaPrompt)
        let cleaned = stripOuterCodeFence(raw).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { throw WorkflowAIAssistantError.emptyResponse }
        return cleaned
    }

    // MARK: - Private Helpers

    private static func resolveBestRunner(preferred: WorkflowRunner) throws -> (WorkflowRunner, String) {
        if let path = WorkflowManager.resolveExecutable(for: preferred) {
            return (preferred, path)
        }
        for candidate in WorkflowRunner.allCases {
            if let path = WorkflowManager.resolveExecutable(for: candidate) {
                return (candidate, path)
            }
        }
        throw WorkflowAIAssistantError.noRunnerInstalled
    }

    private static func runSilentCLI(runner: WorkflowRunner, executablePath: String, prompt: String) async throws -> String {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let proc = Process()
                proc.executableURL = URL(fileURLWithPath: executablePath)
                switch runner {
                case .antigravity:
                    proc.arguments = ["--print", "--model", "flash", "--disable-slash-commands", prompt]
                case .claudeCode:
                    proc.arguments = ["-p", prompt]
                case .codex:
                    proc.arguments = ["exec", prompt]
                }

                proc.currentDirectoryURL = FileManager.default.homeDirectoryForCurrentUser

                var env = WorkflowManager.enrichedEnvironment()
                env["VINK_IGNORE_HOOK"] = "1"
                proc.environment = env

                let outPipe = Pipe()
                let errPipe = Pipe()
                proc.standardOutput = outPipe
                proc.standardError = errPipe
                proc.standardInput = FileHandle.nullDevice

                var outData = Data()
                var errData = Data()
                let readGroup = DispatchGroup()
                readGroup.enter()
                DispatchQueue.global(qos: .utility).async {
                    outData = outPipe.fileHandleForReading.readDataToEndOfFile()
                    readGroup.leave()
                }
                readGroup.enter()
                DispatchQueue.global(qos: .utility).async {
                    errData = errPipe.fileHandleForReading.readDataToEndOfFile()
                    readGroup.leave()
                }

                // 45s safety timeout so the editor never hangs forever
                let timeoutItem = DispatchWorkItem {
                    if proc.isRunning { proc.terminate() }
                }
                DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 45, execute: timeoutItem)

                do {
                    try proc.run()
                    proc.waitUntilExit()
                    timeoutItem.cancel()
                    readGroup.wait()

                    let outStr = String(data: outData, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                    let errStr = String(data: errData, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

                    if proc.terminationStatus == 0 && !outStr.isEmpty {
                        continuation.resume(returning: outStr)
                    } else if !outStr.isEmpty {
                        continuation.resume(returning: outStr)
                    } else {
                        let msg = errStr.isEmpty ? "CLI exited with code \(proc.terminationStatus)" : String(errStr.prefix(160))
                        continuation.resume(throwing: WorkflowAIAssistantError.executionFailed(msg))
                    }
                } catch {
                    timeoutItem.cancel()
                    continuation.resume(throwing: WorkflowAIAssistantError.executionFailed(error.localizedDescription))
                }
            }
        }
    }

    private static func parseDraft(from raw: String) -> GeneratedWorkflowDraft {
        let stripped = stripOuterCodeFence(raw)
        if let start = stripped.firstIndex(of: "{"),
           let end = stripped.lastIndex(of: "}"),
           start <= end {
            let jsonSlice = String(stripped[start...end])
            if let data = jsonSlice.data(using: .utf8),
               let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                let name = (obj["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
                let rawIcon = (obj["icon"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
                let validIcon = rawIcon.flatMap { AgentWorkflow.availableIcons.contains($0) ? $0 : nil }
                let prompt = ((obj["prompt"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                let rawCron = (obj["cron"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
                let validCron = rawCron.flatMap { !$0.isEmpty && (try? CronExpression($0)) != nil ? $0 : nil }

                if !prompt.isEmpty {
                    return GeneratedWorkflowDraft(
                        name: (name?.isEmpty == false) ? name : nil,
                        icon: validIcon,
                        prompt: prompt,
                        cronExpression: validCron
                    )
                }
            }
        }
        return GeneratedWorkflowDraft(name: nil, icon: nil, prompt: stripped.trimmingCharacters(in: .whitespacesAndNewlines), cronExpression: nil)
    }

    private static func stripOuterCodeFence(_ text: String) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("```") else { return trimmed }
        var lines = trimmed.components(separatedBy: .newlines)
        if !lines.isEmpty { lines.removeFirst() }
        if let last = lines.last, last.trimmingCharacters(in: .whitespaces) == "```" {
            lines.removeLast()
        }
        return lines.joined(separator: "\n")
    }
}
