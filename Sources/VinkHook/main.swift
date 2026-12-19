import Foundation
import Darwin
import VinkCore

// Fast, zero-dependency native hook reporter for Antigravity, Antigravity IDE,
// Claude Code, Cursor, OpenCode, and custom agents.
// Always exits 0 and emits valid JSON on stdout when invoked as a lifecycle hook.

func readStdinData() -> Data {
    FileHandle.standardInput.readDataToEndOfFile()
}

func truncate(_ text: String, maxLength: Int = 80) -> String {
    let cleaned = text
        .replacingOccurrences(of: "\n", with: " ")
        .replacingOccurrences(of: "\r", with: " ")
        .trimmingCharacters(in: .whitespacesAndNewlines)
    if cleaned.count <= maxLength {
        return cleaned
    }
    let endIndex = cleaned.index(cleaned.startIndex, offsetBy: maxLength - 1)
    return String(cleaned[..<endIndex]) + "…"
}

func deriveTitle(workspacePaths: [String]?, cwd: String?, fallback: String) -> String {
    if let first = workspacePaths?.first, !first.isEmpty {
        let name = URL(fileURLWithPath: first).lastPathComponent
        if !name.isEmpty && name != "/" {
            return name
        }
    }
    if let cwd, !cwd.isEmpty {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        if cwd != home && cwd != "/" {
            let name = URL(fileURLWithPath: cwd).lastPathComponent
            if !name.isEmpty {
                return name
            }
        }
    }
    return fallback
}

func ancestorExecutablePaths(maxDepth: Int = 10) -> [String] {
    var paths: [String] = []
    var pid = getppid()
    var buffer = [CChar](repeating: 0, count: 4096)

    for _ in 0..<maxDepth {
        guard pid > 1 else { break }
        let len = proc_pidpath(pid, &buffer, UInt32(buffer.count))
        if len > 0 {
            paths.append(String(cString: buffer))
        }

        var bsdInfo = proc_bsdinfo()
        let infoSize = Int32(MemoryLayout<proc_bsdinfo>.stride)
        let ret = proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &bsdInfo, infoSize)
        guard ret == infoSize else { break }
        let nextPid = pid_t(bsdInfo.pbi_ppid)
        if nextPid == pid || nextPid <= 1 { break }
        pid = nextPid
    }
    return paths
}

func detectHostingTerminalOrIDE(from ancestors: [String]) -> String? {
    for raw in ancestors {
        let path = raw.lowercased()
        if path.contains("antigravity ide.app") { return "com.google.antigravity-ide" }
        if path.contains("antigravity.app") { return "com.google.antigravity" }
        if path.contains("cursor.app") { return "com.todesktop.230313mzl4w4u92" }
        if path.contains("visual studio code.app") { return "com.microsoft.VSCode" }
        if path.contains("zed preview.app") { return "dev.zed.Zed-Preview" }
        if path.contains("zed.app") { return "dev.zed.Zed" }
        if path.contains("ghostty.app") { return "com.mitchellh.ghostty" }
        if path.contains("iterm.app") { return "com.googlecode.iterm2" }
        if path.contains("warp.app") { return "dev.warp.Warp-Stable" }
        if path.contains("kitty.app") { return "net.kovidgoyal.kitty" }
        if path.contains("wezterm.app") { return "com.github.wez.wezterm" }
        if path.contains("alacritty.app") { return "org.alacritty" }
        if path.contains("terminal.app") { return "com.apple.Terminal" }
    }
    return nil
}

func detectAntigravityProduct(transcriptPath: String?, artifactDirectoryPath: String?) -> (agent: String, bundleId: String) {
    let ancestors = ancestorExecutablePaths()
    for raw in ancestors {
        let path = raw.lowercased()
        if path.contains("antigravity ide.app") || path.contains("antigravity-ide") {
            return ("antigravity-ide", "com.google.antigravity-ide")
        }
        if path.contains("antigravity.app") {
            return ("antigravity", "com.google.antigravity")
        }
    }

    let combined = ((transcriptPath ?? "") + " " + (artifactDirectoryPath ?? "")).lowercased()
    if combined.contains("antigravity-ide") {
        return ("antigravity-ide", "com.google.antigravity-ide")
    }
    if combined.contains("antigravity-cli") {
        let host = detectHostingTerminalOrIDE(from: ancestors) ?? "com.apple.Terminal"
        return ("antigravity-cli", host)
    }

    return ("antigravity", "com.google.antigravity")
}

