import SwiftUI
import AppKit
import VinkCore

extension AgentStatus {
    /// Warm, tactile Apple-inspired accent palette (used for Buddy body, dots & badges).
    var color: Color {
        switch self {
        case .running:     return Color(red: 0.42, green: 0.47, blue: 0.94) // Soft Periwinkle Indigo
        case .needsAction: return Color(red: 0.93, green: 0.54, blue: 0.22) // Warm Apricot / Tangerine
        case .done:        return Color(red: 0.25, green: 0.71, blue: 0.52) // Calm Sage / Mint
        case .error:       return Color(red: 0.88, green: 0.36, blue: 0.38) // Soft Warm Coral
        }
    }

    /// High-contrast adaptive text color for frosted glass surfaces (WCAG-readable over any backdrop).
    func textColor(for colorScheme: ColorScheme) -> Color {
        if colorScheme == .dark {
            switch self {
            case .running:     return Color(red: 0.63, green: 0.69, blue: 1.00) // Luminous soft periwinkle
            case .needsAction: return Color(red: 1.00, green: 0.72, blue: 0.38) // Bright warm apricot
            case .done:        return Color(red: 0.45, green: 0.90, blue: 0.70) // Crisp bright mint
            case .error:       return Color(red: 1.00, green: 0.55, blue: 0.56) // Bright soft coral
            }
        } else {
            switch self {
            case .running:     return Color(red: 0.27, green: 0.32, blue: 0.78) // Deep refined indigo
            case .needsAction: return Color(red: 0.78, green: 0.38, blue: 0.05) // Rich tangerine
            case .done:        return Color(red: 0.12, green: 0.50, blue: 0.34) // Deep botanical sage
            case .error:       return Color(red: 0.76, green: 0.18, blue: 0.21) // Deep warm coral
            }
        }
    }

    var nsColor: NSColor {
        switch self {
        case .running:     return NSColor(red: 0.42, green: 0.47, blue: 0.94, alpha: 1.0)
        case .needsAction: return NSColor(red: 0.93, green: 0.54, blue: 0.22, alpha: 1.0)
        case .done:        return NSColor(red: 0.25, green: 0.71, blue: 0.52, alpha: 1.0)
        case .error:       return NSColor(red: 0.88, green: 0.36, blue: 0.38, alpha: 1.0)
        }
    }
}

extension AgentSession {
    var agentBadgeColor: Color {
        switch agent.lowercased() {
        case "antigravity":
            return Color(red: 0.42, green: 0.47, blue: 0.94)
        case "antigravity-ide":
            return Color(red: 0.62, green: 0.46, blue: 0.88)
        case "antigravity-cli":
            return Color(red: 0.28, green: 0.68, blue: 0.68)
        case "claude", "claude-code":
            return Color(red: 0.86, green: 0.50, blue: 0.28)
        case "codex":
            return Color(red: 0.26, green: 0.68, blue: 0.50)
        case "cursor":
            return Color(red: 0.30, green: 0.64, blue: 0.86)
        case "opencode":
            return Color(red: 0.84, green: 0.44, blue: 0.62)
        default:
            return .secondary
        }
    }
}

struct PulsingStatusDot: View {
    let color: Color
    let shouldPulse: Bool
    var size: CGFloat = 8

    @State private var animate = false

    var body: some View {
        ZStack {
            if shouldPulse {
                Circle()
                    .fill(color.opacity(0.40))
                    .frame(width: size * 2.0, height: size * 2.0)
                    .scaleEffect(animate ? 1.15 : 0.58)
                    .opacity(animate ? 0.0 : 0.80)
                    .animation(
                        .easeOut(duration: 1.5).repeatForever(autoreverses: false),
                        value: animate
                    )
            }
            Circle()
                .fill(color)
                .frame(width: size, height: size)
        }
        .frame(width: size * 1.9, height: size * 1.9)
        .onAppear {
            if shouldPulse { animate = true }
        }
        .onChange(of: shouldPulse) { _, newValue in
            animate = newValue
        }
    }
}

