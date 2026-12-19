import SwiftUI
import AppKit
import VinkCore

@MainActor
final class WorkflowEditorWindowController {
    static let shared = WorkflowEditorWindowController()

    private var window: NSWindow?

    private init() {}

    func open(
        workflow: AgentWorkflow,
        isNew: Bool,
        recentFolders: [String],
        onSave: @escaping (AgentWorkflow) -> Void,
        onDelete: (() -> Void)? = nil
    ) {
        let win = ensureWindow(title: isNew ? "New Workflow" : "Edit Workflow")

        let editorView = WorkflowEditorWindowView(
            initial: workflow,
            isNew: isNew,
            recentFolders: recentFolders,
            hostWindow: win,
            onSave: { saved in
                onSave(saved)
                win.close()
            },
            onDelete: onDelete.map { del in
                {
                    del()
                    win.close()
                }
            },
            onCancel: {
                win.close()
            }
        )

        win.contentViewController = NSHostingController(rootView: editorView)
        win.title = isNew ? "New Workflow" : "Edit Workflow"
        win.makeKeyAndOrderFront(nil)
        NSApplication.shared.activate(ignoringOtherApps: true)
    }

    private func ensureWindow(title: String) -> NSWindow {
        if let existing = window {
            return existing
        }
        let win = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 560, height: 690),
            styleMask: [.titled, .closable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        win.title = title
        win.titlebarAppearsTransparent = true
        win.isMovableByWindowBackground = true
        win.isReleasedWhenClosed = false
        win.minSize = NSSize(width: 490, height: 560)
        win.center()
        self.window = win
        return win
    }
}

private struct WorkflowEditorWindowView: View {
    @State private var draft: AgentWorkflow
    let isNew: Bool
    let recentFolders: [String]
    weak var hostWindow: NSWindow?
    let onSave: (AgentWorkflow) -> Void
    let onDelete: (() -> Void)?
    let onCancel: () -> Void

    @State private var aiGoalInput: String = ""
    @State private var isGeneratingAI = false
    @State private var isImprovingPrompt = false
    @State private var aiError: String?
    @State private var aiSuccessNote: String?

    @Environment(\.colorScheme) private var colorScheme

    init(
        initial: AgentWorkflow,
        isNew: Bool,
        recentFolders: [String],
        hostWindow: NSWindow?,
        onSave: @escaping (AgentWorkflow) -> Void,
        onDelete: (() -> Void)?,
        onCancel: @escaping () -> Void
    ) {
        self._draft = State(initialValue: initial)
        self.isNew = isNew
        self.recentFolders = recentFolders
        self.hostWindow = hostWindow
        self.onSave = onSave
        self.onDelete = onDelete
        self.onCancel = onCancel
    }

    private var cronValidationResult: Result<CronExpression, Error>? {
        guard let expr = draft.schedule.effectiveCronExpression else { return nil }
        do {
            return .success(try CronExpression(expr))
        } catch {
            return .failure(error)
        }
    }

    private var isCronValid: Bool {
        if draft.schedule.kind != .cron || !draft.schedule.enabled { return true }
        if case .success = cronValidationResult { return true }
        return false
    }

    private var canSave: Bool {
        !draft.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !draft.prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && isCronValid
    }

    private var executionPreviewLine: String {
        let folderDisplay = draft.workspacePath.isEmpty
            ? "~"
            : draft.workspacePath.replacingOccurrences(of: FileManager.default.homeDirectoryForCurrentUser.path, with: "~")
        let cli = draft.runner.cliExecutableName
        switch draft.executionMode {
        case .background:
            let flag = draft.runner == .codex ? "exec" : (draft.runner == .antigravity ? "--print" : "-p")
            return "Runs `\(cli) \(flag)` in background inside \(folderDisplay)"
        case .interactiveTerminal:
            let flag = draft.runner == .antigravity ? "-i" : ""
            let cmd = flag.isEmpty ? cli : "\(cli) \(flag)"
            return "Opens Terminal and runs `\(cmd)` inside \(folderDisplay)"
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            // Window Header
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(AgentStatus.running.color.opacity(0.16))
                        .frame(width: 34, height: 34)
                    Image(systemName: draft.icon)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(AgentStatus.running.textColor(for: colorScheme))
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text(isNew ? "New Workflow" : "Edit Workflow")
                        .font(.system(size: 15, weight: .semibold))
                    Text("Trigger a reusable agent task in one click or on a cron schedule.")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                }

                Spacer()
            }
            .padding(.horizontal, 20)
            .padding(.top, 36)
            .padding(.bottom, 14)

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    // 0. AI Workflow Assistant (uses local CLI, zero API keys)
                    aiAssistantBox

