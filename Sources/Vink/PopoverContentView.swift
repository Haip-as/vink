import SwiftUI
import AppKit
import VinkCore

enum PopoverTab: Equatable {
    case activity
    case workflows
    case settings
}

@MainActor
final class PopoverNavigationState: ObservableObject {
    @Published var selectedTab: PopoverTab = .activity
}

struct PopoverContentView: View {
    static let preferredWidth: CGFloat = 412

    @ObservedObject var monitor: SessionMonitor
    @ObservedObject var workflowManager: WorkflowManager
    @ObservedObject var preferences: AppPreferences
    @ObservedObject var navState: PopoverNavigationState
    @ObservedObject private var updateChecker = UpdateChecker.shared
    var onClosePopover: () -> Void
    var onQuit: () -> Void

    @Environment(\.colorScheme) private var colorScheme

    private var actionSessions: [AgentSession] {
        monitor.sessions.filter { $0.status == .needsAction || $0.status == .error }
    }

    private var runningSessions: [AgentSession] {
        monitor.sessions.filter { $0.status == .running }
    }

    private var doneSessions: [AgentSession] {
        monitor.sessions.filter { $0.status == .done }
    }

    private var activeGroupCount: Int {
        [actionSessions.isEmpty, runningSessions.isEmpty, doneSessions.isEmpty].filter { !$0 }.count
    }

    private var connectedCount: Int {
        monitor.integrationStatuses.filter(\.isConnected).count
    }

    private var buddyMood: BuddyMood {
        BuddyMood(aggregateState: monitor.aggregateState)
    }

    var body: some View {
        VStack(spacing: 0) {
            headerBar
            if navState.selectedTab != .settings {
                tabSwitcher
            }
            Divider().opacity(0.6)

            switch navState.selectedTab {
            case .activity:
                sessionsContent
            case .workflows:
                WorkflowsView(
                    manager: workflowManager,
                    onWorkflowStarted: {
                        withAnimation(.easeInOut(duration: 0.16)) {
                            navState.selectedTab = .activity
                        }
                    },
                    onOpenEditor: {
                        onClosePopover()
                    }
                )
            case .settings:
                SettingsView(monitor: monitor, preferences: preferences)
            }

            Divider().opacity(0.6)
            footerBar
        }
        .frame(width: Self.preferredWidth)
        .background(VisualEffectBackground(material: .popover, blendingMode: .behindWindow, state: .active))
    }

    private var tabSwitcher: some View {
        HStack(spacing: 4) {
            tabPill(title: "Activity", count: monitor.activeOrUnreadSessions.count, tab: .activity)
            tabPill(title: "Workflows", count: workflowManager.workflows.count, tab: .workflows)
        }
        .padding(.horizontal, 14)
        .padding(.bottom, 9)
    }

