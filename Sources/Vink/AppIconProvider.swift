import SwiftUI
import AppKit

/// Authentic macOS frosted glass backing (adapts automatically to Light & Dark Mode).
struct VisualEffectBackground: NSViewRepresentable {
    var material: NSVisualEffectView.Material = .hudWindow
    var blendingMode: NSVisualEffectView.BlendingMode = .behindWindow
    var state: NSVisualEffectView.State = .active
    var cornerRadius: CGFloat = 0

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = blendingMode
        view.state = state
        view.isEmphasized = true
        if cornerRadius > 0 {
            view.wantsLayer = true
            view.layer?.cornerRadius = cornerRadius
            view.layer?.masksToBounds = true
        }
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.material = material
        nsView.blendingMode = blendingMode
        nsView.state = state
        if cornerRadius > 0 {
            nsView.wantsLayer = true
            nsView.layer?.cornerRadius = cornerRadius
            nsView.layer?.masksToBounds = true
        }
    }
}

/// Caches real macOS application icons from `/Applications` by bundle identifier.
@MainActor
final class AppIconCache {
    static let shared = AppIconCache()
    private var cache: [String: NSImage] = [:]

    private init() {}

    func icon(forBundleId bundleId: String?) -> NSImage? {
        guard let bundleId, !bundleId.isEmpty else { return nil }
        if let cached = cache[bundleId] {
            return cached
        }
        guard let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleId) else {
            return nil
        }
        let img = NSWorkspace.shared.icon(forFile: appURL.path)
        cache[bundleId] = img
        return img
    }
}

/// Renders the real macOS app icon with a subtle Apple-style status badge tucked in the bottom-right corner.
struct AgentAppIconBadge: View {
    let bundleId: String?
    let agentName: String
    let statusColor: Color
    let shouldPulse: Bool
    var size: CGFloat = 28
    var onDarkSurface: Bool = false

    @State private var pulse = false

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            if let nsImage = AppIconCache.shared.icon(forBundleId: bundleId) {
                Image(nsImage: nsImage)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fit)
                    .frame(width: size, height: size)
                    .clipShape(RoundedRectangle(cornerRadius: size * 0.24, style: .continuous))
            } else {
                // Clean native fallback squircle with first letter
                ZStack {
                    RoundedRectangle(cornerRadius: size * 0.24, style: .continuous)
                        .fill(statusColor.opacity(0.18))
                    Text(String(agentName.prefix(1)).uppercased())
                        .font(.system(size: size * 0.44, weight: .semibold, design: .rounded))
                        .foregroundStyle(statusColor)
                }
                .frame(width: size, height: size)
            }

            // Status indicator badge tucked neatly at bottom-right corner
            ZStack {
                if shouldPulse {
                    Circle()
                        .fill(statusColor.opacity(0.45))
                        .frame(width: 14, height: 14)
                        .scaleEffect(pulse ? 1.25 : 0.65)
                        .opacity(pulse ? 0.0 : 0.85)
                        .animation(
                            .easeOut(duration: 1.5).repeatForever(autoreverses: false),
                            value: pulse
                        )
                }

                Circle()
                    .fill(onDarkSurface ? Color(red: 0.11, green: 0.115, blue: 0.14) : Color.white)
                    .frame(width: 11, height: 11)

                Circle()
                    .fill(statusColor)
                    .frame(width: 7.5, height: 7.5)
            }
            .offset(x: 2.5, y: 2.5)
        }
        .frame(width: size + 2, height: size + 2)
        .onAppear {
            if shouldPulse { pulse = true }
        }
        .onChange(of: shouldPulse) { _, active in
            pulse = active
        }
    }
}
