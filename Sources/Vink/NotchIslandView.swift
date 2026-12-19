import SwiftUI
import VinkCore

struct NotchMetrics: Equatable {
    let hasPhysicalNotch: Bool
    let notchWidth: CGFloat
    let notchHeight: CGFloat

    static let externalDefault = NotchMetrics(hasPhysicalNotch: false, notchWidth: 0, notchHeight: 0)
}

@MainActor
final class NotchIslandState: ObservableObject {
    @Published var metrics: NotchMetrics = .externalDefault
    @Published var isExpanded: Bool = false
    @Published var isPinned: Bool = false
}

struct NotchIslandView: View {
    @ObservedObject var monitor: SessionMonitor
    @ObservedObject var workflowManager = WorkflowManager.shared
    @ObservedObject var preferences: AppPreferences
    @ObservedObject var state: NotchIslandState
    let onTogglePin: () -> Void
    let onExpand: () -> Void
    let onCollapse: () -> Void
    let onOpenWorkflows: () -> Void
    let onOpenSettings: () -> Void
    let onContentHeightChange: (CGFloat) -> Void

    static let expandedWidth: CGFloat = 468
    static let maxPanelWidth: CGFloat = 500
    static let maxPanelHeight: CGFloat = 520

    private var metrics: NotchMetrics { state.metrics }
    private var isExpanded: Bool { state.isExpanded }
    private var isPinned: Bool { state.isPinned }

    private var activeHudSessions: [AgentSession] {
        monitor.sessions.filter { $0.status == .running || !$0.acknowledged }
    }

    private var buddyMood: BuddyMood {
        BuddyMood(aggregateState: monitor.aggregateState)
    }

    private var accentColor: Color {
        switch monitor.aggregateState {
        case .needsAction: return AgentStatus.needsAction.color
        case .error: return AgentStatus.error.color
        case .running: return AgentStatus.running.color
        case .unreadDone: return AgentStatus.done.color
        case .idle: return .white.opacity(0.35)
        }
    }

    private var collapsedWidth: CGFloat {
        if metrics.hasPhysicalNotch {
            return metrics.notchWidth + 184
        } else {
            return 258
        }
    }

    private var collapsedHeight: CGFloat {
        metrics.hasPhysicalNotch ? max(metrics.notchHeight, 32) : 34
    }

    private var topEarRadius: CGFloat {
        isExpanded ? 16 : 9
    }

    private var bottomCornerRadius: CGFloat {
        isExpanded ? 24 : 13
    }

