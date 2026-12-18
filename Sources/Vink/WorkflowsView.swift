import SwiftUI
import AppKit
import VinkCore

struct WorkflowsView: View {
    @ObservedObject var manager: WorkflowManager
    var onWorkflowStarted: () -> Void
    var onOpenEditor: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            // Clear action bar with prominent "+ New Workflow"
            HStack {
                Text("1-Click Actions & Schedules")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                Spacer()
                Button {
                    onOpenEditor()
                    manager.openNewWorkflowEditor()
                } label: {
                    Label("New Workflow", systemImage: "plus")
                        .font(.system(size: 11, weight: .semibold))
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
            }
            .padding(.horizontal, 14)
            .padding(.top, 10)
            .padding(.bottom, 8)

            if manager.workflows.isEmpty {
                emptyState
            } else {
                ScrollView(.vertical, showsIndicators: true) {
                    VStack(spacing: 2) {
                        ForEach(Array(manager.workflows.enumerated()), id: \.element.id) { idx, wf in
                            if idx > 0 {
                                Divider()
                                    .padding(.leading, 50)
                                    .opacity(0.4)
                            }
                            WorkflowRowView(
                                workflow: wf,
                                isRunning: manager.isRunning(wf.id),
                                hasOutput: manager.hasSavedOutput(for: wf.id),
                                onRun: { runner in
                                    manager.run(wf, overrideRunner: runner)
                                    onWorkflowStarted()
                                },
                                onStop: {
                                    manager.cancel(workflowId: wf.id)
                                },
                                onViewResult: {
                                    WorkflowResultWindowController.shared.showResult(for: wf) {
                                        manager.run(wf)
                                    }
                                },
                                onEdit: {
                                    onOpenEditor()
                                    manager.openEditWorkflowEditor(for: wf)
                                }
                            )
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.bottom, 10)
                }
                .frame(maxHeight: 380)
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Image(systemName: "bolt.circle")
                .font(.system(size: 30, weight: .light))
                .foregroundStyle(.secondary)

            Text("No workflows yet")
                .font(.system(size: 13.5, weight: .semibold))

            Text("Create reusable 1-click or scheduled tasks — like PR reviews, bug triage, or standup briefs — and choose which agent and folder to run them in.")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 22)

            VStack(spacing: 6) {
                Text("Or start from a template:")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.tertiary)

                HStack(spacing: 6) {
                    exampleChip(title: "PR Review", icon: "arrow.triangle.branch", kind: "pr")
                    exampleChip(title: "Bug Triage", icon: "ladybug", kind: "bugs")
                    exampleChip(title: "Morning Brief", icon: "sun.max", kind: "brief")
                }
            }
            .padding(.top, 2)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 28)
    }

    private func exampleChip(title: String, icon: String, kind: String) -> some View {
        Button {
            onOpenEditor()
            manager.openNewWorkflowEditor(draft: AgentWorkflow.exampleDraft(kind: kind))
        } label: {
            HStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 10))
                Text(title)
                    .font(.system(size: 10.5, weight: .medium))
            }
            .foregroundStyle(.primary.opacity(0.85))
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(Color.primary.opacity(0.07), in: Capsule())
        }
        .buttonStyle(.plain)
    }
}

private struct WorkflowRowView: View {
    let workflow: AgentWorkflow
    let isRunning: Bool
    let hasOutput: Bool
    let onRun: (WorkflowRunner?) -> Void
    let onStop: () -> Void
    let onViewResult: () -> Void
    let onEdit: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @State private var isHovering = false

