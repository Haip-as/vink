import Foundation
import AppKit
import Combine
import VinkCore

@MainActor
final class WorkflowManager: ObservableObject {
    static let shared = WorkflowManager()

    @Published private(set) var workflows: [AgentWorkflow] = []
    @Published private(set) var runningWorkflowIds: Set<String> = []

    private var activeProcesses: [String: Process] = [:]
    private var scheduleTimer: Timer?
    private var lastScheduleCheckKey: [String: String] = [:]

    private init() {
        workflows = WorkflowStorage.loadAll()
        startScheduler()
    }

    // MARK: - CRUD

    func add(_ workflow: AgentWorkflow) {
        workflows.append(workflow)
        persist()
    }

    func update(_ workflow: AgentWorkflow) {
        if let idx = workflows.firstIndex(where: { $0.id == workflow.id }) {
            workflows[idx] = workflow
            persist()
        }
    }

    func delete(_ workflow: AgentWorkflow) {
        cancel(workflowId: workflow.id)
        workflows.removeAll { $0.id == workflow.id }
        persist()
    }

    func toggleSchedule(for workflow: AgentWorkflow) {
        var updated = workflow
        updated.schedule.enabled.toggle()
        if updated.schedule.enabled && updated.schedule.kind == .manual {
            updated.schedule.kind = .weekdays
        }
        update(updated)
    }

    func workflow(forSessionId sessionId: String) -> AgentWorkflow? {
        guard sessionId.hasPrefix("workflow-") else { return nil }
        let wfId = String(sessionId.dropFirst("workflow-".count))
        return workflows.first(where: { $0.id == wfId })
    }

    func hasSavedOutput(for workflowId: String) -> Bool {
        WorkflowStorage.loadOutput(for: workflowId) != nil
    }

    private func persist() {
        try? WorkflowStorage.saveAll(workflows)
    }