    var body: some View {
        VStack(spacing: 0) {
            ZStack(alignment: .top) {
                if isExpanded {
                    expandedContent
                        .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .top)))
                } else {
                    collapsedContent
                        .transition(.opacity)
                }
            }
            .frame(width: isExpanded ? Self.expandedWidth : collapsedWidth)
            .background(
                GeometryReader { geo in
                    Color.clear
                        .onAppear { onContentHeightChange(geo.size.height) }
                        .onChange(of: geo.size.height) { _, newHeight in
                            onContentHeightChange(newHeight)
                        }
                }
            )
            .background(
                NotchIslandShape(
                    topCornerRadius: topEarRadius,
                    bottomCornerRadius: bottomCornerRadius
                )
                .fill(Color.black)
                .overlay(
                    NotchIslandShape(
                        topCornerRadius: topEarRadius,
                        bottomCornerRadius: bottomCornerRadius
                    )
                    .stroke(
                        Color.white.opacity(isExpanded ? 0.14 : 0.08),
                        lineWidth: 0.75
                    )
                )
            )
            .clipShape(
                NotchIslandShape(
                    topCornerRadius: topEarRadius,
                    bottomCornerRadius: bottomCornerRadius
                )
            )
            .shadow(
                color: Color.black.opacity(isExpanded ? 0.28 : 0.18),
                radius: isExpanded ? 5 : 2.5,
                x: 0,
                y: isExpanded ? 2 : 1
            )
            .shadow(
                color: Color.black.opacity(isExpanded ? 0.22 : 0.12),
                radius: isExpanded ? 22 : 9,
                x: 0,
                y: isExpanded ? 10 : 3
            )
            .animation(.spring(response: 0.34, dampingFraction: 0.80), value: isExpanded)
            .animation(.spring(response: 0.28, dampingFraction: 0.82), value: activeHudSessions.count)

            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    // MARK: - Collapsed Notch Wings with Cute PulseBuddy

    @ViewBuilder
    private var collapsedContent: some View {
        if metrics.hasPhysicalNotch {
            HStack(spacing: 0) {
                HStack(spacing: 5) {
                    PulseBuddyView(mood: buddyMood, size: 19, onDarkSurface: true)

                    if activeHudSessions.count > 1 {
                        HStack(spacing: 3) {
                            ForEach(Array(activeHudSessions.dropFirst().prefix(3))) { s in
                                Circle()
                                    .fill(s.status.color)
                                    .frame(width: 5.5, height: 5.5)
                            }
                        }
                    }
                }
                .padding(.leading, 16)
                .frame(maxWidth: .infinity, alignment: .leading)

                Color.clear
                    .frame(width: metrics.notchWidth)

                HStack(spacing: 5) {
                    collapsedRightMetric
                }
                .padding(.trailing, 18)
                .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .frame(height: collapsedHeight)
            .contentShape(Rectangle())
            .onTapGesture { onExpand() }
        } else {
            HStack(spacing: 8) {
                PulseBuddyView(mood: buddyMood, size: 19, onDarkSurface: true)

                Text(externalCollapsedLabel)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.94))
                    .lineLimit(1)

                Spacer(minLength: 6)

                if activeHudSessions.count >= 2 {
                    HStack(spacing: 3.5) {
                        ForEach(Array(activeHudSessions.dropFirst().prefix(3))) { s in
                            Circle()
                                .fill(s.status.color)
                                .frame(width: 6, height: 6)
                        }
                    }
                }

                collapsedRightMetric
            }
            .padding(.horizontal, 16)
            .frame(height: collapsedHeight)
            .contentShape(Rectangle())
            .onTapGesture { onExpand() }
        }
    }

    @ViewBuilder
    private var collapsedRightMetric: some View {
        switch monitor.aggregateState {
        case .needsAction(let count):
            Text(count > 1 ? "\(count) waiting" : "Action")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(AgentStatus.needsAction.textColor(for: .dark))

        case .error(let count):
            Text(count > 1 ? "\(count) Err" : "Error")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(AgentStatus.error.textColor(for: .dark))

        case .running(let count):
            if count > 1 {
                Text("\(count) live")
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .foregroundStyle(AgentStatus.running.textColor(for: .dark))
            } else if let primary = monitor.primarySession {
                Text(TimeFormatting.elapsed(from: primary.startedAt, to: monitor.now))
                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.84))
            } else {
                Text("Live")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(AgentStatus.running.textColor(for: .dark))
            }

        case .unreadDone(let count):
            Text(count > 1 ? "\(count) done" : "Done")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(AgentStatus.done.textColor(for: .dark))

        case .idle:
            Text("Idle")
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(.white.opacity(0.45))
        }
    }

    private var externalCollapsedLabel: String {
        switch monitor.aggregateState {
        case .needsAction(let count):
            if count > 1 { return "\(count) need input" }
            return monitor.primarySession?.title ?? "Needs input"
        case .error:
            return monitor.primarySession?.title ?? "Stopped"
        case .running(let count):
            if count > 1 { return "\(count) agents working" }
            return monitor.primarySession?.title ?? "Working…"
        case .unreadDone(let count):
            if count > 1 { return "\(count) finished" }
            return monitor.primarySession?.title ?? "All done"
        case .idle:
            return "Vink"
        }
    }

    // MARK: - Expanded Dynamic Island

    private var expandedContent: some View {
        VStack(spacing: 0) {
            if metrics.hasPhysicalNotch {
                HStack {
                    HStack(spacing: 7) {
                        PulseBuddyView(mood: buddyMood, size: 20, onDarkSurface: true)
                        Text("Vink")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.9))
                    }
                    .padding(.leading, 22)

                    Spacer()

                    expandedHeaderButtons
                        .padding(.trailing, 24)
                }
                .frame(height: max(metrics.notchHeight, 34))
            } else {
                HStack {
                    HStack(spacing: 7) {
                        PulseBuddyView(mood: buddyMood, size: 20, onDarkSurface: true)
                        Text("Vink")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.92))
                    }
                    Spacer()
                    expandedHeaderButtons
                }
                .padding(.horizontal, 24)
                .padding(.top, 10)
                .padding(.bottom, 4)
            }

            if !activeHudSessions.isEmpty {
                HStack(spacing: 8) {
                    Text(expandedStatusSummary)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.white.opacity(0.62))
                    Spacer()
                    if monitor.unreadDoneCount > 0 {
                        Button {
                            monitor.acknowledgeAllCompleted()
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "checkmark")
                                    .font(.system(size: 9, weight: .bold))
                                Text("Mark read")
                                    .font(.system(size: 10.5, weight: .medium))
                            }
                            .foregroundStyle(.white.opacity(0.88))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(.white.opacity(0.12), in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .help("Clear finished items from Island")
                    }
                }
                .padding(.horizontal, 24)
                .padding(.top, 4)
                .padding(.bottom, 8)
            }

            if activeHudSessions.isEmpty {
                VStack(spacing: 8) {
                    PulseBuddyView(mood: .sleeping, size: 30, onDarkSurface: true)
                    Text("All quiet")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.9))
                    Text("Your agents are resting.")
                        .font(.system(size: 11))
                        .foregroundStyle(.white.opacity(0.5))
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 16)
                .padding(.horizontal, 24)
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 2) {
                        ForEach(Array(activeHudSessions.prefix(6).enumerated()), id: \.element.id) { idx, session in
                            if idx > 0 {
                                Divider()
                                    .overlay(Color.white.opacity(0.08))
                                    .padding(.leading, 56)
                                    .padding(.trailing, 12)
                            }
                            IslandSessionRow(
                                session: session,
                                now: monitor.now,
                                onSelect: {
                                    monitor.focusApp(for: session)
                                    if !isPinned { onCollapse() }
                                },
                                onAcknowledge: { monitor.acknowledge(session) },
                                onDismiss: { monitor.dismiss(session) }
                            )
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 14)
                }
                .frame(maxHeight: 350)
            }
        }
    }

    private var expandedStatusSummary: String {
        var parts: [String] = []
        if monitor.needsActionCount > 0 { parts.append("\(monitor.needsActionCount) waiting") }
        if monitor.errorCount > 0 { parts.append("\(monitor.errorCount) error") }
        if monitor.runningCount > 0 { parts.append("\(monitor.runningCount) working") }
        if monitor.unreadDoneCount > 0 { parts.append("\(monitor.unreadDoneCount) done") }
        return parts.isEmpty ? "All caught up" : parts.joined(separator: " · ")
    }

    private var expandedHeaderButtons: some View {
        HStack(spacing: 6) {
            Menu {
                if !workflowManager.workflows.isEmpty {
                    ForEach(workflowManager.workflows) { wf in
                        Button {
                            workflowManager.run(wf)
                        } label: {
                            Label(wf.name, systemImage: wf.icon)
                        }
                        .disabled(workflowManager.isRunning(wf.id))
                    }
                    Divider()
                }

                Button {
                    onCollapse()
                    workflowManager.openNewWorkflowEditor()
                } label: {
                    Label("New Workflow…", systemImage: "plus")
                }

                Button(action: onOpenWorkflows) {
                    Label("Manage Workflows…", systemImage: "slider.horizontal.3")
                }
            } label: {
                Image(systemName: "bolt.fill")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.75))
                    .frame(width: 22, height: 22)
                    .background(.white.opacity(0.08), in: Circle())
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .frame(width: 22, height: 22)
            .help("Workflows (run or create)")

            Button(action: onTogglePin) {
                HStack(spacing: 3) {
                    Image(systemName: isPinned ? "pin.fill" : "pin")
                        .font(.system(size: 10, weight: .semibold))
                    if isPinned {
                        Text("Pinned")
                            .font(.system(size: 9.5, weight: .semibold))
                    }
                }
                .foregroundStyle(isPinned ? accentColor : .white.opacity(0.68))
                .padding(.horizontal, isPinned ? 7 : 0)
                .frame(minWidth: 22, minHeight: 22)
                .background(.white.opacity(isPinned ? 0.16 : 0.08), in: Capsule())
            }
            .buttonStyle(.plain)
            .help(isPinned ? "Unpin (auto-collapse on mouse leave)" : "Pin open (stay expanded without hovering)")

            Button(action: onOpenSettings) {
                Image(systemName: "gearshape")
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(.white.opacity(0.68))
                    .frame(width: 22, height: 22)
                    .background(.white.opacity(0.08), in: Circle())
            }
            .buttonStyle(.plain)
            .help("Open Settings")
        }
    }
}