func extractQuestionDetails(from args: [String: Any]?) -> (question: String?, options: [String]?) {
    guard let args else { return (nil, nil) }
    var questionsObj: Any? = args["questions"]
    if let jsonString = questionsObj as? String,
       let data = jsonString.data(using: .utf8),
       let parsed = try? JSONSerialization.jsonObject(with: data) {
        questionsObj = parsed
    }
    guard let list = questionsObj as? [[String: Any]], let first = list.first else {
        return (nil, nil)
    }
    let q = (first["question"] as? String).flatMap { $0.isEmpty ? nil : truncate($0, maxLength: 180) }
    let opts = (first["options"] as? [String])?.prefix(4).map { truncate($0, maxLength: 56) }
    return (q, opts?.isEmpty == false ? opts : nil)
}

func extractArtifactFeedbackInfo(args: [String: Any]?) -> (requested: Bool, summary: String?) {
    guard let args else { return (false, nil) }
    var metaObj: Any? = args["ArtifactMetadata"] ?? args["artifactMetadata"]
    if let str = metaObj as? String,
       let data = str.data(using: .utf8),
       let parsed = try? JSONSerialization.jsonObject(with: data) {
        metaObj = parsed
    }
    guard let meta = metaObj as? [String: Any] else { return (false, nil) }

    var requested = false
    if let flag = meta["RequestFeedback"] as? Bool { requested = flag }
    else if let flag = meta["requestFeedback"] as? Bool { requested = flag }
    else if let str = meta["RequestFeedback"] as? String { requested = str.lowercased() == "true" }
    else if let str = meta["requestFeedback"] as? String { requested = str.lowercased() == "true" }

    let summary = ((meta["Summary"] as? String) ?? (meta["summary"] as? String))
        .flatMap { TranscriptReader.cleanPreview($0, maxLength: 240) }
    return (requested, summary)
}

func extractToolDetail(name: String, args: [String: Any]?) -> String? {
    guard let args else { return nil }
    switch name.lowercased() {
    case "run_command", "bash", "shell":
        if let summary = args["toolSummary"] as? String, !summary.isEmpty {
            return truncate(summary, maxLength: 54)
        }
        if let cmd = (args["CommandLine"] as? String) ?? (args["command"] as? String), !cmd.isEmpty {
            return truncate(cmd, maxLength: 54)
        }
    case "read_file", "view_file", "write_file", "edit_file", "read", "write", "edit":
        if let path = (args["Path"] as? String) ?? (args["path"] as? String) ?? (args["file_path"] as? String), !path.isEmpty {
            return URL(fileURLWithPath: path).lastPathComponent
        }
    case "search_web", "websearch":
        if let query = args["query"] as? String, !query.isEmpty {
            return truncate(query, maxLength: 54)
        }
    case "invoke_subagent", "task":
        if let role = (args["Role"] as? String) ?? (args["description"] as? String), !role.isEmpty {
            return truncate(role, maxLength: 54)
        }
    default:
        break
    }
    return nil
}

func currentTmuxPane() -> String? {
    let pane = ProcessInfo.processInfo.environment["TMUX_PANE"]
    return (pane?.isEmpty == false) ? pane : nil
}

func currentTTYPath() -> String? {
    if let tty = ProcessInfo.processInfo.environment["TTY"], !tty.isEmpty {
        return tty
    }
    if let cstr = ttyname(STDERR_FILENO) {
        return String(cString: cstr)
    }
    return nil
}

