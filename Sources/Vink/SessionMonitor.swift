import Foundation
import AppKit
import Combine
import VinkCore

enum AggregateState: Equatable {
    case needsAction(count: Int)
    case error(count: Int)
    case running(count: Int)
    case unreadDone(count: Int)
    case idle

    var isIdle: Bool {
        if case .idle = self { return true }
        return false
    }
}

@MainActor
final class SessionMonitor: ObservableObject {
    static let shared = SessionMonitor()

    @Published private(set) var sessions: [AgentSession] = []
    @Published private(set) var now: Date = Date()
    @Published private(set) var integrationStatuses: [AgentIntegrationStatus] = []

    /// Fires whenever a session newly transitions into Needs Action, Error, or Done.
    let alertTriggered = PassthroughSubject<AgentSession, Never>()

    private var previousStates: [String: (status: AgentStatus, updatedAt: Date)] = [:]
    private var hasCompletedInitialLoad = false
    private var directorySource: DispatchSourceFileSystemObject?
    private var directoryFD: Int32 = -1
    private var tickTimer: Timer?
    private var tickCounter: Int = 0
    private let codexWatcher = CodexWatcher()
    private let preferences = AppPreferences.shared

    private init() {
        try? SessionStorage.ensureDirectories()
        SessionStorage.pruneOldCompleted()
        refreshIntegrationStatuses()
        codexWatcher.scanIfEnabled(preferences.enableCodexWatcher)
        reloadSessions()
        hasCompletedInitialLoad = true
        startWatchingDirectory()
        startDarwinNotificationObserver()
        startTickTimer()

        NotificationService.shared.onNotificationClicked = { [weak self] sessionId in
            guard let self, let session = self.sessions.first(where: { $0.id == sessionId }) else { return }
            self.focusApp(for: session)
        }
    }

    var needsActionCount: Int {
        sessions.filter { $0.status == .needsAction && !$0.acknowledged }.count
    }

    var errorCount: Int {
        sessions.filter { $0.status == .error && !$0.acknowledged }.count
    }

    var runningCount: Int {
        sessions.filter { $0.status == .running }.count
    }

    var unreadDoneCount: Int {
        sessions.filter { $0.status == .done && !$0.acknowledged }.count
    }

    var activeOrUnreadSessions: [AgentSession] {
        sessions.filter { $0.status == .running || !$0.acknowledged }
    }

    var aggregateState: AggregateState {
        if needsActionCount > 0 { return .needsAction(count: needsActionCount) }
        if errorCount > 0 { return .error(count: errorCount) }
        if runningCount > 0 { return .running(count: runningCount) }
        if unreadDoneCount > 0 { return .unreadDone(count: unreadDoneCount) }
        return .idle
    }

    var primarySession: AgentSession? {
        if let action = sessions.first(where: { $0.status == .needsAction && !$0.acknowledged }) { return action }
        if let err = sessions.first(where: { $0.status == .error && !$0.acknowledged }) { return err }
        if let run = sessions.first(where: { $0.status == .running }) { return run }
        if let done = sessions.first(where: { $0.status == .done && !$0.acknowledged }) { return done }
        return sessions.first
    }

    var anyIntegrationConnected: Bool {
        integrationStatuses.contains(where: \.isConnected)
    }

    func refreshIntegrationStatuses() {
        integrationStatuses = HookConfigManager.allStatuses(
            codexWatcherEnabled: preferences.enableCodexWatcher
        )
    }

    func connectIntegration(_ kind: AgentIntegrationKind) {
        if kind == .codex {
            preferences.enableCodexWatcher = true
            codexWatcher.scanIfEnabled(true)
            refreshIntegrationStatuses()
            reloadSessions()
            return
        }
        do {
            try HookConfigManager.install(kind)
            refreshIntegrationStatuses()
        } catch {
            NSLog("Vink failed to install \(kind.rawValue) integration: \(error.localizedDescription)")
        }
    }

    func disconnectIntegration(_ kind: AgentIntegrationKind) {
        if kind == .codex {
            preferences.enableCodexWatcher = false
            refreshIntegrationStatuses()
            return
        }
        do {
            try HookConfigManager.uninstall(kind)
            refreshIntegrationStatuses()
        } catch {
            NSLog("Vink failed to uninstall \(kind.rawValue) integration: \(error.localizedDescription)")
        }
    }

    func connectAllDetected() {
        for status in integrationStatuses where status.isDetected && !status.isConnected {
            connectIntegration(status.kind)
        }
        refreshIntegrationStatuses()
    }