                    // 1. Name & Icon
                    fieldSection(title: "Name & Icon") {
                        TextField("e.g. Review Active PRs", text: $draft.name)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 13))

                        HStack(spacing: 7) {
                            ForEach(AgentWorkflow.availableIcons, id: \.self) { symbol in
                                Button {
                                    draft.icon = symbol
                                } label: {
                                    Image(systemName: symbol)
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundStyle(draft.icon == symbol ? .white : .secondary)
                                        .frame(width: 32, height: 28)
                                        .background(
                                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                                .fill(draft.icon == symbol ? AgentStatus.running.color : Color.primary.opacity(0.06))
                                        )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }

                    // 2. Prompt (with AI Improve button)
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("Prompt")
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundStyle(.secondary)
                                .textCase(.uppercase)
                            Spacer()
                            Button {
                                runImprovePrompt()
                            } label: {
                                HStack(spacing: 4) {
                                    if isImprovingPrompt {
                                        ProgressView()
                                            .controlSize(.mini)
                                            .scaleEffect(0.75)
                                    } else {
                                        Image(systemName: "sparkles")
                                            .font(.system(size: 10, weight: .semibold))
                                    }
                                    Text(isImprovingPrompt ? "Improving…" : "Improve with AI")
                                        .font(.system(size: 10.5, weight: .medium))
                                }
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.mini)
                            .disabled(
                                isImprovingPrompt || isGeneratingAI ||
                                draft.prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                            )
                        }

                        TextEditor(text: $draft.prompt)
                            .font(.system(size: 12.5))
                            .frame(minHeight: 102, maxHeight: 145)
                            .padding(6)
                            .background(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .fill(Color.primary.opacity(0.04))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                                            .strokeBorder(Color.primary.opacity(0.11), lineWidth: 1)
                                    )
                            )
                    }

                    // 3. Project Folder
                    fieldSection(title: "Project Folder") {
                        HStack(spacing: 8) {
                            TextField("Default: Home directory (~)", text: $draft.workspacePath)
                                .textFieldStyle(.roundedBorder)
                                .font(.system(size: 12))

                            Button("Choose Folder…") {
                                chooseFolder()
                            }
                            .buttonStyle(.bordered)
                        }

                        if !recentFolders.isEmpty {
                            VStack(alignment: .leading, spacing: 5) {
                                Text("Recent workspaces:")
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(.secondary)

                                HStack(spacing: 6) {
                                    ForEach(recentFolders.prefix(4), id: \.self) { path in
                                        let name = URL(fileURLWithPath: path).lastPathComponent
                                        let selected = (draft.workspacePath == path)
                                        Button {
                                            draft.workspacePath = path
                                        } label: {
                                            HStack(spacing: 4) {
                                                Image(systemName: "folder")
                                                    .font(.system(size: 9.5))
                                                Text(name)
                                                    .font(.system(size: 11, weight: .medium))
                                                    .lineLimit(1)
                                            }
                                            .foregroundStyle(selected ? .white : .primary)
                                            .padding(.horizontal, 8)
                                            .padding(.vertical, 4)
                                            .background(
                                                Capsule().fill(selected ? AgentStatus.running.color : Color.primary.opacity(0.07))
                                            )
                                        }
                                        .buttonStyle(.plain)
                                        .help(path)
                                    }
                                }
                            }
                        }
                    }

                    // 4. Agent & Execution Mode
                    fieldSection(title: "Agent & Execution") {
                        HStack {
                            Text("Agent")
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                            Spacer()
                            Picker("", selection: $draft.runner) {
                                ForEach(WorkflowRunner.allCases) { runner in
                                    Text(
                                        WorkflowManager.isRunnerAvailable(runner)
                                            ? runner.displayName
                                            : "\(runner.displayName) (not installed)"
                                    ).tag(runner)
                                }
                            }
                            .labelsHidden()
                            .pickerStyle(.menu)
                            .frame(width: 220)
                        }

                        HStack {
                            Text("Run in")
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                            Spacer()
                            Picker("", selection: $draft.executionMode) {
                                ForEach(WorkflowExecutionMode.allCases) { mode in
                                    Text(mode.displayName).tag(mode)
                                }
                            }
                            .labelsHidden()
                            .pickerStyle(.segmented)
                            .frame(width: 265)
                        }

                        VStack(alignment: .leading, spacing: 4) {
                            Text(draft.executionMode.description)
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)

                            Text(executionPreviewLine)
                                .font(.system(size: 10.5, design: .monospaced))
                                .foregroundStyle(AgentStatus.running.textColor(for: colorScheme))
                        }
                        .padding(9)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(Color.primary.opacity(0.04))
                        )
                    }

                    // 5. Schedule & Vercel-style Cron Builder
                    scheduleSection
                }
                .padding(20)
            }

            Divider()

            // Footer buttons
            HStack {
                if let onDelete {
                    Button("Delete", role: .destructive, action: onDelete)
                        .buttonStyle(.bordered)
                }

                Spacer()

                Button("Cancel", action: onCancel)
                    .buttonStyle(.bordered)
                    .keyboardShortcut(.cancelAction)

                Button("Save Workflow") {
                    var cleaned = draft
                    cleaned.name = cleaned.name.trimmingCharacters(in: .whitespacesAndNewlines)
                    cleaned.prompt = cleaned.prompt.trimmingCharacters(in: .whitespacesAndNewlines)
                    cleaned.workspacePath = cleaned.workspacePath.trimmingCharacters(in: .whitespacesAndNewlines)
                    cleaned.schedule.cronExpression = cleaned.schedule.cronExpression.trimmingCharacters(in: .whitespacesAndNewlines)
                    onSave(cleaned)
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(!canSave)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
        }
        .background(VisualEffectBackground(material: .windowBackground, blendingMode: .behindWindow, state: .active))
    }

    // MARK: - AI Assistant Card

    private var aiAssistantBox: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "sparkles")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(AgentStatus.running.textColor(for: colorScheme))
                Text("AI Workflow Assistant")
                    .font(.system(size: 11.5, weight: .semibold))
                Spacer()
                Text("Uses your local \(draft.runner.cliExecutableName) CLI")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
            }

            HStack(spacing: 8) {
                TextField("e.g. Check active PRs every hour Mon–Fri 08–16 and flag missing tests", text: $aiGoalInput)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 12))
                    .onSubmit {
                        if !aiGoalInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !isGeneratingAI {
                            runGenerateWorkflow()
                        }
                    }

                Button {
                    runGenerateWorkflow()
                } label: {
                    HStack(spacing: 5) {
                        if isGeneratingAI {
                            ProgressView()
                                .controlSize(.mini)
                                .scaleEffect(0.75)
                        }
                        Text(isGeneratingAI ? "Drafting…" : "Generate")
                            .font(.system(size: 11.5, weight: .semibold))
                    }
                    .frame(minWidth: 74)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .disabled(
                    isGeneratingAI || isImprovingPrompt ||
                    aiGoalInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                )
            }

            if let aiError {
                Text(aiError)
                    .font(.system(size: 10.5))
                    .foregroundStyle(AgentStatus.error.textColor(for: colorScheme))
            } else if let aiSuccessNote {
                Text(aiSuccessNote)
                    .font(.system(size: 10.5))
                    .foregroundStyle(AgentStatus.done.textColor(for: colorScheme))
            }
        }
        .padding(11)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(AgentStatus.running.color.opacity(colorScheme == .dark ? 0.11 : 0.07))
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(AgentStatus.running.color.opacity(0.24), lineWidth: 1)
                )
        )
    }

    // MARK: - Schedule & Cron Section

    private var scheduleSection: some View {
        fieldSection(title: "Schedule & Cron (Optional)") {
            HStack {
                Text("Repeat")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                Spacer()
                Picker("", selection: $draft.schedule.kind) {
                    ForEach(ScheduleKind.allCases) { kind in
                        Text(kind.displayName).tag(kind)
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .frame(width: 220)
                .onChange(of: draft.schedule.kind) { _, newKind in
                    draft.schedule.enabled = (newKind != .manual)
                }
            }

            if draft.schedule.kind != .manual {
                Toggle("Schedule active", isOn: $draft.schedule.enabled)
                    .toggleStyle(.switch)
                    .controlSize(.small)

                if draft.schedule.kind == .daily || draft.schedule.kind == .weekdays {
                    HStack(spacing: 8) {
                        Text("Time")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Picker("", selection: $draft.schedule.hour) {
                            ForEach(0..<24, id: \.self) { h in
                                Text(String(format: "%02d", h)).tag(h)
                            }
                        }
                        .labelsHidden()
                        .frame(width: 64)

                        Text(":")
                            .foregroundStyle(.secondary)

                        Picker("", selection: $draft.schedule.minute) {
                            ForEach([0, 15, 30, 45], id: \.self) { m in
                                Text(String(format: "%02d", m)).tag(m)
                            }
                        }
                        .labelsHidden()
                        .frame(width: 64)
                    }
                } else if draft.schedule.kind == .interval {
                    Stepper(
                        "Every \(draft.schedule.intervalHours) hour\(draft.schedule.intervalHours == 1 ? "" : "s")",
                        value: $draft.schedule.intervalHours,
                        in: 1...24
                    )
                    .font(.system(size: 12))
                } else if draft.schedule.kind == .cron {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 8) {
                            TextField("0 8-16 * * 1-5", text: $draft.schedule.cronExpression)
                                .textFieldStyle(.roundedBorder)
                                .font(.system(size: 12.5, weight: .medium, design: .monospaced))
                        }

                        Text("5-field cron (Vercel / Unix):  min  hour  day  month  weekday (0=Sun, 1=Mon…5=Fri)")
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)

                        // 1-click Vercel-style cron presets
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 6) {
                                ForEach(CronExpression.presets, id: \.cron) { preset in
                                    let selected = draft.schedule.cronExpression.trimmingCharacters(in: .whitespaces) == preset.cron
                                    Button {
                                        draft.schedule.cronExpression = preset.cron
                                    } label: {
                                        Text(preset.label)
                                            .font(.system(size: 10.5, weight: .medium))
                                            .foregroundStyle(selected ? .white : .primary)
                                            .padding(.horizontal, 8)
                                            .padding(.vertical, 4)
                                            .background(
                                                Capsule().fill(selected ? AgentStatus.running.color : Color.primary.opacity(0.07))
                                            )
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                }

                // Live cron validation & upcoming run times preview
                if let validation = cronValidationResult {
                    switch validation {
                    case .success(let parsed):
                        let upcoming = parsed.nextRunDates(after: Date(), count: 3)
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 5) {
                                Image(systemName: "checkmark.circle.fill")
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(AgentStatus.done.textColor(for: colorScheme))
                                Text("\(parsed.humanSummary)  (\(parsed.raw))")
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(.primary.opacity(0.88))
                            }
                            if !upcoming.isEmpty {
                                Text("Next runs: " + upcoming.map(formatShortDate).joined(separator: "  ·  "))
                                    .font(.system(size: 10.5, design: .monospaced))
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .padding(9)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(Color.primary.opacity(0.04))
                        )

                    case .failure(let error):
                        HStack(spacing: 6) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .font(.system(size: 11))
                            Text(error.localizedDescription)
                                .font(.system(size: 11))
                        }
                        .foregroundStyle(AgentStatus.error.textColor(for: colorScheme))
                        .padding(9)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(AgentStatus.error.color.opacity(0.10))
                        )
                    }
                }
            }
        }
    }

    // MARK: - Actions

    private func runGenerateWorkflow() {
        let goal = aiGoalInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !goal.isEmpty else { return }
        aiError = nil
        aiSuccessNote = nil
        isGeneratingAI = true

        let runner = draft.runner
        let workspace = draft.workspacePath

        Task {
            do {
                let result = try await WorkflowAIAssistant.generate(
                    goal: goal,
                    preferredRunner: runner,
                    workspacePath: workspace
                )
                await MainActor.run {
                    if let name = result.name, !name.isEmpty {
                        draft.name = name
                    }
                    if let icon = result.icon {
                        draft.icon = icon
                    }
                    if !result.prompt.isEmpty {
                        draft.prompt = result.prompt
                    }
                    if let cron = result.cronExpression, !cron.isEmpty {
                        draft.schedule.kind = .cron
                        draft.schedule.enabled = true
                        draft.schedule.cronExpression = cron
                    }
                    isGeneratingAI = false
                    aiSuccessNote = result.cronExpression != nil
                        ? "Drafted workflow + cron schedule (\(result.cronExpression!)). Review and click Save."
                        : "Drafted workflow! Review the prompt and click Save."
                }
            } catch {
                await MainActor.run {
                    isGeneratingAI = false
                    aiError = error.localizedDescription
                }
            }
        }
    }

    private func runImprovePrompt() {
        let existing = draft.prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !existing.isEmpty else { return }
        aiError = nil
        aiSuccessNote = nil
        isImprovingPrompt = true

        let name = draft.name
        let runner = draft.runner

        Task {
            do {
                let improved = try await WorkflowAIAssistant.improvePrompt(
                    existingPrompt: existing,
                    workflowName: name,
                    preferredRunner: runner
                )
                await MainActor.run {
                    draft.prompt = improved
                    isImprovingPrompt = false
                    aiSuccessNote = "Prompt sharpened! Review and click Save."
                }
            } catch {
                await MainActor.run {
                    isImprovingPrompt = false
                    aiError = error.localizedDescription
                }
            }
        }
    }

    private func fieldSection<Content: View>(title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(.secondary)
                .textCase(.uppercase)
            content()
        }
    }

    private func formatShortDate(_ date: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "EEE HH:mm"
        return f.string(from: date)
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = true
        panel.prompt = "Select Project Folder"
        if !draft.workspacePath.isEmpty, FileManager.default.fileExists(atPath: draft.workspacePath) {
            panel.directoryURL = URL(fileURLWithPath: draft.workspacePath)
        } else {
            panel.directoryURL = FileManager.default.homeDirectoryForCurrentUser
        }

        if let win = hostWindow {
            panel.beginSheetModal(for: win) { response in
                if response == .OK, let url = panel.url {
                    draft.workspacePath = url.path
                }
            }
        } else if panel.runModal() == .OK, let url = panel.url {
            draft.workspacePath = url.path
        }
    }
}