/// Checks if inline approval in Vink is enabled for this tool call; if so, blocks on `~/.vink/approval.sock`
/// until the user clicks Allow / Deny in Vink (failing open if Vink is closed or unreachable).
func requestInlineApprovalIfNeeded(
    session: inout AgentSession,
    toolName: String,
    toolArgs: [String: Any]?
) -> (allowed: Bool, denyReason: String?) {
    let runtime = HookRuntimeSettings.load()
    guard runtime.inlineApprovalMode.shouldGate(toolName: toolName) else {
        return (true, nil)
    }

    let rawCommand = (toolArgs?["CommandLine"] as? String)
        ?? (toolArgs?["command"] as? String)
        ?? (toolArgs?["Path"] as? String)
        ?? (toolArgs?["file_path"] as? String)

    // Skip gating if user previously chose "Always allow" for this command prefix
    if let cmd = rawCommand?.trimmingCharacters(in: .whitespacesAndNewlines), !cmd.isEmpty {
        for prefix in runtime.allowedPrefixes where !prefix.isEmpty {
            if cmd == prefix || cmd.hasPrefix(prefix + " ") {
                return (true, nil)
            }
        }
    }

    let sockPath = VinkPaths.approvalSocketPath
    guard FileManager.default.fileExists(atPath: sockPath) else {
        return (true, nil)
    }

    let detail = extractToolDetail(name: toolName, args: toolArgs) ?? toolName
    let req = PendingApproval(
        id: UUID().uuidString,
        sessionId: session.id,
        toolName: toolName,
        summary: detail,
        command: rawCommand.map { truncate($0, maxLength: 220) }
    )

    // Update session immediately so Vink wakes up showing Needs Action + command preview
    session.status = .needsAction
    session.actionReason = "Approve \(toolName == "run_command" || toolName.lowercased() == "bash" ? "command" : toolName)"
    session.lastMessagePreview = req.command ?? detail
    session.currentTool = toolName
    session.currentToolDetail = detail
    session.acknowledged = false
    try? SessionStorage.write(session, notify: true)

    let fd = socket(AF_UNIX, SOCK_STREAM, 0)
    guard fd >= 0 else { return (true, nil) }
    defer { close(fd) }

    var tv = timeval(tv_sec: 55, tv_usec: 0)
    setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))

    var addr = sockaddr_un()
    addr.sun_family = sa_family_t(AF_UNIX)
    let pathBytes = Array(sockPath.utf8)
    let maxLen = MemoryLayout.size(ofValue: addr.sun_path) - 1
    guard pathBytes.count <= maxLen else { return (true, nil) }
    withUnsafeMutablePointer(to: &addr.sun_path.0) { ptr in
        for (i, b) in pathBytes.enumerated() {
            ptr[i] = CChar(bitPattern: b)
        }
        ptr[pathBytes.count] = 0
    }

    let connected = withUnsafePointer(to: &addr) { ptr in
        ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockPtr in
            connect(fd, sockPtr, socklen_t(MemoryLayout<sockaddr_un>.size))
        }
    }
    guard connected == 0 else { return (true, nil) }

    guard let reqData = try? JSONEncoder().encode(req),
          var reqStr = String(data: reqData, encoding: .utf8) else {
        return (true, nil)
    }
    reqStr.append("\n")
    _ = reqStr.withCString { cstr in
        send(fd, cstr, strlen(cstr), 0)
    }

    var buf = [UInt8](repeating: 0, count: 4096)
    var respData = Data()
    while respData.count < 8192 {
        let n = recv(fd, &buf, buf.count, 0)
        if n <= 0 { break }
        respData.append(contentsOf: buf[0..<n])
        if respData.contains(UInt8(ascii: "\n")) { break }
    }

    if let line = String(data: respData, encoding: .utf8)?.components(separatedBy: .newlines).first,
       let data = line.data(using: .utf8),
       let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
       let decision = obj["decision"] as? String,
       decision == "deny" {
        let reason = (obj["reason"] as? String) ?? "Denied from Vink"
        return (false, reason)
    }

    return (true, nil)
}

// MARK: - Antigravity Hook Handler