    func recentWorkspacePaths() -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        let fm = FileManager.default
        for session in SessionMonitor.shared.sessions {
            if let path = session.workspacePath, !path.isEmpty, fm.fileExists(atPath: path) {
                if seen.insert(path).inserted {
                    result.append(path)
                }
            }
        }
        for wf in workflows where !wf.workspacePath.isEmpty && fm.fileExists(atPath: wf.workspacePath) {
            if seen.insert(wf.workspacePath).inserted {
                result.append(wf.workspacePath)
            }
        }
        return result
    }

    func openNewWorkflowEditor(draft: AgentWorkflow? = nil) {
        let initial = draft ?? AgentWorkflow(name: "", icon: "sparkles", prompt: "", runner: .antigravity)
        WorkflowEditorWindowController.shared.open(
            workflow: initial,
            isNew: true,
            recentFolders: recentWorkspacePaths(),
            onSave: { [weak self] saved in
                self?.add(saved)
            }
        )
    }

    func openEditWorkflowEditor(for workflow: AgentWorkflow) {
        WorkflowEditorWindowController.shared.open(
            workflow: workflow,
            isNew: false,
            recentFolders: recentWorkspacePaths(),
            onSave: { [weak self] saved in
                self?.update(saved)
            },
            onDelete: { [weak self] in
                self?.delete(workflow)
            }
        )
    }

    // MARK: - Execution

    func isRunning(_ workflowId: String) -> Bool {
        runningWorkflowIds.contains(workflowId)
    }

    func cancel(workflowId: String) {
        if let proc = activeProcesses[workflowId], proc.isRunning {
            proc.terminate()
        }
        activeProcesses.removeValue(forKey: workflowId)
        runningWorkflowIds.remove(workflowId)

        let sessionId = "workflow-\(workflowId)"
        if var session = SessionStorage.read(id: sessionId) {
            session.status = .done
            session.actionReason = "Canceled"
            session.currentTool = nil
            session.currentToolDetail = nil
            session.updatedAt = Date()
            session.acknowledged = true
            try? SessionStorage.write(session, notify: true)
        }
    }

    func run(_ workflow: AgentWorkflow, overrideRunner: WorkflowRunner? = nil) {
        let runner = overrideRunner ?? workflow.runner
        guard !isRunning(workflow.id) else { return }

        guard let executablePath = Self.resolveExecutable(for: runner) else {
            markWorkflowFailed(
                workflow: workflow,
                runner: runner,
                message: "Could not find '\(runner.cliExecutableName)' CLI in PATH. Install \(runner.displayName) or pick another runner."
            )
            return
        }

        if workflow.executionMode == .interactiveTerminal {
            launchInInteractiveTerminal(workflow: workflow, runner: runner, executablePath: executablePath)
            return
        }

        runningWorkflowIds.insert(workflow.id)
        let now = Date()
        let sessionId = "workflow-\(workflow.id)"

        // Create live session immediately so PulseBuddy, Notch, and HUD wake up at once
        let session = AgentSession(
            id: sessionId,
            agent: runner.agentKey,
            bundleId: runner.bundleId,
            status: .running,
            actionReason: nil,
            title: workflow.name,
            workspacePath: workflow.workspacePath.isEmpty ? nil : workflow.workspacePath,
            lastUserInput: String(workflow.prompt.prefix(110)),
            lastMessagePreview: nil,
            questionOptions: nil,
            transcriptPath: nil,
            currentTool: "workflow",
            currentToolDetail: "Background CLI (\(runner.shortName))…",
            startedAt: now,
            updatedAt: now,
            acknowledged: false
        )
        try? SessionStorage.write(session, notify: true)

        // Update workflow metadata
        var updatedWf = workflow
        updatedWf.lastRunAt = now
        updatedWf.lastRunStatus = .running
        update(updatedWf)

        let process = Process()
        process.executableURL = URL(fileURLWithPath: executablePath)
        process.arguments = Self.cliArguments(for: runner, prompt: workflow.prompt)

        let workingDir: URL
        if !workflow.workspacePath.isEmpty && FileManager.default.fileExists(atPath: workflow.workspacePath) {
            workingDir = URL(fileURLWithPath: workflow.workspacePath, isDirectory: true)
        } else {
            workingDir = FileManager.default.homeDirectoryForCurrentUser
        }
        process.currentDirectoryURL = workingDir

        var env = Self.enrichedEnvironment()
        env["VINK_WORKFLOW_ID"] = workflow.id
        env["VINK_WORKFLOW_NAME"] = workflow.name
        process.environment = env

        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        process.standardOutput = stdoutPipe
        process.standardError = stderrPipe
        process.standardInput = FileHandle.nullDevice

        activeProcesses[workflow.id] = process

        DispatchQueue.global(qos: .userInitiated).async {
            var stdoutData = Data()
            var stderrData = Data()

            let readGroup = DispatchGroup()
            readGroup.enter()
            DispatchQueue.global(qos: .utility).async {
                stdoutData = stdoutPipe.fileHandleForReading.readDataToEndOfFile()
                readGroup.leave()
            }
            readGroup.enter()
            DispatchQueue.global(qos: .utility).async {
                stderrData = stderrPipe.fileHandleForReading.readDataToEndOfFile()
                readGroup.leave()
            }

            do {
                try process.run()
                process.waitUntilExit()
                readGroup.wait()

                let exitCode = process.terminationStatus
                let outText = String(data: stdoutData, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                let errText = String(data: stderrData, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

                Task { @MainActor in
                    self.handleCompletion(
                        workflowId: workflow.id,
                        workflowName: workflow.name,
                        runner: runner,
                        exitCode: exitCode,
                        stdout: outText,
                        stderr: errText
                    )
                }
            } catch {
                Task { @MainActor in
                    self.markWorkflowFailed(
                        workflow: workflow,
                        runner: runner,
                        message: "Failed to launch \(runner.cliExecutableName): \(error.localizedDescription)"
                    )
                }
            }
        }
    }

    private func handleCompletion(
        workflowId: String,
        workflowName: String,
        runner: WorkflowRunner,
        exitCode: Int32,
        stdout: String,
        stderr: String
    ) {
        let wasCanceled = !runningWorkflowIds.contains(workflowId)
        activeProcesses.removeValue(forKey: workflowId)
        runningWorkflowIds.remove(workflowId)
        guard !wasCanceled else { return }

        let now = Date()
        let succeeded = (exitCode == 0)
        let fullOutput: String
        if !stdout.isEmpty {
            fullOutput = stdout
        } else if !stderr.isEmpty {
            fullOutput = stderr
        } else {
            fullOutput = succeeded ? "Completed with no output." : "Exited with status \(exitCode)."
        }

        WorkflowStorage.saveOutput(fullOutput, for: workflowId)

        let sessionId = "workflow-\(workflowId)"
        var session = SessionStorage.read(id: sessionId) ?? AgentSession(
            id: sessionId,
            agent: runner.agentKey,
            bundleId: runner.bundleId,
            status: succeeded ? .done : .error,
            title: workflowName,
            startedAt: now,
            updatedAt: now
        )
        session.title = workflowName
        session.status = succeeded ? .done : .error
        session.currentTool = nil
        session.currentToolDetail = nil
        session.actionReason = succeeded ? nil : "Exited with code \(exitCode)"
        session.lastMessagePreview = TranscriptReader.cleanPreview(fullOutput, maxLength: 260)
        session.updatedAt = now
        session.acknowledged = false
        try? SessionStorage.write(session, notify: true)

        if let idx = workflows.firstIndex(where: { $0.id == workflowId }) {
            workflows[idx].lastRunAt = now
            workflows[idx].lastRunStatus = succeeded ? .done : .error
            persist()
        }
    }

    private func launchInInteractiveTerminal(workflow: AgentWorkflow, runner: WorkflowRunner, executablePath: String) {
        let now = Date()
        let folder = (!workflow.workspacePath.isEmpty && FileManager.default.fileExists(atPath: workflow.workspacePath))
            ? workflow.workspacePath
            : FileManager.default.homeDirectoryForCurrentUser.path

        func shellQuote(_ s: String) -> String {
            "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'"
        }

        let cliInvocation: String
        switch runner {
        case .antigravity:
            cliInvocation = "\(shellQuote(executablePath)) -i \(shellQuote(workflow.prompt))"
        case .claudeCode:
            cliInvocation = "\(shellQuote(executablePath)) \(shellQuote(workflow.prompt))"
        case .codex:
            cliInvocation = "\(shellQuote(executablePath)) \(shellQuote(workflow.prompt))"
        }

        let fullCommand = "cd \(shellQuote(folder)) && VINK_WORKFLOW_ID=\(shellQuote(workflow.id)) VINK_WORKFLOW_NAME=\(shellQuote(workflow.name)) \(cliInvocation)"
        let appleScriptEscaped = fullCommand
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")

        let script = """
        tell application "Terminal"
            activate
            do script "\(appleScriptEscaped)"
        end tell
        """

        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        proc.arguments = ["-e", script]
        try? proc.run()

        var updatedWf = workflow
        updatedWf.lastRunAt = now
        updatedWf.lastRunStatus = .running
        update(updatedWf)
    }

    private func markWorkflowFailed(workflow: AgentWorkflow, runner: WorkflowRunner, message: String) {
        activeProcesses.removeValue(forKey: workflow.id)
        runningWorkflowIds.remove(workflow.id)

        WorkflowStorage.saveOutput(message, for: workflow.id)
        let now = Date()
        let session = AgentSession(
            id: "workflow-\(workflow.id)",
            agent: runner.agentKey,
            bundleId: runner.bundleId,
            status: .error,
            actionReason: "Failed to run",
            title: workflow.name,
            workspacePath: workflow.workspacePath.isEmpty ? nil : workflow.workspacePath,
            lastUserInput: String(workflow.prompt.prefix(110)),
            lastMessagePreview: message,
            startedAt: now,
            updatedAt: now,
            acknowledged: false
        )
        try? SessionStorage.write(session, notify: true)

        if let idx = workflows.firstIndex(where: { $0.id == workflow.id }) {
            workflows[idx].lastRunAt = now
            workflows[idx].lastRunStatus = .error
            persist()
        }
    }

    // MARK: - Scheduler

    private func startScheduler() {
        scheduleTimer = Timer.scheduledTimer(withTimeInterval: 30.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.checkSchedules()
            }
        }
    }

    private func checkSchedules() {
        let now = Date()
        let calendar = Calendar.current
        let comps = calendar.dateComponents([.year, .month, .day, .weekday, .hour, .minute], from: now)
        guard let year = comps.year, let month = comps.month, let day = comps.day,
              let weekday = comps.weekday, let hour = comps.hour, let minute = comps.minute else {
            return
        }

        let minuteKey = "\(year)-\(month)-\(day)-\(hour):\(minute)"

        for wf in workflows {
            guard wf.schedule.enabled, wf.schedule.kind != .manual, !isRunning(wf.id) else {
                continue
            }

            switch wf.schedule.kind {
            case .manual:
                break
            case .daily:
                if hour == wf.schedule.hour && minute == wf.schedule.minute && lastScheduleCheckKey[wf.id] != minuteKey {
                    lastScheduleCheckKey[wf.id] = minuteKey
                    run(wf)
                }
            case .weekdays:
                let isWeekday = (2...6).contains(weekday) // 2 = Monday ... 6 = Friday
                if isWeekday && hour == wf.schedule.hour && minute == wf.schedule.minute && lastScheduleCheckKey[wf.id] != minuteKey {
                    lastScheduleCheckKey[wf.id] = minuteKey
                    run(wf)
                }
            case .interval:
                let intervalSeconds = TimeInterval(max(1, wf.schedule.intervalHours) * 3600)
                let lastRun = wf.lastRunAt ?? .distantPast
                if now.timeIntervalSince(lastRun) >= intervalSeconds {
                    run(wf)
                }
            case .cron:
                if let expr = try? CronExpression(wf.schedule.cronExpression),
                   expr.matches(now),
                   lastScheduleCheckKey[wf.id] != minuteKey {
                    lastScheduleCheckKey[wf.id] = minuteKey
                    run(wf)
                }
            }
        }
    }

    // MARK: - CLI Resolution

    nonisolated static func isRunnerAvailable(_ runner: WorkflowRunner) -> Bool {
        resolveExecutable(for: runner) != nil
    }

    private static func cliArguments(for runner: WorkflowRunner, prompt: String) -> [String] {
        switch runner {
        case .antigravity:
            return ["--print", prompt]
        case .claudeCode:
            return ["-p", prompt]
        case .codex:
            return ["exec", prompt]
        }
    }

    nonisolated private static func searchPaths() -> [String] {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        var paths = [
            "\(home)/.local/bin",
            "/opt/homebrew/bin",
            "/usr/local/bin",
            "\(home)/.bun/bin",
            "\(home)/.cargo/bin"
        ]

        // Include active nvm node bin directories if present
        let nvmRoot = "\(home)/.nvm/versions/node"
        if let versions = try? FileManager.default.contentsOfDirectory(atPath: nvmRoot) {
            for v in versions.sorted().reversed() {
                paths.append("\(nvmRoot)/\(v)/bin")
            }
        }

        if let existing = ProcessInfo.processInfo.environment["PATH"] {
            paths.append(contentsOf: existing.split(separator: ":").map(String.init))
        }
        paths.append(contentsOf: ["/usr/bin", "/bin", "/usr/sbin", "/sbin"])
        return paths
    }

    nonisolated static func enrichedEnvironment() -> [String: String] {
        var env = ProcessInfo.processInfo.environment
        var seen = Set<String>()
        let uniquePaths = searchPaths().filter { seen.insert($0).inserted }
        env["PATH"] = uniquePaths.joined(separator: ":")
        return env
    }

    nonisolated static func resolveExecutable(for runner: WorkflowRunner) -> String? {
        let name = runner.cliExecutableName
        let fm = FileManager.default
        for dir in searchPaths() {
            let candidate = "\(dir)/\(name)"
            if fm.isExecutableFile(atPath: candidate) {
                return candidate
            }
        }
        return nil
    }
}