private struct IslandSessionRow: View {
    let session: AgentSession
    let now: Date
    let onSelect: () -> Void
    let onAcknowledge: () -> Void
    let onDismiss: () -> Void

    @ObservedObject private var approvalServer = ApprovalServer.shared
    @State private var isHovering = false

    private var shouldPulse: Bool {
        session.status == .running || (session.status == .needsAction && !session.acknowledged) || (session.status == .error && !session.acknowledged)
    }

    var body: some View {
        Button(action: onSelect) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .center, spacing: 10) {
                    AgentAppIconBadge(
                        bundleId: session.resolvedBundleId,
                        agentName: session.agentDisplayName,
                        statusColor: session.status.color.opacity(session.acknowledged && session.status == .done ? 0.45 : 1.0),
                        shouldPulse: shouldPulse,
                        size: 28,
                        onDarkSurface: true
                    )

                    VStack(alignment: .leading, spacing: 2) {
                        HStack(alignment: .firstTextBaseline, spacing: 5) {
                            Text(session.title)
                                .font(.system(size: 12.5, weight: .semibold))
                                .foregroundStyle(.white)
                                .lineLimit(1)
                                .truncationMode(.tail)

                            Text("·")
                                .font(.system(size: 11))
                                .foregroundStyle(.white.opacity(0.32))

                            Text(session.agentDisplayName)
                                .font(.system(size: 11))
                                .foregroundStyle(.white.opacity(0.58))
                                .lineLimit(1)
                                .fixedSize()

                            Spacer(minLength: 4)
                        }

                        let detail = session.subtitle
                        HStack(alignment: .firstTextBaseline, spacing: 5) {
                            Text(session.status.displayName)
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(session.status.textColor(for: .dark))
                                .fixedSize()

                            if !detail.isEmpty {
                                Text("·")
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(.white.opacity(0.4))
                                Text(detail)
                                    .font(.system(size: 11))
                                    .foregroundStyle(.white.opacity(0.78))
                                    .lineLimit(1)
                                    .truncationMode(.tail)
                            }
                        }
                    }

                    ZStack(alignment: .trailing) {
                        if isHovering {
                            HStack(spacing: 4) {
                                if session.status != .running && !session.acknowledged {
                                    Button(action: onAcknowledge) {
                                        Image(systemName: "checkmark")
                                            .font(.system(size: 9, weight: .bold))
                                            .foregroundStyle(.white)
                                            .frame(width: 21, height: 21)
                                            .background(.white.opacity(0.16), in: Circle())
                                    }
                                    .buttonStyle(.plain)
                                    .help("Mark as read")
                                }
                                Button(action: onDismiss) {
                                    Image(systemName: "xmark")
                                        .font(.system(size: 9, weight: .bold))
                                        .foregroundStyle(.white.opacity(0.8))
                                        .frame(width: 21, height: 21)
                                        .background(.white.opacity(0.12), in: Circle())
                                }
                                .buttonStyle(.plain)
                                .help("Dismiss")
                            }
                        } else {
                            Text(timeLabel)
                                .font(.system(size: 10.5, weight: .regular, design: .monospaced))
                                .foregroundStyle(.white.opacity(0.48))
                                .fixedSize()
                        }
                    }
                    .frame(height: 22)
                }

