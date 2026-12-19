import SwiftUI
import VinkCore

struct FloatingBoardView: View {
    @ObservedObject var monitor: SessionMonitor
    @ObservedObject var workflowManager = WorkflowManager.shared
    @ObservedObject var preferences: AppPreferences
    let isCompactCollapsed: Bool
    let onToggleCompact: () -> Void
    let onOpenWorkflows: () -> Void
    let onOpenSettings: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @State private var isHoveringCard = false

    static let cardWidth: CGFloat = 356

    private var activeSessions: [AgentSession] {
        monitor.sessions.filter { $0.status == .running || !$0.acknowledged }
    }

    private var buddyMood: BuddyMood {
        BuddyMood(aggregateState: monitor.aggregateState)
    }

    var body: some View {
        Group {
            if isCompactCollapsed {
                compactBar
            } else {
                fullOverviewCard
            }
        }
        .onHover { hovering in
            withAnimation(.easeInOut(duration: 0.15)) {
                isHoveringCard = hovering
            }
        }
    }

    // MARK: - Compact 1-Line Glass Bar (User-Collapsed)

    private var compactBar: some View {
        let extraSessions = Array(activeSessions.dropFirst())
        return HStack(spacing: 9) {
            PulseBuddyView(mood: buddyMood, size: 22, onDarkSurface: colorScheme == .dark)

            Text(summaryHeadline)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.primary)
                .lineLimit(1)

            Spacer(minLength: 6)

            if !extraSessions.isEmpty {
                HStack(spacing: 4) {
                    ForEach(Array(extraSessions.prefix(4))) { session in
                        PulsingStatusDot(
                            color: session.status.color,
                            shouldPulse: session.status == .running || session.status == .needsAction || session.status == .error,
                            size: 6.5
                        )
                        .help("\(session.title) (\(session.agentDisplayName)) — \(session.status.displayName)")
                    }
                    if extraSessions.count > 4 {
                        Text("+\(extraSessions.count - 4)")
                            .font(.system(size: 9.5, weight: .semibold, design: .rounded))
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.horizontal, 6.5)
                .padding(.vertical, 3)
                .background(Color.primary.opacity(0.06), in: Capsule())
            }

            Button(action: onToggleCompact) {
                Image(systemName: "chevron.down")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 22, height: 22)
                    .background(Color.primary.opacity(0.07), in: Circle())
            }
            .buttonStyle(.plain)
            .help("Expand overview")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .frame(width: extraSessions.isEmpty ? 268 : 308)
        .background(adaptiveGlassBackground(cornerRadius: 18))
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: 18))
        .onTapGesture {
            onToggleCompact()
        }
    }

    // MARK: - Full Apple-Native Frosted Glass Overview Card

    private var fullOverviewCard: some View {
        let displayed = Array(activeSessions.prefix(6))
        let overflowCount = max(0, activeSessions.count - displayed.count)

        return VStack(spacing: 0) {
            // Tactile macOS-native header with live PulseBuddy (click header to collapse, drag to move)
            HStack(spacing: 9) {
                HStack(spacing: 9) {
                    PulseBuddyView(mood: buddyMood, size: 24, onDarkSurface: colorScheme == .dark)

                    VStack(alignment: .leading, spacing: 1) {
                        Text(summaryHeadline)
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(1)

                        if let sub = summarySubline {
                            Text(sub)
                                .font(.system(size: 10.5))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }

                    Spacer(minLength: 6)
                }
                .contentShape(Rectangle())
                .onTapGesture {
                    onToggleCompact()
                }

                HStack(spacing: 4) {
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
                            .foregroundStyle(.secondary)
                            .frame(width: 22, height: 22)
                            .background(Color.primary.opacity(0.06), in: Circle())
                    }
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                    .frame(width: 22, height: 22)
                    .help("Workflows (run or create)")

                    if monitor.unreadDoneCount > 0 {
                        Button {
                            monitor.acknowledgeAllCompleted()
                        } label: {
                            Image(systemName: "checkmark")
                                .font(.system(size: 9.5, weight: .bold))
                                .foregroundStyle(.secondary)
                                .frame(width: 22, height: 22)
                                .background(Color.primary.opacity(0.06), in: Circle())
                        }
                        .buttonStyle(.plain)
                        .help("Mark completed as read")
                    }

                    Button(action: onToggleCompact) {
                        Image(systemName: "chevron.up")
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(.secondary)
                            .frame(width: 22, height: 22)
                            .background(Color.primary.opacity(0.06), in: Circle())
                    }
                    .buttonStyle(.plain)
                    .help("Collapse to compact bar")

                    Button(action: onOpenSettings) {
                        Image(systemName: "gearshape")
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(.secondary)
                            .frame(width: 22, height: 22)
                            .background(Color.primary.opacity(0.06), in: Circle())
                    }
                    .buttonStyle(.plain)
                    .help("Settings")
                }
            }
            .padding(.horizontal, 13)
            .padding(.top, 11)
            .padding(.bottom, 9)

            Divider()
                .opacity(0.55)

            if displayed.isEmpty {
                HStack(spacing: 8) {
                    Text("All quiet — your agents are resting.")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                    Spacer()
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 11)
            } else {
                VStack(spacing: 2) {
                    ForEach(Array(displayed.enumerated()), id: \.element.id) { idx, session in
                        if idx > 0 {
                            Divider()
                                .padding(.leading, 52)
                                .opacity(0.42)
                        }
                        FloatingBoardRow(
                            session: session,
                            now: monitor.now,
                            showPreviews: preferences.showPreviewsInFloatingHud,
                            onSelect: { monitor.focusApp(for: session) },
                            onAcknowledge: { monitor.acknowledge(session) },
                            onDismiss: { monitor.dismiss(session) }
                        )
                    }
                }
                .padding(.vertical, 5)
                .padding(.horizontal, 6)

                if overflowCount > 0 {
                    Divider().opacity(0.4)
                    Text("+\(overflowCount) more in menu bar")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(.secondary)
                        .padding(.vertical, 6)
                }
            }
        }
        .frame(width: Self.cardWidth)
        .background(adaptiveGlassBackground(cornerRadius: 16))
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private var summaryHeadline: String {
        switch monitor.aggregateState {
        case .needsAction(let c):
            return c == 1 ? "Needs your input" : "\(c) agents need input"
        case .error(let c):
            return c == 1 ? "Something stopped" : "\(c) agents hit an error"
        case .running(let c):
            return c == 1 ? "Working on it…" : "\(c) agents working"
        case .unreadDone(let c):
            return c == 1 ? "All done!" : "\(c) tasks finished!"
        case .idle:
            return "Vink"
        }
    }

    private var summarySubline: String? {
        var parts: [String] = []
        if monitor.needsActionCount > 0 { parts.append("\(monitor.needsActionCount) waiting") }
        if monitor.runningCount > 0 { parts.append("\(monitor.runningCount) running") }
        if monitor.unreadDoneCount > 0 { parts.append("\(monitor.unreadDoneCount) done") }
        if parts.count >= 2 {
            return parts.joined(separator: " · ")
        }
        return nil
    }

    private func adaptiveGlassBackground(cornerRadius: CGFloat) -> some View {
        ZStack {
            VisualEffectBackground(
                material: .hudWindow,
                blendingMode: .behindWindow,
                state: .active,
                cornerRadius: cornerRadius
            )

            // Balanced frost veil so text stays razor-sharp even over bright white webpages
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .fill(
                    colorScheme == .dark
                        ? Color(red: 0.09, green: 0.095, blue: 0.12).opacity(0.76)
                        : Color.white.opacity(0.76)
                )

            // Crisp Apple specular hairline rim
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(
                    colorScheme == .dark
                        ? Color.white.opacity(isHoveringCard ? 0.24 : 0.16)
                        : Color.black.opacity(isHoveringCard ? 0.14 : 0.09),
                    lineWidth: 0.75
                )
        }
    }
}

