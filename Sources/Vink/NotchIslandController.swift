import AppKit
import SwiftUI
import Combine
import VinkCore

final class NotchIslandPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

final class PassThroughHostingView<Content: View>: NSHostingView<Content> {
    var activeScreenRectProvider: (() -> NSRect)?

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard let window, let screenRect = activeScreenRectProvider?() else {
            return nil
        }
        let pointInWindow = superview?.convert(point, to: nil) ?? point
        let screenPoint = window.convertPoint(toScreen: pointInWindow)
        guard screenRect.contains(screenPoint) else {
            return nil
        }
        return super.hitTest(point)
    }
}

@MainActor
final class NotchIslandController: NSObject {
    private var panel: NotchIslandPanel?
    private var hostingView: PassThroughHostingView<NotchIslandView>?
    private let monitor: SessionMonitor
    private let preferences: AppPreferences
    private let islandState = NotchIslandState()
    private let onOpenWorkflows: () -> Void
    private let onOpenSettings: () -> Void

    private var measuredContentHeight: CGFloat = 34
    private var currentScreenName: String = ""

    private var hoverExpandWorkItem: DispatchWorkItem?
    private var hoverCollapseWorkItem: DispatchWorkItem?
    private var autoPeekWorkItem: DispatchWorkItem?

    private var globalMouseMonitor: Any?
    private var localMouseMonitor: Any?
    private var cancellables: Set<AnyCancellable> = []

    init(
        monitor: SessionMonitor,
        preferences: AppPreferences,
        onOpenWorkflows: @escaping () -> Void,
        onOpenSettings: @escaping () -> Void
    ) {
        self.monitor = monitor
        self.preferences = preferences
        self.onOpenWorkflows = onOpenWorkflows
        self.onOpenSettings = onOpenSettings
        super.init()

        setupBindings()
        setupMouseMonitors()
        setupScreenObserver()
        updateVisibilityAndLayout()
    }

    deinit {
        if let g = globalMouseMonitor { NSEvent.removeMonitor(g) }
        if let l = localMouseMonitor { NSEvent.removeMonitor(l) }
    }

    // MARK: - Bindings

    private func setupBindings() {
        monitor.$sessions
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.updateVisibilityAndLayout()
            }
            .store(in: &cancellables)

        monitor.alertTriggered
            .receive(on: RunLoop.main)
            .sink { [weak self] session in
                self?.handleAlertPeek(for: session)
            }
            .store(in: &cancellables)