func handleAntigravityHook() {
    let data = readStdinData()
    var hookEvent = ""
    var preToolDeniedReason: String?

    if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
        hookEvent = (json["hookEventName"] as? String) ?? ""
        let rawConversationId = (json["conversationId"] as? String) ?? "antigravity-default"
        let workflowOverrideId = ProcessInfo.processInfo.environment["VINK_WORKFLOW_ID"]
        let conversationId = workflowOverrideId.map { "workflow-\($0)" } ?? rawConversationId
        let workflowNameOverride = ProcessInfo.processInfo.environment["VINK_WORKFLOW_NAME"]
        let workspacePaths = json["workspacePaths"] as? [String]
        let cwd = json["cwd"] as? String
        let transcriptPath = json["transcriptPath"] as? String
        let artifactDirectoryPath = json["artifactDirectoryPath"] as? String
        let modelName = json["modelName"] as? String
        let lastUserInput = json["lastUserInput"] as? String

        let product = detectAntigravityProduct(
            transcriptPath: transcriptPath,
            artifactDirectoryPath: artifactDirectoryPath
        )

        let now = Date()
        var session = SessionStorage.read(id: conversationId) ?? AgentSession(
            id: conversationId,
            agent: product.agent,
            bundleId: product.bundleId,
            status: .running,
            title: deriveTitle(workspacePaths: workspacePaths, cwd: cwd, fallback: "General Chat"),
            workspacePath: workspacePaths?.first ?? cwd,
            transcriptPath: transcriptPath,
            startedAt: now,
            updatedAt: now
        )

        session.agent = product.agent
        session.bundleId = product.bundleId
        if let pane = currentTmuxPane() { session.tmuxPane = pane }
        if let tty = currentTTYPath() { session.ttyPath = tty }
        if let transcriptPath, !transcriptPath.isEmpty {
            session.transcriptPath = transcriptPath
        }
        if let wfName = workflowNameOverride, !wfName.isEmpty {
            session.title = wfName
        } else if let ws = workspacePaths?.first, !ws.isEmpty {
            session.workspacePath = ws
            session.title = deriveTitle(workspacePaths: workspacePaths, cwd: cwd, fallback: session.title)
        } else if session.title == "Antigravity" || session.title == "General Chat" || session.title == "Generell økt" {
            session.title = deriveTitle(workspacePaths: nil, cwd: cwd, fallback: "General Chat")
        }
        if let modelName, !modelName.isEmpty {
            session.modelName = modelName
        }
        if let lastUserInput, !lastUserInput.isEmpty {
            session.lastUserInput = truncate(lastUserInput, maxLength: 110)
        }
        session.updatedAt = now

        switch hookEvent {
        case "SessionStart":
            session.status = .running
            session.actionReason = nil
            session.currentTool = nil
            session.currentToolDetail = nil
            session.lastMessagePreview = nil
            session.questionOptions = nil
            session.requestFeedbackPending = false
            session.startedAt = now
            session.acknowledged = false

        case "PreInvocation":
            let invocationNum = (json["invocationNum"] as? Int) ?? 0
            if invocationNum == 0 || session.status != .running {
                session.startedAt = now
                session.requestFeedbackPending = false
                session.lastMessagePreview = nil
                session.questionOptions = nil
            }
            session.status = .running
            session.actionReason = nil
            session.currentTool = nil
            session.currentToolDetail = nil
            session.acknowledged = false

        case "PreToolUse":
            let toolCall = json["toolCall"] as? [String: Any]
            let toolName = (toolCall?["name"] as? String) ?? ""
            let toolArgs = toolCall?["args"] as? [String: Any]

            if toolName == "ask_question" {
                let details = extractQuestionDetails(from: toolArgs)
                session.status = .needsAction
                session.currentTool = toolName
                session.currentToolDetail = nil
                session.actionReason = "Asking a question"
                session.lastMessagePreview = details.question ?? "Waiting for your answer"
                session.questionOptions = details.options
                session.acknowledged = false
            } else {
                if toolName == "write_file" || toolName == "edit_file" {
                    let feedback = extractArtifactFeedbackInfo(args: toolArgs)
                    if feedback.requested {
                        session.requestFeedbackPending = true
                        if let summary = feedback.summary {
                            session.lastMessagePreview = summary
                        }
                    }
                }
                session.status = .running
                session.actionReason = nil
                session.questionOptions = nil
                session.currentTool = toolName
                session.currentToolDetail = extractToolDetail(name: toolName, args: toolArgs)
                session.acknowledged = false

                let approval = requestInlineApprovalIfNeeded(
                    session: &session,
                    toolName: toolName,
                    toolArgs: toolArgs
                )
                if !approval.allowed {
                    preToolDeniedReason = approval.denyReason ?? "Denied from Vink"
                    session.status = .running
                    session.actionReason = "Denied in Vink"
                } else {
                    session.status = .running
                    session.actionReason = nil
                }
            }

        case "PostToolUse":
            session.status = .running
            session.actionReason = nil
            session.questionOptions = nil
            session.currentTool = nil
            session.currentToolDetail = nil

        case "PostInvocation":
            if session.status != .needsAction {
                session.status = .running
            }

        case "Stop":
            let reason = (json["terminationReason"] as? String) ?? "NO_TOOL_CALL"
            let errText = (json["error"] as? String) ?? ""
            let fullyIdle = (json["fullyIdle"] as? Bool) ?? true

            if !fullyIdle && reason == "NO_TOOL_CALL" && errText.isEmpty && !session.requestFeedbackPending {
                session.status = .running
                session.currentTool = "background_task"
                session.currentToolDetail = "Background task running..."
                session.actionReason = nil
                session.acknowledged = false
            } else {
                session.currentTool = nil
                session.currentToolDetail = nil
                session.acknowledged = false

                // Extract last assistant message preview from transcript.jsonl
                if !session.requestFeedbackPending {
                    session.questionOptions = nil
                    if let tPath = session.transcriptPath,
                       let reply = TranscriptReader.lastAntigravityMessage(at: tPath) {
                        session.lastMessagePreview = reply
                    }
                } else if session.lastMessagePreview == nil, let tPath = session.transcriptPath {
                    session.lastMessagePreview = TranscriptReader.lastAntigravityMessage(at: tPath)
                }

                if reason == "ERROR" || !errText.isEmpty {
                    session.status = .error
                    session.actionReason = errText.isEmpty ? "Stopped with error" : truncate(errText, maxLength: 90)
                } else if reason == "USER_CANCELED" {
                    session.status = .done
                    session.actionReason = "Canceled"
                    session.acknowledged = true
                } else if session.requestFeedbackPending {
                    session.status = .needsAction
                    session.actionReason = "Plan ready for review"
                    session.requestFeedbackPending = false
                } else if reason == "MAX_INVOCATIONS" || reason == "MAX_TOKEN_BUDGET_EXCEEDED" {
                    session.status = .needsAction
                    session.actionReason = "Reached turn limit — needs follow-up"
                } else {
                    session.status = .done
                    session.actionReason = nil
                }
            }

        default:
            break
        }

        try? SessionStorage.write(session, notify: true)
    }

    if hookEvent == "Stop" {
        print("{\"decision\":\"allow\"}")
    } else if hookEvent == "PreToolUse" {
        if let denyReason = preToolDeniedReason {
            let escaped = denyReason.replacingOccurrences(of: "\"", with: "\\\"")
            print("{\"allowTool\":false,\"denyReason\":\"\(escaped)\"}")
        } else {
            // Explicit allowTool:true is required by Antigravity IDE (v2.10.x) where omitted
            // bool defaults to false and denies tool calls; also valid legacy field in Antigravity 2.41+.
            print("{\"allowTool\":true}")
        }
    } else {
        print("{}")
    }
}