private struct FloatingBoardRow: View {
    let session: AgentSession
    let now: Date
    let showPreviews: Bool
    let onSelect: () -> Void
    let onAcknowledge: () -> Void
    let onDismiss: () -> Void

    @ObservedObject private var approvalServer = ApprovalServer.shared
    @Environment(\.colorScheme) private var colorScheme
    @State private var isHovering = false

    private var shouldPulse: Bool {
        session.status == .running || session.status == .needsAction || session.status == .error
    }

    private var shouldShowPreview: Bool {
        guard showPreviews, let preview = session.lastMessagePreview, !preview.isEmpty else {
            return false
        }
        return session.status == .needsAction || session.status == .error || (session.status == .done && isHovering)
    }

    var body: some View {
        Button(action: onSelect) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .center, spacing: 10) {
                    AgentAppIconBadge(
                        bundleId: session.resolvedBundleId,
                        agentName: session.agentDisplayName,
                        statusColor: session.status.color,
                        shouldPulse: shouldPulse,
                        size: 28,
                        onDarkSurface: colorScheme == .dark
                    )

                    VStack(alignment: .leading, spacing: 2) {
                        HStack(alignment: .firstTextBaseline, spacing: 5) {
                            Text(session.title)
                                .font(.system(size: 12.5, weight: .semibold))
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                                .truncationMode(.tail)

                            Text("·")
                                .font(.system(size: 11))
                                .foregroundStyle(.tertiary)

                            Text(session.agentDisplayName)
                                .font(.system(size: 11, weight: .regular))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .fixedSize()

                            Spacer(minLength: 4)
                        }

                        HStack(alignment: .firstTextBaseline, spacing: 5) {
                            Text(session.status.displayName)
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(session.status.textColor(for: colorScheme))
                                .fixedSize()

                            if let secondary = secondaryLine, !secondary.isEmpty {
                                Text("·")
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(.secondary)
                                Text(secondary)
                                    .font(.system(size: 11))
                                    .foregroundStyle(.primary.opacity(0.74))
                                    .lineLimit(1)
                                    .truncationMode(.tail)
                            }
                        }
                    }

                    // Right-aligned timestamp cleanly swapping to hover actions
                    ZStack(alignment: .trailing) {
                        if isHovering {
                            HStack(spacing: 4) {
                                if session.status != .running && !session.acknowledged {
                                    Button(action: onAcknowledge) {
                                        Image(systemName: "checkmark")
                                            .font(.system(size: 9.5, weight: .bold))
                                            .foregroundStyle(.primary)
                                            .frame(width: 21, height: 21)
                                            .background(Color.primary.opacity(0.09), in: Circle())
                                    }
                                    .buttonStyle(.plain)
                                    .help("Mark as read")
                                }
                                Button(action: onDismiss) {
                                    Image(systemName: "xmark")
                                        .font(.system(size: 9.5, weight: .bold))
                                        .foregroundStyle(.secondary)
                                        .frame(width: 21, height: 21)
                                        .background(Color.primary.opacity(0.08), in: Circle())
                                }
                                .buttonStyle(.plain)
                                .help("Dismiss")
                            }
                        } else {
                            Text(timeLabel)
                                .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                                .foregroundStyle(.primary.opacity(0.55))
                                .fixedSize()
                        }
                    }
                    .frame(height: 22)
                }

