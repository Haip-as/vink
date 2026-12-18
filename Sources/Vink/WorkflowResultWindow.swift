import SwiftUI
import AppKit
import VinkCore

@MainActor
final class WorkflowResultWindowController {
    static let shared = WorkflowResultWindowController()

    private var window: NSWindow?

    private init() {}

    func showResult(for workflow: AgentWorkflow, onRunAgain: @escaping () -> Void) {
        let output = WorkflowStorage.loadOutput(for: workflow.id) ?? "No output saved yet."

        let view = WorkflowResultView(
            workflow: workflow,
            output: output,
            onRunAgain: {
                onRunAgain()
                self.window?.close()
            },
            onClose: {
                self.window?.close()
            }
        )

        let hosting = NSHostingController(rootView: view)

        if let existing = window {
            existing.contentViewController = hosting
            existing.title = workflow.name
            existing.makeKeyAndOrderFront(nil)
            NSApplication.shared.activate(ignoringOtherApps: true)
            return
        }

        let win = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 560, height: 520),
            styleMask: [.titled, .closable, .resizable, .miniaturizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        win.title = workflow.name
        win.titlebarAppearsTransparent = true
        win.isMovableByWindowBackground = true
        win.contentViewController = hosting
        win.center()
        win.isReleasedWhenClosed = false
        win.makeKeyAndOrderFront(nil)
        NSApplication.shared.activate(ignoringOtherApps: true)

        self.window = win
    }
}

private struct WorkflowResultView: View {
    let workflow: AgentWorkflow
    let output: String
    let onRunAgain: () -> Void
    let onClose: () -> Void

    @State private var copied = false

    private var renderedMarkdown: AttributedString {
        if let parsed = try? AttributedString(
            markdown: output,
            options: AttributedString.MarkdownParsingOptions(
                interpretedSyntax: .inlineOnlyPreservingWhitespace
            )
        ) {
            return parsed
        }
        return AttributedString(output)
    }

    var body: some View {
        VStack(spacing: 0) {
            // Header
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(AgentStatus.running.color.opacity(0.16))
                        .frame(width: 34, height: 34)
                    Image(systemName: workflow.icon)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(AgentStatus.running.color)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text(workflow.name)
                        .font(.system(size: 14, weight: .semibold))

                    HStack(spacing: 6) {
                        Text(workflow.runner.displayName)
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                        if !workflow.workspacePath.isEmpty {
                            Text("·")
                                .foregroundStyle(.tertiary)
                            Text(URL(fileURLWithPath: workflow.workspacePath).lastPathComponent)
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                        }
                        if let lastRun = workflow.lastRunAt {
                            Text("·")
                                .foregroundStyle(.tertiary)
                            Text(TimeFormatting.relative(from: lastRun, to: Date()))
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                        }
                    }
                }

                Spacer()

                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(output, forType: .string)
                    copied = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                        copied = false
                    }
                } label: {
                    Label(copied ? "Copied" : "Copy", systemImage: copied ? "checkmark" : "doc.on.doc")
                        .font(.system(size: 11.5))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Button(action: onRunAgain) {
                    Label("Run Again", systemImage: "play.fill")
                        .font(.system(size: 11.5))
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
            }
            .padding(.horizontal, 18)
            .padding(.top, 36)
            .padding(.bottom, 14)

            Divider()

            ScrollView {
                Text(renderedMarkdown)
                    .font(.system(size: 12.5))
                    .lineSpacing(4)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(18)
            }
        }
        .frame(minWidth: 460, minHeight: 360)
        .background(VisualEffectBackground(material: .windowBackground, blendingMode: .behindWindow, state: .active))
    }
}