        preferences.$hudMode
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.updateVisibilityAndLayout()
            }
            .store(in: &cancellables)

        preferences.$autoHideWhenIdle
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.updateVisibilityAndLayout()
            }
            .store(in: &cancellables)

        preferences.$islandDisplayTarget
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.repositionOnTargetScreen()
            }
            .store(in: &cancellables)
    }

    private func setupScreenObserver() {
        NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.repositionOnTargetScreen()
            }
            .store(in: &cancellables)
    }

    private func setupMouseMonitors() {
        globalMouseMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged]) { [weak self] _ in
            Task { @MainActor in
                self?.handleMouseMoved()
            }
        }
        localMouseMonitor = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged]) { [weak self] event in
            Task { @MainActor in
                self?.handleMouseMoved()
            }
            return event
        }
    }

    // MARK: - Visibility & Screen Geometry

    private func shouldBeVisible() -> Bool {
        guard preferences.showNotchIsland else { return false }
        if islandState.isExpanded || islandState.isPinned { return true }
        if preferences.autoHideWhenIdle && monitor.aggregateState.isIdle {
            return false
        }
        return true
    }

    private func computeMetrics(for screen: NSScreen) -> NotchMetrics {
        let safeTop = screen.safeAreaInsets.top
        if safeTop > 0,
           let auxL = screen.auxiliaryTopLeftArea,
           let auxR = screen.auxiliaryTopRightArea {
            let gap = max(140, auxR.minX - auxL.maxX)
            return NotchMetrics(hasPhysicalNotch: true, notchWidth: gap, notchHeight: safeTop)
        }
        return .externalDefault
    }

    private func anchorCenterX(for screen: NSScreen) -> CGFloat {
        if screen.safeAreaInsets.top > 0,
           let auxL = screen.auxiliaryTopLeftArea,
           let auxR = screen.auxiliaryTopRightArea {
            return (auxL.maxX + auxR.minX) / 2.0
        }
        return screen.frame.midX
    }

    private func visibleIslandScreenRect() -> NSRect {
        guard let p = panel, p.isVisible else { return .zero }

        let visibleW: CGFloat
        let visibleH: CGFloat
        if islandState.isExpanded {
            visibleW = NotchIslandView.expandedWidth
            visibleH = max(120, min(NotchIslandView.maxPanelHeight - 10, measuredContentHeight))
        } else {
            visibleW = islandState.metrics.hasPhysicalNotch ? (islandState.metrics.notchWidth + 184) : 258
            visibleH = islandState.metrics.hasPhysicalNotch ? max(islandState.metrics.notchHeight, 32) : 34
        }

        let centerX = p.frame.midX
        let topY = p.frame.maxY
        return NSRect(
            x: centerX - visibleW / 2.0,
            y: topY - visibleH,
            width: visibleW,
            height: visibleH
        )
    }

    private func ensurePanel() -> NotchIslandPanel {
        if let panel { return panel }

        let screen = preferences.resolveNotchTargetScreen() ?? NSScreen.main ?? NSScreen.screens.first!
        islandState.metrics = computeMetrics(for: screen)
        currentScreenName = screen.localizedName

        let rootView = NotchIslandView(
            monitor: monitor,
            preferences: preferences,
            state: islandState,
            onTogglePin: { [weak self] in
                guard let self else { return }
                self.islandState.isPinned.toggle()
                if self.islandState.isPinned {
                    self.autoPeekWorkItem?.cancel()
                    self.hoverCollapseWorkItem?.cancel()
                }
            },
            onExpand: { [weak self] in
                self?.setExpanded(true)
            },
            onCollapse: { [weak self] in
                self?.islandState.isPinned = false
                self?.setExpanded(false)
            },
            onOpenWorkflows: { [weak self] in
                self?.islandState.isPinned = false
                self?.setExpanded(false)
                self?.onOpenWorkflows()
            },
            onOpenSettings: { [weak self] in
                self?.islandState.isPinned = false
                self?.setExpanded(false)
                self?.onOpenSettings()
            },
            onContentHeightChange: { [weak self] height in
                self?.measuredContentHeight = height
            }
        )

        let hosting = PassThroughHostingView(rootView: rootView)
        hosting.activeScreenRectProvider = { [weak self] in
            self?.visibleIslandScreenRect() ?? .zero
        }

        let size = NSSize(width: NotchIslandView.maxPanelWidth, height: NotchIslandView.maxPanelHeight)
        let centerX = anchorCenterX(for: screen)
        let frame = NSRect(
            x: centerX - size.width / 2.0,
            y: screen.frame.maxY - size.height,
            width: size.width,
            height: size.height
        )

        let p = NotchIslandPanel(
            contentRect: frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        p.isFloatingPanel = true
        p.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.mainMenuWindow)) + 3)
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = false
        p.hidesOnDeactivate = false
        p.isMovable = false
        p.contentView = hosting

        self.hostingView = hosting
        self.panel = p
        return p
    }

    func repositionOnTargetScreen() {
        guard let screen = preferences.resolveNotchTargetScreen() else { return }
        islandState.metrics = computeMetrics(for: screen)
        currentScreenName = screen.localizedName

        if let p = panel {
            let size = p.frame.size
            let centerX = anchorCenterX(for: screen)
            let frame = NSRect(
                x: centerX - size.width / 2.0,
                y: screen.frame.maxY - size.height,
                width: size.width,
                height: size.height
            )
            p.setFrame(frame, display: true, animate: false)
        } else {
            updateVisibilityAndLayout()
        }
    }

    func updateVisibilityAndLayout() {
        if shouldBeVisible() {
            let p = ensurePanel()
            if !p.isVisible {
                p.alphaValue = 0
                p.orderFrontRegardless()
                NSAnimationContext.runAnimationGroup { ctx in
                    ctx.duration = 0.20
                    p.animator().alphaValue = 1
                }
            }
        } else if let p = panel, p.isVisible {
            NSAnimationContext.runAnimationGroup({ ctx in
                ctx.duration = 0.16
                p.animator().alphaValue = 0
            }, completionHandler: {
                Task { @MainActor in
                    p.orderOut(nil)
                }
            })
        }
    }

    // MARK: - Expand / Collapse / Hover / Auto-Peek

    func expandTemporarily() {
        autoPeekWorkItem?.cancel()
        setExpanded(true)
    }

    private func setExpanded(_ expanded: Bool) {
        guard islandState.isExpanded != expanded else { return }
        islandState.isExpanded = expanded
        updateVisibilityAndLayout()
    }

    private func handleAlertPeek(for session: AgentSession) {
        guard preferences.showNotchIsland, preferences.autoPeekOnAlert else { return }
        guard session.status == .needsAction || session.status == .error || session.status == .done else { return }

        autoPeekWorkItem?.cancel()
        setExpanded(true)

        let item = DispatchWorkItem { [weak self] in
            Task { @MainActor in
                guard let self, !self.islandState.isPinned else { return }
                let mouse = NSEvent.mouseLocation
                let rect = self.visibleIslandScreenRect().insetBy(dx: -14, dy: -14)
                if !rect.contains(mouse) {
                    self.setExpanded(false)
                }
            }
        }
        autoPeekWorkItem = item
        let peekDuration: TimeInterval = session.status == .needsAction ? 5.5 : 3.8
        DispatchQueue.main.asyncAfter(deadline: .now() + peekDuration, execute: item)
    }

    private func handleMouseMoved() {
        if preferences.islandDisplayTarget == .activeScreen && !islandState.isExpanded {
            let mouse = NSEvent.mouseLocation
            if let screenUnderMouse = NSScreen.screens.first(where: { $0.frame.contains(mouse) }),
               screenUnderMouse.localizedName != currentScreenName {
                repositionOnTargetScreen()
            }
        }

        guard let p = panel, p.isVisible else { return }
        let mouse = NSEvent.mouseLocation

        if !islandState.isExpanded {
            let triggerRect = visibleIslandScreenRect().insetBy(dx: -4, dy: -4)
            if triggerRect.contains(mouse) {
                hoverCollapseWorkItem?.cancel()
                if hoverExpandWorkItem == nil {
                    let work = DispatchWorkItem { [weak self] in
                        Task { @MainActor in
                            self?.hoverExpandWorkItem = nil
                            self?.setExpanded(true)
                        }
                    }
                    hoverExpandWorkItem = work
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.11, execute: work)
                }
            } else {
                hoverExpandWorkItem?.cancel()
                hoverExpandWorkItem = nil
            }
        } else {
            guard !islandState.isPinned else { return }
            let keepOpenRect = visibleIslandScreenRect().insetBy(dx: -16, dy: -16)
            if keepOpenRect.contains(mouse) {
                hoverCollapseWorkItem?.cancel()
                hoverCollapseWorkItem = nil
                autoPeekWorkItem?.cancel()
            } else if hoverCollapseWorkItem == nil {
                let work = DispatchWorkItem { [weak self] in
                    Task { @MainActor in
                        self?.hoverCollapseWorkItem = nil
                        guard let self, !self.islandState.isPinned else { return }
                        self.setExpanded(false)
                    }
                }
                hoverCollapseWorkItem = work
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.28, execute: work)
            }
        }
    }
}