// MARK: - Claude Code Hook Handler

func handleClaudeHook() {
    let data = readStdinData()
    var claudeDenyReason: String?
    if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
        let event = (json["hook_event_name"] as? String) ?? ""
        let rawSessionId = "claude-" + ((json["session_id"] as? String) ?? "default")
        let workflowOverrideId = ProcessInfo.processInfo.environment["VINK_WORKFLOW_ID"]
        let sessionId = workflowOverrideId.map { "workflow-\($0)" } ?? rawSessionId
        let cwd = json["cwd"] as? String
        let transcriptPath = json["transcript_path"] as? String
        let ancestors = ancestorExecutablePaths()
        let hostBundle = detectHostingTerminalOrIDE(from: ancestors) ?? "com.anthropic.claudefordesktop"
        let now = Date()

        var session = SessionStorage.read(id: sessionId) ?? AgentSession(
            id: sessionId,
            agent: "claude",
            bundleId: hostBundle,
            status: .running,
            title: deriveTitle(workspacePaths: nil, cwd: cwd, fallback: "Claude Code"),
            workspacePath: cwd,
            transcriptPath: transcriptPath,
            startedAt: now,
            updatedAt: now
        )

        session.bundleId = hostBundle
        if let pane = currentTmuxPane() { session.tmuxPane = pane }
        if let tty = currentTTYPath() { session.ttyPath = tty }
        if let transcriptPath, !transcriptPath.isEmpty {
            session.transcriptPath = transcriptPath
        }
        if let cwd, !cwd.isEmpty {
            session.workspacePath = cwd
            session.title = deriveTitle(workspacePaths: nil, cwd: cwd, fallback: session.title)
        }
        session.updatedAt = now
        if let prompt = json["prompt"] as? String, !prompt.isEmpty {
            session.lastUserInput = truncate(prompt, maxLength: 110)
        }

        switch event {
        case "UserPromptSubmit", "SessionStart":
            session.status = .running
            session.actionReason = nil
            session.currentTool = nil
            session.currentToolDetail = nil
            session.lastMessagePreview = nil
            session.questionOptions = nil
            session.startedAt = now
            session.acknowledged = false

        case "PreToolUse":
            let toolName = (json["tool_name"] as? String) ?? ""
            let toolInput = json["tool_input"] as? [String: Any]
            if toolName == "AskUserQuestion" {
                session.status = .needsAction
                session.actionReason = "Asking a question"
                let details = extractQuestionDetails(from: toolInput)
                session.lastMessagePreview = details.question ?? "Waiting for your answer"
                session.questionOptions = details.options
            } else {
                session.status = .running
                session.actionReason = nil
                session.currentTool = toolName
                session.currentToolDetail = extractToolDetail(name: toolName, args: toolInput)
                session.acknowledged = false

                let approval = requestInlineApprovalIfNeeded(
                    session: &session,
                    toolName: toolName,
                    toolArgs: toolInput
                )
                if !approval.allowed {
                    claudeDenyReason = approval.denyReason ?? "Denied from Vink"
                }
                session.status = .running
            }
            session.acknowledged = false

        case "PostToolUse":
            session.status = .running
            session.actionReason = nil
            session.questionOptions = nil
            session.currentTool = nil
            session.currentToolDetail = nil

        case "Notification":
            let message = (json["message"] as? String) ?? "Needs your attention"
            let notifType = (json["notification_type"] as? String) ?? ""
            session.status = .needsAction
            session.actionReason = notifType == "permission_prompt" ? "Permission requested" : "Needs attention"
            session.lastMessagePreview = TranscriptReader.cleanPreview(message, maxLength: 220)
            session.acknowledged = false

        case "Stop", "SessionEnd":
            session.status = .done
            session.actionReason = nil
            session.currentTool = nil
            session.currentToolDetail = nil
            session.questionOptions = nil
            if let tPath = session.transcriptPath {
                session.lastMessagePreview = TranscriptReader.lastClaudeMessage(at: tPath)
            }
            session.acknowledged = false

        default:
            break
        }

        try? SessionStorage.write(session, notify: true)
    }
    if let reason = claudeDenyReason {
        let escaped = reason.replacingOccurrences(of: "\"", with: "\\\"")
        print("{\"hookSpecificOutput\":{\"hookEventName\":\"PreToolUse\",\"permissionDecision\":\"deny\",\"permissionDecisionReason\":\"\(escaped)\"}}")
    } else {
        print("{}")
    }
}