    private var modeLabel: String {
        workflow.executionMode == .background ? "Background" : "Terminal"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .center, spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(AgentStatus.running.color.opacity(isRunning ? 0.24 : 0.14))
                        .frame(width: 28, height: 28)
                    Image(systemName: workflow.icon)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(AgentStatus.running.textColor(for: colorScheme))
                }

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 5) {
                        Text(workflow.name)
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(1)

                        if let sched = workflow.schedule.summaryLabel {
                            HStack(spacing: 2.5) {
                                Image(systemName: "clock")
                                    .font(.system(size: 8.5, weight: .semibold))
                                Text(sched)
                                    .font(.system(size: 9.5, weight: .medium))
                            }
                            .foregroundStyle(AgentStatus.needsAction.textColor(for: colorScheme))
                            .padding(.horizontal, 5.5)
                            .padding(.vertical, 1.5)
                            .background(AgentStatus.needsAction.color.opacity(0.14), in: Capsule())
                            .fixedSize()
                        }
                    }

                    HStack(spacing: 5) {
                        Text("\(workflow.runner.shortName) · \(modeLabel)")
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)

                        if !workflow.workspacePath.isEmpty {
                            Text("·")
                                .foregroundStyle(.tertiary)
                            Text(URL(fileURLWithPath: workflow.workspacePath).lastPathComponent)
                                .font(.system(size: 10.5))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                }

                Spacer(minLength: 4)

                HStack(spacing: 5) {
                    if !isRunning {
                        Button(action: onEdit) {
                            Image(systemName: "pencil")
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundStyle(.secondary)
                                .frame(width: 23, height: 23)
                                .background(Color.primary.opacity(0.07), in: Circle())
                        }
                        .buttonStyle(.plain)
                        .help("Edit workflow")
                    }

                    if isRunning {
                        Button(action: onStop) {
                            Image(systemName: "stop.fill")
                                .font(.system(size: 9.5, weight: .bold))
                                .foregroundStyle(AgentStatus.error.textColor(for: colorScheme))
                                .frame(width: 26, height: 24)
                                .background(AgentStatus.error.color.opacity(0.16), in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .help("Stop running workflow")
                    } else {
                        HStack(spacing: 1) {
                            Button {
                                onRun(nil)
                            } label: {
                                Image(systemName: "play.fill")
                                    .font(.system(size: 9.5, weight: .bold))
                                    .foregroundStyle(.white)
                                    .frame(width: 24, height: 23)
                                    .background(AgentStatus.running.color, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                            }
                            .buttonStyle(.plain)
                            .help("Run with \(workflow.runner.displayName) (\(modeLabel))")

                            Menu {
                                ForEach(WorkflowRunner.allCases) { runner in
                                    Button {
                                        onRun(runner)
                                    } label: {
                                        Label(
                                            WorkflowManager.isRunnerAvailable(runner)
                                                ? "Run with \(runner.displayName)"
                                                : "\(runner.displayName) (not found)",
                                            systemImage: runner == workflow.runner ? "checkmark" : "play"
                                        )
                                    }
                                    .disabled(!WorkflowManager.isRunnerAvailable(runner))
                                }
                            } label: {
                                Image(systemName: "chevron.down")
                                    .font(.system(size: 8, weight: .bold))
                                    .foregroundStyle(.secondary)
                                    .frame(width: 15, height: 23)
                            }
                            .menuStyle(.borderlessButton)
                            .menuIndicator(.hidden)
                            .frame(width: 15)
                            .help("Run with a different agent")
                        }
                    }
                }
            }

            HStack(alignment: .center, spacing: 8) {
                Text(workflow.prompt)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)

                Spacer(minLength: 4)

                if hasOutput && !isRunning {
                    Button(action: onViewResult) {
                        Text("Last result")
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(AgentStatus.running.textColor(for: colorScheme))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.leading, 38)

            if isRunning {
                BreathingShimmerBar(color: AgentStatus.running.textColor(for: colorScheme))
                    .padding(.leading, 38)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(isHovering ? Color.primary.opacity(0.055) : Color.clear)
        )
        .onHover { hovering in
            withAnimation(.easeInOut(duration: 0.12)) {
                isHovering = hovering
            }
        }
    }
}