                if shouldShowPreview, let preview = session.lastMessagePreview {
                    VStack(alignment: .leading, spacing: 5) {
                        Text(preview)
                            .font(.system(size: 11))
                            .foregroundStyle(.primary.opacity(0.84))
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)

                        if let options = session.questionOptions, !options.isEmpty {
                            HStack(spacing: 5) {
                                ForEach(options.prefix(2), id: \.self) { opt in
                                    Text(opt)
                                        .font(.system(size: 10, weight: .medium))
                                        .foregroundStyle(AgentStatus.needsAction.color)
                                        .lineLimit(1)
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 2)
                                        .background(AgentStatus.needsAction.color.opacity(0.12), in: Capsule())
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 7)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(Color.primary.opacity(0.045))
                    )
                    .padding(.leading, 40)
                }

                if let approval = approvalServer.pendingApproval(for: session.id) {
                    InlineApprovalBar(approval: approval, onDarkSurface: false)
                        .padding(.leading, 40)
                }

                if session.status == .running {
                    BreathingShimmerBar(color: session.status.textColor(for: colorScheme))
                        .padding(.leading, 40)
                        .padding(.top, 1)
                }
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(
                        isHovering
                            ? Color.primary.opacity(0.06)
                            : (session.status == .needsAction
                                ? session.status.color.opacity(0.08)
                                : Color.clear)
                    )
            )
            .contentShape(RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            withAnimation(.easeInOut(duration: 0.14)) {
                isHovering = hovering
            }
        }
    }

    private var secondaryLine: String? {
        let sub = session.subtitle
        if !sub.isEmpty { return sub }
        if let preview = session.lastMessagePreview, !preview.isEmpty {
            return preview.replacingOccurrences(of: "\n", with: " ")
        }
        return session.lastUserInput
    }

    private var timeLabel: String {
        if session.status == .running {
            return TimeFormatting.elapsed(from: session.startedAt, to: now)
        }
        return TimeFormatting.relative(from: session.updatedAt, to: now)
    }
}