// MARK: - Cursor Hook Handler

func handleCursorHook() {
    let data = readStdinData()
    if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
        let event = (json["hook_event_name"] as? String) ?? ""
        let convId = "cursor-" + ((json["conversation_id"] as? String) ?? (json["generation_id"] as? String) ?? "default")
        let workspaces = json["workspace_roots"] as? [String]
        let cwd = workspaces?.first
        let now = Date()

        var session = SessionStorage.read(id: convId) ?? AgentSession(
            id: convId,
            agent: "cursor",
            bundleId: "com.todesktop.230313mzl4w4u92",
            status: .running,
            title: deriveTitle(workspacePaths: workspaces, cwd: cwd, fallback: "Cursor"),
            workspacePath: cwd,
            startedAt: now,
            updatedAt: now
        )

        session.updatedAt = now
        if let prompt = json["prompt"] as? String, !prompt.isEmpty {
            session.lastUserInput = truncate(prompt, maxLength: 110)
        }

        switch event {
        case "beforeSubmitPrompt":
            session.status = .running
            session.actionReason = nil
            session.currentTool = nil
            session.currentToolDetail = nil
            session.lastMessagePreview = nil
            session.startedAt = now
            session.acknowledged = false

        case "beforeShellExecution":
            session.status = .running
            session.currentTool = "run_command"
            if let cmd = json["command"] as? String {
                session.currentToolDetail = truncate(cmd, maxLength: 54)
            }
            session.acknowledged = false

        case "beforeMCPExecution":
            session.status = .running
            session.currentTool = (json["tool_name"] as? String) ?? "mcp_tool"
            session.acknowledged = false

        case "afterFileEdit":
            session.status = .running
            session.currentTool = "edit_file"
            if let path = json["file_path"] as? String {
                session.currentToolDetail = URL(fileURLWithPath: path).lastPathComponent
            }

        case "stop":
            let status = (json["status"] as? String) ?? "completed"
            session.currentTool = nil
            session.currentToolDetail = nil
            if status == "error" {
                session.status = .error
                session.actionReason = "Stopped with error"
            } else {
                session.status = .done
                session.actionReason = status == "aborted" ? "Canceled" : nil
            }
            session.acknowledged = (status == "aborted")

        default:
            break
        }

        try? SessionStorage.write(session, notify: true)
    }
    print("{\"continue\":true}")
}

