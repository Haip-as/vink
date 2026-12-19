import Foundation
import AppKit
import Combine
import VinkCore

enum HudDisplayMode: String, CaseIterable, Identifiable {
    case floatingAndNotch = "both"
    case floatingOnly = "floating"
    case notchOnly = "notch"
    case menuBarOnly = "menubar"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .floatingAndNotch: return "Notch + Draggable HUD"
        case .floatingOnly: return "Draggable HUD only"
        case .notchOnly: return "Notch Island only"
        case .menuBarOnly: return "Menu bar only"
        }
    }

    var shortDescription: String {
        switch self {
        case .floatingAndNotch: return "Notch Island on MacBook + draggable overview card on any screen."
        case .floatingOnly: return "Always-scannable draggable card you can move freely across any display."
        case .notchOnly: return "Dynamic Island docked at the top edge / MacBook notch."
        case .menuBarOnly: return "Menu bar dots and dropdown drawer only."
        }
    }

    var includesNotch: Bool {
        self == .floatingAndNotch || self == .notchOnly
    }

    var includesFloating: Bool {
        self == .floatingAndNotch || self == .floatingOnly
    }
}

enum IslandDisplayTarget: Equatable, Hashable {
    case autoNotchFirst
    case activeScreen
    case named(String)

    var storageValue: String {
        switch self {
        case .autoNotchFirst: return "__auto__"
        case .activeScreen: return "__active__"
        case .named(let name): return name
        }
    }

    init(storageValue: String) {
        switch storageValue {
        case "", "__auto__": self = .autoNotchFirst
        case "__active__": self = .activeScreen
        default: self = .named(storageValue)
        }
    }

    var displayLabel: String {
        switch self {
        case .autoNotchFirst: return "Auto (Notch display)"
        case .activeScreen: return "Active display"
        case .named(let name): return name
        }
    }
}

@MainActor
final class AppPreferences: ObservableObject {
    static let shared = AppPreferences()

    private let defaults = UserDefaults.standard

    @Published var hudMode: HudDisplayMode {
        didSet { defaults.set(hudMode.rawValue, forKey: "hudMode") }
    }

    @Published var autoHideWhenIdle: Bool {
        didSet { defaults.set(autoHideWhenIdle, forKey: "autoHideWhenIdle") }
    }

    @Published var autoPeekOnAlert: Bool {
        didSet { defaults.set(autoPeekOnAlert, forKey: "autoPeekOnAlert") }
    }

    @Published var islandDisplayTarget: IslandDisplayTarget {
        didSet { defaults.set(islandDisplayTarget.storageValue, forKey: "islandDisplayTarget") }
    }

    @Published var showPreviewsInFloatingHud: Bool {
        didSet { defaults.set(showPreviewsInFloatingHud, forKey: "showPreviewsInFloatingHud") }
    }

    @Published var enableCodexWatcher: Bool {
        didSet { defaults.set(enableCodexWatcher, forKey: "enableCodexWatcher") }
    }

    @Published var keepAwakeWhileRunning: Bool {
        didSet { defaults.set(keepAwakeWhileRunning, forKey: "keepAwakeWhileRunning") }
    }

    @Published var launchAtLogin: Bool {
        didSet { LaunchAtLoginManager.setEnabled(launchAtLogin) }
    }

    @Published var enableGlobalHotkey: Bool {
        didSet {
            defaults.set(enableGlobalHotkey, forKey: "enableGlobalHotkey")
            GlobalHotkeyManager.shared.setEnabled(enableGlobalHotkey)
        }
    }

    @Published var autoCheckUpdates: Bool {
        didSet { defaults.set(autoCheckUpdates, forKey: "autoCheckUpdates") }
    }

    @Published var inlineApprovalMode: InlineApprovalMode {
        didSet {
            defaults.set(inlineApprovalMode.rawValue, forKey: "inlineApprovalMode")
            var runtime = HookRuntimeSettings.load()
            runtime.inlineApprovalMode = inlineApprovalMode
            runtime.save()
        }
    }

    @Published var enableNotifications: Bool {
        didSet { defaults.set(enableNotifications, forKey: "enableNotifications") }
    }

    @Published var enableSounds: Bool {
        didSet { defaults.set(enableSounds, forKey: "enableSounds") }
    }

    @Published var notifyOnNeedsAction: Bool {
        didSet { defaults.set(notifyOnNeedsAction, forKey: "notifyOnNeedsAction") }
    }

    @Published var notifyOnDone: Bool {
        didSet { defaults.set(notifyOnDone, forKey: "notifyOnDone") }
    }

    /// Emits whenever the user snaps the draggable HUD to a specific display/corner.
    let floatingSnapRequest = PassthroughSubject<(screenName: String?, topRight: Bool), Never>()

