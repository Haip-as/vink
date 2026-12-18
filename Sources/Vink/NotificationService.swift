import Foundation
import AppKit
import UserNotifications
import VinkCore

@MainActor
final class NotificationService: NSObject, UNUserNotificationCenterDelegate {
    static let shared = NotificationService()

    var onNotificationClicked: ((String) -> Void)?
    private var hasBundleIdentifier: Bool {
        Bundle.main.bundleIdentifier != nil && !(Bundle.main.bundleIdentifier?.isEmpty ?? true)
    }

    private override init() {
        super.init()
    }

    func setup() {
        guard hasBundleIdentifier else { return }
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        center.requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in }
    }

    func notify(session: AgentSession, preferences: AppPreferences) {
        switch session.status {
        case .needsAction:
            guard preferences.notifyOnNeedsAction else { return }
            if preferences.enableSounds {
                playSound(named: "Ping")
            }
            if preferences.enableNotifications {
                deliverSystemNotification(
                    id: "action-\(session.id)-\(Int(session.updatedAt.timeIntervalSince1970))",
                    title: "\(session.agentDisplayName) needs action",
                    subtitle: session.title,
                    body: session.lastMessagePreview ?? session.actionReason ?? "Waiting for your input.",
                    sessionId: session.id
                )
            }

        case .error:
            guard preferences.notifyOnNeedsAction else { return }
            if preferences.enableSounds {
                playSound(named: "Basso")
            }
            if preferences.enableNotifications {
                deliverSystemNotification(
                    id: "error-\(session.id)-\(Int(session.updatedAt.timeIntervalSince1970))",
                    title: "\(session.agentDisplayName) stopped with error",
                    subtitle: session.title,
                    body: session.actionReason ?? session.lastMessagePreview ?? "Open agent for details.",
                    sessionId: session.id
                )
            }

        case .done:
            guard preferences.notifyOnDone else { return }
            if preferences.enableSounds {
                playSound(named: "Glass")
            }
            if preferences.enableNotifications {
                deliverSystemNotification(
                    id: "done-\(session.id)-\(Int(session.updatedAt.timeIntervalSince1970))",
                    title: "\(session.agentDisplayName) finished",
                    subtitle: session.title,
                    body: session.lastMessagePreview ?? session.lastUserInput ?? "Task completed.",
                    sessionId: session.id
                )
            }

        case .running:
            break
        }
    }

    func playSound(named name: String) {
        if let sound = NSSound(named: NSSound.Name(name)) {
            sound.stop()
            sound.play()
        }
    }

    private func deliverSystemNotification(id: String, title: String, subtitle: String, body: String, sessionId: String) {
        guard hasBundleIdentifier else { return }
        let content = UNMutableNotificationContent()
        content.title = title
        content.subtitle = subtitle
        content.body = body
        content.userInfo = ["sessionId": sessionId]

        let request = UNNotificationRequest(identifier: id, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .list])
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let sessionId = response.notification.request.content.userInfo["sessionId"] as? String
        if let sessionId {
            Task { @MainActor in
                self.onNotificationClicked?(sessionId)
            }
        }
        completionHandler()
    }
}