enum TimeFormatting {
    static func elapsed(from start: Date, to now: Date) -> String {
        let seconds = max(0, Int(now.timeIntervalSince(start)))
        if seconds < 60 { return "\(seconds)s" }
        let minutes = seconds / 60
        let remSeconds = seconds % 60
        if minutes < 60 {
            return remSeconds == 0 ? "\(minutes)m" : "\(minutes)m \(remSeconds)s"
        }
        let hours = minutes / 60
        let remMinutes = minutes % 60
        return "\(hours)h \(remMinutes)m"
    }

    static func relative(from date: Date, to now: Date) -> String {
        let seconds = max(0, Int(now.timeIntervalSince(date)))
        if seconds < 10 { return "just now" }
        if seconds < 60 { return "\(seconds)s ago" }
        let minutes = seconds / 60
        if minutes < 60 { return "\(minutes)m ago" }
        let hours = minutes / 60
        if hours < 24 { return "\(hours)h ago" }
        let days = hours / 24
        return "\(days)d ago"
    }
}

enum MenuBarIconRenderer {
    /// Renders a cute Finder-inspired little Buddy silhouette when idle,
    /// or warm multi-dot status indicators when 1+ agents are active/unread.
    static func render(activeSessions: [AgentSession], aggregate: AggregateState) -> NSImage {
        if activeSessions.isEmpty || aggregate.isIdle {
            let size = NSSize(width: 20, height: 18)
            let img = NSImage(size: size, flipped: false) { rect in
                let box = NSRect(x: 3, y: 2, width: 14, height: 14)
                let rounded = NSBezierPath(roundedRect: box, xRadius: 4.5, yRadius: 4.5)
                rounded.lineWidth = 1.4
                NSColor.black.setStroke()
                rounded.stroke()

                // Two cute sleeping/calm dot eyes
                NSColor.black.setFill()
                NSBezierPath(ovalIn: NSRect(x: 6.4, y: 9.2, width: 2.0, height: 2.0)).fill()
                NSBezierPath(ovalIn: NSRect(x: 11.6, y: 9.2, width: 2.0, height: 2.0)).fill()

                // Tiny gentle smile
                let smile = NSBezierPath()
                smile.move(to: NSPoint(x: 7.4, y: 6.4))
                smile.curve(
                    to: NSPoint(x: 12.6, y: 6.4),
                    controlPoint1: NSPoint(x: 8.8, y: 4.8),
                    controlPoint2: NSPoint(x: 11.2, y: 4.8)
                )
                smile.lineWidth = 1.3
                smile.lineCapStyle = .round
                smile.stroke()
                return true
            }
            img.isTemplate = true
            return img
        }

        let dots = Array(activeSessions.prefix(4))
        let dotSize: CGFloat = dots.count > 2 ? 7.5 : 8.5
        let haloSize: CGFloat = dotSize + 4.0
        let spacing: CGFloat = 3.2
        let paddingX: CGFloat = 4.0
        let totalWidth = paddingX * 2 + CGFloat(dots.count) * haloSize + CGFloat(max(0, dots.count - 1)) * spacing
        let size = NSSize(width: max(22, totalWidth), height: 18)

        let img = NSImage(size: size, flipped: false) { rect in
            var x = (rect.width - (CGFloat(dots.count) * haloSize + CGFloat(max(0, dots.count - 1)) * spacing)) / 2
            for session in dots {
                let color = session.status.nsColor
                let haloRect = NSRect(
                    x: x,
                    y: (rect.height - haloSize) / 2,
                    width: haloSize,
                    height: haloSize
                )
                color.withAlphaComponent(0.24).setFill()
                NSBezierPath(ovalIn: haloRect).fill()

                let dotRect = NSRect(
                    x: x + (haloSize - dotSize) / 2,
                    y: (rect.height - dotSize) / 2,
                    width: dotSize,
                    height: dotSize
                )
                color.setFill()
                NSBezierPath(ovalIn: dotRect).fill()

                x += haloSize + spacing
            }
            return true
        }
        img.isTemplate = false
        return img
    }

    static func menuBarTitle(for state: AggregateState) -> String {
        switch state {
        case .idle:
            return ""
        case .needsAction(let count):
            return count > 1 ? " \(count) Action" : " Action"
        case .error(let count):
            return count > 1 ? " \(count) Error" : " Error"
        case .running(let count):
            return count > 1 ? " \(count)" : ""
        case .unreadDone(let count):
            return count > 1 ? " \(count) Done" : " Done"
        }
    }
}