    private func tabPill(title: String, count: Int, tab: PopoverTab) -> some View {
        let selected = (navState.selectedTab == tab)
        return Button {
            withAnimation(.easeInOut(duration: 0.15)) {
                navState.selectedTab = tab
            }
        } label: {
            HStack(spacing: 5) {
                Text(title)
                    .font(.system(size: 11.5, weight: selected ? .semibold : .medium))
                if count > 0 {
                    Text("\(count)")
                        .font(.system(size: 10, weight: .semibold, design: .rounded))
                        .foregroundStyle(selected ? .primary : .secondary)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(Color.primary.opacity(selected ? 0.10 : 0.06), in: Capsule())
                }
            }
            .foregroundStyle(selected ? .primary : .secondary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 5.5)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(selected ? Color.primary.opacity(0.09) : Color.clear)
            )
            .contentShape(RoundedRectangle(cornerRadius: 7))
        }
        .buttonStyle(.plain)
    }

    private var headerBar: some View {
        HStack(spacing: 10) {
            HStack(spacing: 8) {
                PulseBuddyView(mood: buddyMood, size: 22, onDarkSurface: colorScheme == .dark)
                VStack(alignment: .leading, spacing: 0.5) {
                    Text("Vink")
                        .font(.system(size: 13.5, weight: .semibold))
                    if navState.selectedTab != .settings, let statusLine = headerStatusLine {
                        Text(statusLine)
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                    }
                }
            }

            Spacer(minLength: 8)

            Button {
                switch preferences.hudMode {
                case .floatingAndNotch: preferences.hudMode = .floatingOnly
                case .floatingOnly: preferences.hudMode = .notchOnly
                case .notchOnly: preferences.hudMode = .menuBarOnly
                case .menuBarOnly: preferences.hudMode = .floatingAndNotch
                }
            } label: {
                Image(systemName: preferences.hudMode == .menuBarOnly ? "rectangle.dashed" : "rectangle.on.rectangle.angled")
                    .font(.system(size: 12.5))
                    .foregroundStyle(preferences.hudMode == .menuBarOnly ? .secondary : .primary)
                    .frame(width: 26, height: 26)
                    .background(
                        RoundedRectangle(cornerRadius: 6)
                            .fill(preferences.hudMode == .menuBarOnly ? Color.clear : Color.primary.opacity(0.07))
                    )
            }
            .buttonStyle(.plain)
            .help("HUD mode: \(preferences.hudMode.label) (click to cycle)")

            Button {
                withAnimation(.easeInOut(duration: 0.16)) {
                    navState.selectedTab = (navState.selectedTab == .settings) ? .activity : .settings
                }
            } label: {
                Image(systemName: navState.selectedTab == .settings ? "chevron.left" : "gearshape")
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(navState.selectedTab == .settings ? .primary : .secondary)
                    .frame(width: 26, height: 26)
                    .background(
                        RoundedRectangle(cornerRadius: 6)
                            .fill(navState.selectedTab == .settings ? Color.primary.opacity(0.07) : Color.clear)
                    )
            }
            .buttonStyle(.plain)
            .help(navState.selectedTab == .settings ? "Back to sessions" : "Settings")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 11)
    }

    private var headerStatusLine: String? {
        var parts: [String] = []
        if monitor.needsActionCount > 0 { parts.append("\(monitor.needsActionCount) waiting") }
        if monitor.runningCount > 0 { parts.append("\(monitor.runningCount) working") }
        if monitor.unreadDoneCount > 0 { parts.append("\(monitor.unreadDoneCount) done") }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    @ViewBuilder
    private var sessionsContent: some View {
        if monitor.sessions.isEmpty {
            emptyState
        } else {
            ScrollView(.vertical, showsIndicators: true) {
                VStack(alignment: .leading, spacing: 14) {
                    if !actionSessions.isEmpty {
                        sessionSection(
                            title: "Needs Input",
                            color: AgentStatus.needsAction.color,
                            sessions: actionSessions,
                            showHeader: activeGroupCount > 1 || !actionSessions.isEmpty
                        )
                    }
                    if !runningSessions.isEmpty {
                        sessionSection(
                            title: "Working",
                            color: AgentStatus.running.color,
                            sessions: runningSessions,
                            showHeader: activeGroupCount > 1 || runningSessions.count > 1
                        )
                    }
                    if !doneSessions.isEmpty {
                        sessionSection(
                            title: "Finished",
                            color: AgentStatus.done.color,
                            sessions: doneSessions,
                            showHeader: activeGroupCount > 1
                        )
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 12)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxHeight: 420)
        }
    }

    private func sessionSection(title: String, color: Color, sessions: [AgentSession], showHeader: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            if showHeader {
                HStack(spacing: 6) {
                    Circle()
                        .fill(color)
                        .frame(width: 5.5, height: 5.5)
                    Text(title)
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .textCase(.uppercase)
                    Text("\(sessions.count)")
                        .font(.system(size: 10, weight: .semibold, design: .rounded))
                        .foregroundStyle(.tertiary)
                }
                .padding(.horizontal, 8)
                .padding(.bottom, 2)
            }

            VStack(spacing: 2) {
                ForEach(Array(sessions.enumerated()), id: \.element.id) { idx, session in
                    if idx > 0 {
                        Divider()
                            .padding(.leading, 52)
                            .opacity(0.4)
                    }
                    SessionCardView(
                        session: session,
                        now: monitor.now,
                        onSelect: {
                            monitor.focusApp(for: session)
                            onClosePopover()
                        },
                        onAcknowledge: { monitor.acknowledge(session) },
                        onDismiss: { monitor.dismiss(session) }
                    )
                }
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            PulseBuddyView(mood: .sleeping, size: 38, onDarkSurface: colorScheme == .dark)
                .padding(.bottom, 2)

            Text("All quiet")
                .font(.system(size: 14, weight: .semibold))

            Text("Start a task in any connected coding agent and your buddy will keep watch here, in the Notch, and on your display.")
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 22)

            HStack(spacing: 7) {
                Circle()
                    .fill(connectedCount > 0 ? AgentStatus.done.color : AgentStatus.needsAction.color)
                    .frame(width: 6.5, height: 6.5)
                Text(connectedCount > 0 ? "\(connectedCount) agent integration\(connectedCount == 1 ? "" : "s") connected" : "No agents connected yet")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            .padding(.top, 2)

            HStack(spacing: 8) {
                let unconnectedDetected = monitor.integrationStatuses.filter { $0.isDetected && !$0.isConnected }
                if !unconnectedDetected.isEmpty {
                    Button("Connect all detected (\(unconnectedDetected.count))") {
                        monitor.connectAllDetected()
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }

                Button("Run a Workflow") {
                    withAnimation(.easeInOut(duration: 0.15)) {
                        navState.selectedTab = .workflows
                    }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
            .padding(.top, 2)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 30)
    }

    private var footerBar: some View {
        HStack {
            if let update = updateChecker.availableUpdate {
                Button {
                    updateChecker.downloadAndOpenDMG()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "arrow.down.circle.fill")
                            .font(.system(size: 10.5))
                        Text(updateChecker.isDownloading ? "Downloading…" : "Update v\(update.version)")
                            .font(.system(size: 11, weight: .semibold))
                    }
                    .foregroundStyle(AgentStatus.running.textColor(for: colorScheme))
                }
                .buttonStyle(.plain)
            } else if navState.selectedTab == .activity && monitor.sessions.contains(where: { $0.status == .done || $0.status == .error }) {
                Button {
                    monitor.clearCompleted()
                } label: {
                    Text("Clear finished")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            } else if navState.selectedTab != .settings {
                Text("\(connectedCount) connected · \(preferences.hudMode.label)")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            } else {
                Text("Vink v\(updateChecker.currentVersion) · Open Source")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Button("Quit") {
                onQuit()
            }
            .buttonStyle(.plain)
            .font(.system(size: 11.5))
            .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }
}

private struct SessionCardView: View {
    let session: AgentSession
    let now: Date
    let onSelect: () -> Void
    let onAcknowledge: () -> Void
    let onDismiss: () -> Void

    @ObservedObject private var approvalServer = ApprovalServer.shared
    @Environment(\.colorScheme) private var colorScheme
    @State private var isHovering = false

    private var isActiveAccent: Bool {
        session.status == .running || session.status == .needsAction || session.status == .error || !session.acknowledged
    }

    var body: some View {
        Button(action: onSelect) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .center, spacing: 10) {
                    AgentAppIconBadge(
                        bundleId: session.resolvedBundleId,
                        agentName: session.agentDisplayName,
                        statusColor: session.status.color.opacity(isActiveAccent ? 1.0 : 0.45),
                        shouldPulse: session.status == .running || (session.status == .needsAction && !session.acknowledged),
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
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .fixedSize()

                            Spacer(minLength: 4)
                        }

                        let detail = session.subtitle
                        HStack(alignment: .firstTextBaseline, spacing: 5) {
                            Text(session.status.displayName)
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(session.status.textColor(for: colorScheme))
                                .fixedSize()

                            if !detail.isEmpty {
                                Text("·")
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(.secondary)

                                Text(detail)
                                    .font(.system(size: 11))
                                    .foregroundStyle(.primary.opacity(0.76))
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
                            Text(statusTimeLabel)
                                .font(.system(size: 10.5, design: .monospaced))
                                .foregroundStyle(.tertiary)
                                .fixedSize()
                        }
                    }
                    .frame(height: 22)
                }

                if let preview = session.lastMessagePreview, !preview.isEmpty {
                    VStack(alignment: .leading, spacing: 5) {
                        Text(preview)
                            .font(.system(size: 11))
                            .foregroundStyle(.primary.opacity(0.84))
                            .lineLimit(3)
                            .multilineTextAlignment(.leading)

                        if let options = session.questionOptions, !options.isEmpty {
                            HStack(spacing: 5) {
                                ForEach(options.prefix(3), id: \.self) { opt in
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
                } else if let prompt = session.lastUserInput, !prompt.isEmpty {
                    Text("“\(prompt)”")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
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
                            ? Color.primary.opacity(0.065)
                            : (session.status == .needsAction && !session.acknowledged
                                ? session.status.color.opacity(0.075)
                                : Color.clear)
                    )
            )
            .contentShape(RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            withAnimation(.easeInOut(duration: 0.12)) {
                isHovering = hovering
            }
        }
    }

    private var statusTimeLabel: String {
        if session.status == .running {
            return TimeFormatting.elapsed(from: session.startedAt, to: now)
        }
        return TimeFormatting.relative(from: session.updatedAt, to: now)
    }
}
