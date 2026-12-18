import AppKit
import SwiftUI
import Combine
import VinkCore

@main
struct VinkMain {
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory) // Menu bar + Dynamic Island utility — no Dock icon
        app.run()
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem!
    private var popover: NSPopover!
    private var notchIslandController: NotchIslandController!
    private var floatingBoardController: FloatingBoardController!
    private let monitor = SessionMonitor.shared
    private let workflowManager = WorkflowManager.shared
    private let preferences = AppPreferences.shared
    private let navState = PopoverNavigationState()
    private var cancellables: Set<AnyCancellable> = []
    private var eventMonitor: Any?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NotificationService.shared.setup()
        setupPopover()
        setupStatusItem()
        setupNotchIsland()
        setupFloatingBoard()
        setupBindings()
        updateStatusItemAppearance()
    }

    private func setupPopover() {
        let contentView = PopoverContentView(
            monitor: monitor,
            workflowManager: workflowManager,
            preferences: preferences,
            navState: navState,
            onClosePopover: { [weak self] in
                self?.closePopover()
            },
            onQuit: {
                NSApplication.shared.terminate(nil)
            }
        )

        let hosting = NSHostingController(rootView: contentView)
        hosting.sizingOptions = [.preferredContentSize]

        let pop = NSPopover()
        pop.behavior = .transient
        pop.animates = true
        pop.contentViewController = hosting
        pop.contentSize = NSSize(width: PopoverContentView.preferredWidth, height: 440)
        self.popover = pop
    }

    private func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem.button {
            button.imagePosition = .imageLeading
            button.target = self
            button.action = #selector(togglePopover(_:))
            button.font = NSFont.systemFont(ofSize: 12, weight: .medium)
        }
    }

    private func setupNotchIsland() {
        notchIslandController = NotchIslandController(
            monitor: monitor,
            preferences: preferences,
            onOpenWorkflows: { [weak self] in
                self?.openPopover(tab: .workflows)
            },
            onOpenSettings: { [weak self] in
                self?.openPopover(tab: .settings)
            }
        )
    }

    private func setupFloatingBoard() {
        floatingBoardController = FloatingBoardController(
            monitor: monitor,
            preferences: preferences,
            onOpenWorkflows: { [weak self] in
                self?.openPopover(tab: .workflows)
            },
            onOpenSettings: { [weak self] in
                self?.openPopover(tab: .settings)
            }
        )
    }

    private func setupBindings() {
        monitor.$sessions
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.updateStatusItemAppearance()
                self?.updateSleepAssertion()
            }
            .store(in: &cancellables)

        preferences.$keepAwakeWhileRunning
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.updateSleepAssertion()
            }
            .store(in: &cancellables)
    }

    private func updateSleepAssertion() {
        let shouldKeepAwake = preferences.keepAwakeWhileRunning && monitor.runningCount > 0
        SleepPreventer.shared.update(shouldKeepAwake: shouldKeepAwake)
    }

    func applicationWillTerminate(_ notification: Notification) {
        SleepPreventer.shared.update(shouldKeepAwake: false)
    }

    private func updateStatusItemAppearance() {
        guard let button = statusItem.button else { return }
        let state = monitor.aggregateState
        button.image = MenuBarIconRenderer.render(
            activeSessions: monitor.activeOrUnreadSessions,
            aggregate: state
        )
        button.title = MenuBarIconRenderer.menuBarTitle(for: state)
    }

    @objc private func togglePopover(_ sender: AnyObject?) {
        if popover.isShown {
            closePopover()
        } else {
            openPopover(tab: .activity)
        }
    }

    private func openPopover(tab: PopoverTab) {
        guard let button = statusItem.button else { return }
        navState.selectedTab = tab
        monitor.refreshIntegrationStatuses()
        monitor.reloadSessions()
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()

        if eventMonitor == nil {
            eventMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
                Task { @MainActor in
                    self?.closePopover()
                }
            }
        }
    }

    private func closePopover() {
        popover.performClose(nil)
        if let monitor = eventMonitor {
            NSEvent.removeMonitor(monitor)
            eventMonitor = nil
        }
    }
}
