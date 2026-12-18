import AppKit
import SwiftUI
import Combine

final class DraggableBoardPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

@MainActor
final class FloatingBoardController: NSObject, NSWindowDelegate {
    private var panel: DraggableBoardPanel?
    private var hostingView: NSHostingView<AnyView>?
    private let monitor: SessionMonitor
    private let preferences: AppPreferences
    private let onOpenWorkflows: () -> Void
    private let onOpenSettings: () -> Void
    private var isCompactCollapsed = false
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
        updateVisibilityAndLayout()
    }

    private func setupBindings() {
        monitor.$sessions
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.refreshAndResize()
            }
            .store(in: &cancellables)

        monitor.$now
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.resizeToFitContent()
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

        preferences.$showPreviewsInFloatingHud
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.refreshAndResize()
            }
            .store(in: &cancellables)

        preferences.floatingSnapRequest
            .receive(on: RunLoop.main)
            .sink { [weak self] req in
                self?.snapToScreen(named: req.screenName, topRight: req.topRight)
            }
            .store(in: &cancellables)

        NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.ensureOnVisibleScreen()
            }
            .store(in: &cancellables)
    }

    private func shouldBeVisible() -> Bool {
        guard preferences.showFloatingHud else { return false }
        if preferences.autoHideWhenIdle && monitor.aggregateState.isIdle {
            return false
        }
        return true
    }

    private func makeRootView() -> AnyView {
        AnyView(
            FloatingBoardView(
                monitor: monitor,
                preferences: preferences,
                isCompactCollapsed: isCompactCollapsed,
                onToggleCompact: { [weak self] in
                    guard let self else { return }
                    self.isCompactCollapsed.toggle()
                    self.hostingView?.rootView = self.makeRootView()
                    self.refreshAndResize()
                },
                onOpenWorkflows: onOpenWorkflows,
                onOpenSettings: onOpenSettings
            )
        )
    }

    private func ensurePanel() -> DraggableBoardPanel {
        if let panel { return panel }

        let hosting = NSHostingView(rootView: makeRootView())
        hosting.sizingOptions = [.intrinsicContentSize]
        hosting.layoutSubtreeIfNeeded()
        let initialSize = hosting.fittingSize

        let p = DraggableBoardPanel(
            contentRect: NSRect(origin: .zero, size: initialSize),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        p.isFloatingPanel = true
        p.level = .statusBar
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = true // Native macOS WindowServer shadow: infinite smooth fade, zero clipping
        p.isMovableByWindowBackground = true
        p.hidesOnDeactivate = false
        p.delegate = self
        p.contentView = hosting

        self.hostingView = hosting
        self.panel = p

        positionInitial(p, size: initialSize)
        return p
    }

    private func refreshAndResize() {
        updateVisibilityAndLayout()
    }

    func updateVisibilityAndLayout() {
        if shouldBeVisible() {
            let p = ensurePanel()
            resizeToFitContent()
            DispatchQueue.main.async { [weak self] in
                self?.resizeToFitContent()
                self?.panel?.invalidateShadow()
            }
            if !p.isVisible {
                ensureOnVisibleScreen()
                p.alphaValue = 0
                p.orderFrontRegardless()
                NSAnimationContext.runAnimationGroup({ ctx in
                    ctx.duration = 0.20
                    p.animator().alphaValue = 1
                }, completionHandler: {
                    Task { @MainActor in
                        p.invalidateShadow()
                    }
                })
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

    private func resizeToFitContent() {
        guard let p = panel, let hosting = hostingView else { return }
        hosting.layoutSubtreeIfNeeded()
        let newSize = hosting.fittingSize
        guard newSize.width > 10 && newSize.height > 10 else { return }
        guard abs(newSize.width - p.frame.width) > 0.5 || abs(newSize.height - p.frame.height) > 0.5 else {
            return
        }

        // Keep top-right edge anchored when growing/shrinking so the card expands smoothly downward
        var origin = p.frame.origin
        origin.y += (p.frame.height - newSize.height)
        origin.x += (p.frame.width - newSize.width)
        p.setFrame(NSRect(origin: origin, size: newSize), display: true, animate: false)
        p.invalidateShadow()
    }

    private func positionInitial(_ p: DraggableBoardPanel, size: NSSize) {
        if let saved = preferences.floatingHudOrigin, isPointOnAnyScreen(saved, size: size) {
            p.setFrame(NSRect(origin: saved, size: size), display: false)
            return
        }
        let targetScreen = preferences.preferredDefaultFloatingScreen() ?? NSScreen.main ?? NSScreen.screens.first
        let origin = defaultOrigin(on: targetScreen, size: size, topRight: true)
        p.setFrame(NSRect(origin: origin, size: size), display: false)
    }

    func snapToScreen(named screenName: String?, topRight: Bool) {
        let p = ensurePanel()
        hostingView?.layoutSubtreeIfNeeded()
        let size = hostingView?.fittingSize ?? p.frame.size

        let screen: NSScreen?
        if let screenName {
            screen = NSScreen.screens.first(where: { $0.localizedName == screenName })
        } else {
            screen = preferences.preferredDefaultFloatingScreen()
        }
        let origin = defaultOrigin(on: screen ?? NSScreen.main ?? NSScreen.screens.first, size: size, topRight: topRight)
        preferences.floatingHudOrigin = origin
        p.setFrame(NSRect(origin: origin, size: size), display: true, animate: true)
        if shouldBeVisible() && !p.isVisible {
            p.orderFrontRegardless()
        }
    }

    private func ensureOnVisibleScreen() {
        guard let p = panel else { return }
        if !isPointOnAnyScreen(p.frame.origin, size: p.frame.size) {
            let screen = preferences.preferredDefaultFloatingScreen() ?? NSScreen.main ?? NSScreen.screens.first
            let origin = defaultOrigin(on: screen, size: p.frame.size, topRight: true)
            p.setFrameOrigin(origin)
        }
    }

    private func isPointOnAnyScreen(_ origin: NSPoint, size: NSSize) -> Bool {
        let rect = NSRect(origin: origin, size: size)
        return NSScreen.screens.contains { screen in
            screen.visibleFrame.intersects(rect.insetBy(dx: 20, dy: 20))
        }
    }

    private func defaultOrigin(on screen: NSScreen?, size: NSSize, topRight: Bool) -> NSPoint {
        guard let screen else { return NSPoint(x: 400, y: 700) }
        let visible = screen.visibleFrame
        let margin: CGFloat = 14
        if topRight {
            return NSPoint(
                x: visible.maxX - size.width - margin,
                y: visible.maxY - size.height - margin
            )
        } else {
            return NSPoint(
                x: visible.maxX - size.width - margin,
                y: visible.minY + margin
            )
        }
    }

    func windowDidMove(_ notification: Notification) {
        guard let p = panel, p.isVisible else { return }
        preferences.floatingHudOrigin = p.frame.origin
    }
}