// MARK: - Generic CLI Report

func handleManualReport(args: [String]) {
    func value(for flag: String) -> String? {
        guard let idx = args.firstIndex(of: flag), idx + 1 < args.count else { return nil }
        return args[idx + 1]
    }

    if let clearId = value(for: "--clear") {
        SessionStorage.delete(id: clearId, notify: true)
        return
    }

    let agent = value(for: "--agent") ?? "custom"
    let id = value(for: "--id") ?? "\(agent)-default"
    let statusStr = value(for: "--status") ?? "running"
    let status = AgentStatus(rawValue: statusStr) ?? .running
    let title = value(for: "--title") ?? agent.capitalized
    let detail = value(for: "--detail")
    let preview = value(for: "--preview")
    let workspace = value(for: "--workspace")
    let bundleId = value(for: "--bundle-id") ?? detectHostingTerminalOrIDE(from: ancestorExecutablePaths())
    let prompt = value(for: "--prompt")

    let now = Date()
    var session = SessionStorage.read(id: id) ?? AgentSession(
        id: id,
        agent: agent,
        bundleId: bundleId,
        status: status,
        title: title,
        workspacePath: workspace,
        startedAt: now,
        updatedAt: now
    )

    if session.status != .running && status == .running {
        session.startedAt = now
    }
    session.agent = agent
    if let bundleId { session.bundleId = bundleId }
    session.status = status
    session.title = title
    if let workspace, !workspace.isEmpty { session.workspacePath = workspace }
    if let prompt { session.lastUserInput = truncate(prompt, maxLength: 110) }
    if let preview { session.lastMessagePreview = TranscriptReader.cleanPreview(preview, maxLength: 260) }
    session.actionReason = (detail?.isEmpty == false) ? detail : nil
    session.currentTool = status == .running ? detail : nil
    session.currentToolDetail = nil
    session.updatedAt = now
    session.acknowledged = false

    try? SessionStorage.write(session, notify: true)
}

let arguments = CommandLine.arguments

// Allow internal Vink helper invocations (e.g. AI Workflow Assistant) to bypass HUD tracking silently.
if ProcessInfo.processInfo.environment["VINK_IGNORE_HOOK"] == "1" {
    if arguments.contains("--antigravity") {
        let data = readStdinData()
        if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let event = json["hookEventName"] as? String {
            if event == "Stop" { print("{\"decision\":\"allow\"}") }
            else if event == "PreToolUse" { print("{\"allowTool\":true}") }
            else { print("{}") }
        } else {
            print("{}")
        }
    } else if arguments.contains("--cursor") {
        print("{\"continue\":true}")
    } else {
        print("{}")
    }
    exit(0)
}

if arguments.contains("--antigravity") {
    handleAntigravityHook()
} else if arguments.contains("--claude") {
    handleClaudeHook()
} else if arguments.contains("--cursor") {
    handleCursorHook()
} else if arguments.contains("--report") || arguments.contains("--clear") {
    handleManualReport(args: arguments)
} else {
    fputs("Usage: vink-hook [--antigravity | --claude | --cursor | --report --agent NAME --id ID --status STATUS --title TITLE [--detail TEXT] [--preview TEXT]]\n", stderr)
}