                if let preview = session.lastMessagePreview, !preview.isEmpty {
                    VStack(alignment: .leading, spacing: 5) {
                        Text(preview)
                            .font(.system(size: 11))
                            .foregroundStyle(.white.opacity(0.84))
                            .lineLimit(3)
                            .multilineTextAlignment(.leading)

                        if let options = session.questionOptions, !options.isEmpty {
                            HStack(spacing: 5) {
                                ForEach(options.prefix(3), id: \.self) { opt in
                                    Text(opt)
                                        .font(.system(size: 10, weight: .medium))
                                        .foregroundStyle(AgentStatus.needsAction.textColor(for: .dark))
                                        .lineLimit(1)
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 2)
                                        .background(AgentStatus.needsAction.color.opacity(0.18), in: Capsule())
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 7)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(Color.white.opacity(0.06))
                    )
                    .padding(.leading, 40)
                } else if let prompt = session.lastUserInput, !prompt.isEmpty {
                    Text("“\(prompt)”")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.white.opacity(0.45))
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .padding(.leading, 40)
                }

                if let approval = approvalServer.pendingApproval(for: session.id) {
                    InlineApprovalBar(approval: approval, onDarkSurface: true)
                        .padding(.leading, 40)
                }

                if session.status == .running {
                    BreathingShimmerBar(color: session.status.textColor(for: .dark))
                        .padding(.leading, 40)
                        .padding(.top, 1)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 9)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(
                        isHovering
                            ? Color.white.opacity(0.10)
                            : (session.status == .needsAction && !session.acknowledged
                                ? session.status.color.opacity(0.11)
                                : Color.clear)
                    )
            )
            .contentShape(RoundedRectangle(cornerRadius: 11))
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            withAnimation(.easeInOut(duration: 0.12)) {
                isHovering = hovering
            }
        }
    }

    private var timeLabel: String {
        if session.status == .running {
            return TimeFormatting.elapsed(from: session.startedAt, to: now)
        }
        return TimeFormatting.relative(from: session.updatedAt, to: now)
    }
}