    private init() {
        // Default to Notch + Draggable HUD when multiple displays are present (or Draggable HUD is always handy)
        let defaultMode = HudDisplayMode.floatingAndNotch.rawValue
        defaults.register(defaults: [
            "hudMode": defaultMode,
            "autoHideWhenIdle": true,
            "autoPeekOnAlert": true,
            "islandDisplayTarget": IslandDisplayTarget.autoNotchFirst.storageValue,
            "showPreviewsInFloatingHud": true,
            "enableCodexWatcher": true,
            "keepAwakeWhileRunning": true,
            "enableGlobalHotkey": true,
            "autoCheckUpdates": true,
            "inlineApprovalMode": InlineApprovalMode.off.rawValue,
            "enableNotifications": true,
            "enableSounds": true,
            "notifyOnNeedsAction": true,
            "notifyOnDone": true
        ])

        self.hudMode = HudDisplayMode(rawValue: defaults.string(forKey: "hudMode") ?? "") ?? .floatingAndNotch
        self.autoHideWhenIdle = defaults.bool(forKey: "autoHideWhenIdle")
        self.autoPeekOnAlert = defaults.bool(forKey: "autoPeekOnAlert")
        self.islandDisplayTarget = IslandDisplayTarget(
            storageValue: defaults.string(forKey: "islandDisplayTarget") ?? ""
        )
        self.showPreviewsInFloatingHud = defaults.bool(forKey: "showPreviewsInFloatingHud")
        self.enableCodexWatcher = defaults.bool(forKey: "enableCodexWatcher")
        self.keepAwakeWhileRunning = defaults.bool(forKey: "keepAwakeWhileRunning")
        self.launchAtLogin = LaunchAtLoginManager.isEnabled
        self.enableGlobalHotkey = defaults.bool(forKey: "enableGlobalHotkey")
        self.autoCheckUpdates = defaults.bool(forKey: "autoCheckUpdates")
        let loadedRuntime = HookRuntimeSettings.load()
        self.inlineApprovalMode = InlineApprovalMode(rawValue: defaults.string(forKey: "inlineApprovalMode") ?? "")
            ?? loadedRuntime.inlineApprovalMode
        self.enableNotifications = defaults.bool(forKey: "enableNotifications")
        self.enableSounds = defaults.bool(forKey: "enableSounds")
        self.notifyOnNeedsAction = defaults.bool(forKey: "notifyOnNeedsAction")
        self.notifyOnDone = defaults.bool(forKey: "notifyOnDone")
    }

    var showNotchIsland: Bool {
        hudMode.includesNotch
    }

    var showFloatingHud: Bool {
        hudMode.includesFloating
    }

    var floatingHudOrigin: CGPoint? {
        get {
            guard defaults.object(forKey: "floatingHudOriginX") != nil,
                  defaults.object(forKey: "floatingHudOriginY") != nil else {
                return nil
            }
            return CGPoint(
                x: defaults.double(forKey: "floatingHudOriginX"),
                y: defaults.double(forKey: "floatingHudOriginY")
            )
        }
        set {
            if let pt = newValue {
                defaults.set(pt.x, forKey: "floatingHudOriginX")
                defaults.set(pt.y, forKey: "floatingHudOriginY")
            } else {
                defaults.removeObject(forKey: "floatingHudOriginX")
                defaults.removeObject(forKey: "floatingHudOriginY")
            }
        }
    }

    func resolveNotchTargetScreen() -> NSScreen? {
        let screens = NSScreen.screens
        guard !screens.isEmpty else { return NSScreen.main }

        switch islandDisplayTarget {
        case .autoNotchFirst:
            if let notched = screens.first(where: { $0.safeAreaInsets.top > 0 }) {
                return notched
            }
            return NSScreen.main ?? screens.first
        case .activeScreen:
            let mouse = NSEvent.mouseLocation
            if let underMouse = screens.first(where: { $0.frame.contains(mouse) }) {
                return underMouse
            }
            return NSScreen.main ?? screens.first
        case .named(let name):
            if let matched = screens.first(where: { $0.localizedName == name }) {
                return matched
            }
            return screens.first(where: { $0.safeAreaInsets.top > 0 }) ?? NSScreen.main ?? screens.first
        }
    }

    /// Preferred default screen for the draggable Floating HUD:
    /// When both Notch + Floating are active and an external monitor is connected,
    /// default the Floating HUD onto the external display (e.g., MateView)!
    func preferredDefaultFloatingScreen() -> NSScreen? {
        let screens = NSScreen.screens
        guard !screens.isEmpty else { return NSScreen.main }
        if hudMode == .floatingAndNotch,
           let external = screens.first(where: { $0.safeAreaInsets.top == 0 }) {
            return external
        }
        return NSScreen.main ?? screens.first
    }
}