    func reloadSessions() {
        let loaded = SessionStorage.loadAll()

        let staleCutoff = Date().addingTimeInterval(-25 * 60)
        var processed: [AgentSession] = []
        for var s in loaded {
            if s.status == .running && s.updatedAt < staleCutoff {
                s.status = .done
                s.actionReason = "Timed out"
                s.acknowledged = true
                try? SessionStorage.write(s, notify: false)
            }
            processed.append(s)
        }

        let sorted = SessionStorage.sortSessions(processed)

        if hasCompletedInitialLoad {
            for session in sorted {
                let prev = previousStates[session.id]
                let stateChanged = prev == nil || prev?.status != session.status
                let actionReTriggered = session.status == .needsAction && prev != nil && prev!.updatedAt < session.updatedAt
                if !session.acknowledged && (stateChanged || actionReTriggered) {
                    if session.status == .needsAction || session.status == .error || (session.status == .done && prev?.status != .done) {
                        NotificationService.shared.notify(session: session, preferences: preferences)
                        alertTriggered.send(session)
                    }
                }
            }
        }

        previousStates = Dictionary(uniqueKeysWithValues: sorted.map { ($0.id, ($0.status, $0.updatedAt)) })
        sessions = sorted
    }

    func focusApp(for session: AgentSession) {
        if session.status != .running && !session.acknowledged {
            acknowledge(session)
        }

        // If this session came from an Vink Workflow and has output, open the native result viewer
        if let wf = WorkflowManager.shared.workflow(forSessionId: session.id),
           WorkflowManager.shared.hasSavedOutput(for: wf.id) {
            WorkflowResultWindowController.shared.showResult(for: wf) {
                WorkflowManager.shared.run(wf)
            }
            return
        }

        if let bundleId = session.resolvedBundleId {
            if let running = NSWorkspace.shared.runningApplications.first(where: { $0.bundleIdentifier == bundleId }) {
                running.unhide()
                running.activate(options: [.activateAllWindows])
                return
            }
            if let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleId) {
                let config = NSWorkspace.OpenConfiguration()
                config.activates = true
                NSWorkspace.shared.openApplication(at: appURL, configuration: config)
                return
            }
        }

        if let path = session.workspacePath, !path.isEmpty {
            NSWorkspace.shared.open(URL(fileURLWithPath: path))
        }
    }

    func acknowledge(_ session: AgentSession) {
        var updated = session
        updated.acknowledged = true
        try? SessionStorage.write(updated, notify: true)
        reloadSessions()
    }

    func acknowledgeAllCompleted() {
        for session in sessions where session.status == .done && !session.acknowledged {
            var updated = session
            updated.acknowledged = true
            try? SessionStorage.write(updated, notify: false)
        }
        SessionStorage.postChangeNotification()
        reloadSessions()
    }

    func dismiss(_ session: AgentSession) {
        SessionStorage.delete(id: session.id, notify: true)
        reloadSessions()
    }

    func clearCompleted() {
        for session in sessions where session.status == .done || session.status == .error {
            SessionStorage.delete(id: session.id, notify: false)
        }
        SessionStorage.postChangeNotification()
        reloadSessions()
    }

    func clearAll() {
        for session in sessions {
            SessionStorage.delete(id: session.id, notify: false)
        }
        SessionStorage.postChangeNotification()
        reloadSessions()
    }

    // MARK: - Watchers

    private func startWatchingDirectory() {
        let path = VinkPaths.sessionsDirectory.path
        directoryFD = open(path, O_EVTONLY)
        guard directoryFD >= 0 else { return }

        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: directoryFD,
            eventMask: [.write, .delete, .rename, .extend],
            queue: DispatchQueue.main
        )
        source.setEventHandler { [weak self] in
            Task { @MainActor in
                self?.reloadSessions()
            }
        }
        source.setCancelHandler { [fd = directoryFD] in
            close(fd)
        }
        source.resume()
        directorySource = source
    }

    private func startDarwinNotificationObserver() {
        let center = CFNotificationCenterGetDarwinNotifyCenter()
        let name = CFNotificationName(VinkPaths.darwinNotificationName as CFString)
        let observer = Unmanaged.passUnretained(self).toOpaque()

        CFNotificationCenterAddObserver(
            center,
            observer,
            { _, observer, _, _, _ in
                guard let observer else { return }
                let monitor = Unmanaged<SessionMonitor>.fromOpaque(observer).takeUnretainedValue()
                Task { @MainActor in
                    monitor.reloadSessions()
                }
            },
            name.rawValue,
            nil,
            .deliverImmediately
        )
    }

    private func startTickTimer() {
        tickTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.now = Date()
                self.tickCounter += 1
                if self.tickCounter % 2 == 0 {
                    self.codexWatcher.scanIfEnabled(self.preferences.enableCodexWatcher)
                }
                self.reloadSessions()
            }
        }
    }
}
