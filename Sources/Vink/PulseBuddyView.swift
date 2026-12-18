import SwiftUI
import VinkCore

enum BuddyMood: Equatable {
    case sleeping
    case thinking
    case waving
    case happy
    case oops

    init(aggregateState: AggregateState) {
        switch aggregateState {
        case .idle: self = .sleeping
        case .running: self = .thinking
        case .needsAction: self = .waving
        case .unreadDone: self = .happy
        case .error: self = .oops
        }
    }
}

/// Cute, Apple-Finder-inspired vector buddy driven by `TimelineView` so its eyes,
/// blinks, head tilts, bounces, and sparkles animate continuously at 30fps without
/// ever resetting when parent views refresh.
struct PulseBuddyView: View {
    let mood: BuddyMood
    var size: CGFloat = 24
    var onDarkSurface: Bool = false

    private var bodyTint: Color {
        switch mood {
        case .sleeping:
            return onDarkSurface ? Color(white: 0.24) : Color(red: 0.86, green: 0.87, blue: 0.90)
        case .thinking:
            return AgentStatus.running.color
        case .waving:
            return AgentStatus.needsAction.color
        case .happy:
            return AgentStatus.done.color
        case .oops:
            return AgentStatus.error.color
        }
    }

    private var faceInk: Color {
        switch mood {
        case .sleeping:
            return onDarkSurface ? Color.white.opacity(0.65) : Color.black.opacity(0.55)
        case .thinking, .waving, .happy, .oops:
            return Color.white
        }
    }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1.0 / 30.0)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            buddyCanvas(at: t)
        }
        .frame(width: size + 8, height: size + 6)
    }

    // MARK: - Choreographed Frame Rendering

    private func buddyCanvas(at t: TimeInterval) -> some View {
        let motion = computeMotion(at: t)

        return ZStack {
            // Soft rounded squircle body with subtle top sheen
            RoundedRectangle(cornerRadius: size * 0.34, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [
                            bodyTint.opacity(mood == .sleeping ? 0.96 : 1.0),
                            bodyTint.opacity(mood == .sleeping ? 0.80 : 0.84)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: size * 0.34, style: .continuous)
                        .strokeBorder(
                            Color.white.opacity(mood == .sleeping ? (onDarkSurface ? 0.14 : 0.45) : 0.28),
                            lineWidth: 0.75
                        )
                )
                .frame(width: size, height: size)

            // Animated face (eyes + mouth + optional blush)
            faceExpression(motion: motion)
                .offset(x: motion.gazeX * size, y: motion.gazeY * size)

            // Contextual floating micro-props (z, !, sparkle)
            microProp(at: t, motion: motion)
        }
        .scaleEffect(x: motion.scaleX, y: motion.scaleY)
        .rotationEffect(.degrees(motion.tiltDegrees))
        .offset(y: motion.bounceY * size)
    }

    private struct BuddyMotion {
        var gazeX: CGFloat = 0
        var gazeY: CGFloat = 0
        var blinkAmount: CGFloat = 0 // 0 = open, 1 = closed
        var tiltDegrees: Double = 0
        var bounceY: CGFloat = 0
        var scaleX: CGFloat = 1
        var scaleY: CGFloat = 1
    }

    private func computeMotion(at t: TimeInterval) -> BuddyMotion {
        var m = BuddyMotion()

        switch mood {
        case .thinking:
            // Smooth deliberate gaze sequence over a 4.0s loop:
            // Look left -> look right -> glance up-right (pondering) -> back to center
            let cycle = t.truncatingRemainder(dividingBy: 4.0)
            let rawX: Double
            let rawY: Double
            if cycle < 1.0 {
                // Smoothly look left
                let p = smoothstep(cycle / 0.35)
                rawX = -0.15 * p
                rawY = 0.0
            } else if cycle < 2.1 {
                // Sweep left -> right
                let p = smoothstep((cycle - 1.0) / 0.40)
                rawX = -0.15 + 0.30 * p
                rawY = -0.04 * sin(p * .pi)
            } else if cycle < 3.1 {
                // Hold right-up pondering
                let p = smoothstep((cycle - 2.1) / 0.35)
                rawX = 0.15 - 0.04 * p
                rawY = -0.07 * p
            } else {
                // Return smoothly to center
                let p = smoothstep((cycle - 3.1) / 0.40)
                rawX = 0.11 * (1.0 - p)
                rawY = -0.07 * (1.0 - p)
            }
            m.gazeX = CGFloat(rawX)
            m.gazeY = CGFloat(rawY)

            // Subtle curious head tilt following gaze
            m.tiltDegrees = rawX * 22.0

            // Gentle breathing bob
            let breath = sin(t * 2.6)
            m.scaleX = CGFloat(1.0 + breath * 0.022)
            m.scaleY = CGFloat(1.0 - breath * 0.018)

            // Quick natural blink every 3.4s
            let blinkCycle = t.truncatingRemainder(dividingBy: 3.4)
            if blinkCycle > 3.22 {
                let bp = (blinkCycle - 3.22) / 0.18
                m.blinkAmount = CGFloat(sin(bp * .pi))
            }

        case .waving:
            // Eager little double-hop every 1.9s so it catches your eye warmly
            let hopCycle = t.truncatingRemainder(dividingBy: 1.9)
            if hopCycle < 0.32 {
                let p = hopCycle / 0.32
                let arc = sin(p * .pi)
                m.bounceY = CGFloat(-0.14 * arc)
                m.scaleX = CGFloat(1.0 - 0.05 * arc)
                m.scaleY = CGFloat(1.0 + 0.07 * arc)
                m.tiltDegrees = 5.5 * arc
            } else if hopCycle >= 0.38 && hopCycle < 0.68 {
                let p = (hopCycle - 0.38) / 0.30
                let arc = sin(p * .pi)
                m.bounceY = CGFloat(-0.10 * arc)
                m.tiltDegrees = -5.0 * arc
            }
            // Look slightly toward the waving ! bubble
            m.gazeX = CGFloat(0.06 * sin(t * 3.3))
            m.gazeY = -0.03

        case .happy:
            // Cheerful gentle sway & joyful stretch
            let sway = sin(t * 2.8)
            m.tiltDegrees = sway * 5.0
            m.bounceY = CGFloat(-0.04 * abs(sway))
            let joy = sin(t * 5.6)
            m.scaleX = CGFloat(1.0 + 0.025 * joy)
            m.scaleY = CGFloat(1.0 - 0.02 * joy)

        case .sleeping:
            // Slow peaceful sleeping breath
            let breath = sin(t * 1.5)
            m.scaleX = CGFloat(1.0 + 0.03 * breath)
            m.scaleY = CGFloat(1.0 - 0.025 * breath)
            m.bounceY = CGFloat(0.02 * breath)

        case .oops:
            // Cute quick head-shake every 2.4s
            let shakeCycle = t.truncatingRemainder(dividingBy: 2.4)
            if shakeCycle < 0.45 {
                let decay = 1.0 - (shakeCycle / 0.45)
                m.tiltDegrees = sin(shakeCycle * 28.0) * 8.0 * decay
                m.gazeX = CGFloat(sin(shakeCycle * 28.0) * 0.06 * decay)
            }
        }

        return m
    }

    private func smoothstep(_ x: Double) -> Double {
        let clamped = max(0.0, min(1.0, x))
        return clamped * clamped * (3.0 - 2.0 * clamped)
    }

    // MARK: - Facial Expressions

    @ViewBuilder
    private func faceExpression(motion: BuddyMotion) -> some View {
        let eyeSpacing = size * 0.25
        let eyeW = size * 0.145
        let eyeH = eyeW * 1.30 * max(0.18, 1.0 - motion.blinkAmount * 0.85)

        VStack(spacing: size * 0.08) {
            HStack(spacing: eyeSpacing) {
                switch mood {
                case .sleeping:
                    ClosedEyeArc(curvedUp: false)
                        .stroke(faceInk, style: StrokeStyle(lineWidth: max(1.3, size * 0.075), lineCap: .round))
                        .frame(width: size * 0.18, height: size * 0.09)
                    ClosedEyeArc(curvedUp: false)
                        .stroke(faceInk, style: StrokeStyle(lineWidth: max(1.3, size * 0.075), lineCap: .round))
                        .frame(width: size * 0.18, height: size * 0.09)

                case .happy:
                    ClosedEyeArc(curvedUp: true)
                        .stroke(faceInk, style: StrokeStyle(lineWidth: max(1.4, size * 0.082), lineCap: .round))
                        .frame(width: size * 0.18, height: size * 0.10)
                    ClosedEyeArc(curvedUp: true)
                        .stroke(faceInk, style: StrokeStyle(lineWidth: max(1.4, size * 0.082), lineCap: .round))
                        .frame(width: size * 0.18, height: size * 0.10)

                case .waving:
                    wideEye(diameter: eyeW * 1.25)
                    wideEye(diameter: eyeW * 1.25)

                case .thinking:
                    Capsule()
                        .fill(faceInk)
                        .frame(width: eyeW, height: eyeH)
                    Capsule()
                        .fill(faceInk)
                        .frame(width: eyeW, height: eyeH)

                case .oops:
                    CrossEyeShape()
                        .stroke(faceInk, style: StrokeStyle(lineWidth: max(1.3, size * 0.075), lineCap: .round))
                        .frame(width: eyeW * 1.15, height: eyeW * 1.15)
                    CrossEyeShape()
                        .stroke(faceInk, style: StrokeStyle(lineWidth: max(1.3, size * 0.075), lineCap: .round))
                        .frame(width: eyeW * 1.15, height: eyeW * 1.15)
                }
            }

            // Mouth + rosy cheeks
            ZStack {
                if mood == .happy {
                    HStack(spacing: size * 0.44) {
                        Circle()
                            .fill(Color(red: 1.0, green: 0.60, blue: 0.62).opacity(0.72))
                            .frame(width: size * 0.15, height: size * 0.10)
                        Circle()
                            .fill(Color(red: 1.0, green: 0.60, blue: 0.62).opacity(0.72))
                            .frame(width: size * 0.15, height: size * 0.10)
                    }
                    .offset(y: -size * 0.03)
                }

                switch mood {
                case .sleeping:
                    SmileArc(depth: 0.45)
                        .stroke(faceInk.opacity(0.7), style: StrokeStyle(lineWidth: max(1.1, size * 0.06), lineCap: .round))
                        .frame(width: size * 0.18, height: size * 0.08)

                case .thinking:
                    // Subtle pondering mouth that shifts slightly with gaze
                    Capsule()
                        .fill(faceInk.opacity(0.90))
                        .frame(width: size * 0.16, height: max(1.25, size * 0.065))
                        .offset(x: motion.gazeX * size * 0.25)

                case .waving:
                    Circle()
                        .fill(faceInk)
                        .frame(width: size * 0.145, height: size * 0.145)

                case .happy:
                    SmileArc(depth: 1.05)
                        .stroke(faceInk, style: StrokeStyle(lineWidth: max(1.4, size * 0.08), lineCap: .round))
                        .frame(width: size * 0.28, height: size * 0.13)

                case .oops:
                    ClosedEyeArc(curvedUp: true)
                        .stroke(faceInk, style: StrokeStyle(lineWidth: max(1.2, size * 0.07), lineCap: .round))
                        .frame(width: size * 0.20, height: size * 0.09)
                }
            }
        }
        .offset(y: size * 0.02)
    }

    private func wideEye(diameter: CGFloat) -> some View {
        ZStack(alignment: .topLeading) {
            Circle()
                .fill(faceInk)
                .frame(width: diameter, height: diameter)
            Circle()
                .fill(bodyTint.opacity(0.42))
                .frame(width: diameter * 0.34, height: diameter * 0.34)
                .offset(x: diameter * 0.45, y: diameter * 0.45)
        }
    }

    // MARK: - Animated Floating Micro-Props

    @ViewBuilder
    private func microProp(at t: TimeInterval, motion: BuddyMotion) -> some View {
        switch mood {
        case .sleeping:
            // Smooth upward floating "z" loop
            let p = t.truncatingRemainder(dividingBy: 2.6) / 2.6
            let alpha = sin(p * .pi)
            Text("z")
                .font(.system(size: max(7, size * 0.30), weight: .bold, design: .rounded))
                .foregroundStyle(onDarkSurface ? .white.opacity(0.70) : .secondary)
                .offset(
                    x: size * (0.42 + 0.10 * sin(p * .pi * 2)),
                    y: -size * (0.28 + 0.32 * p)
                )
                .scaleEffect(0.75 + 0.35 * p)
                .opacity(alpha * 0.9)

        case .waving:
            let pulse = 0.5 + 0.5 * sin(t * 6.0)
            ZStack {
                Circle()
                    .fill(onDarkSurface ? Color.black : Color(nsColor: .windowBackgroundColor))
                    .frame(width: size * 0.45, height: size * 0.45)
                Circle()
                    .fill(AgentStatus.needsAction.color)
                    .frame(width: size * 0.37, height: size * 0.37)
                Text("!")
                    .font(.system(size: max(6.5, size * 0.24), weight: .heavy, design: .rounded))
                    .foregroundStyle(.white)
            }
            .scaleEffect(0.92 + 0.14 * pulse)
            .offset(x: size * 0.43, y: -size * (0.36 + 0.08 * pulse))

        case .happy:
            let twinkle = 0.5 + 0.5 * sin(t * 4.2)
            Image(systemName: "sparkle")
                .font(.system(size: max(7, size * 0.33), weight: .bold))
                .foregroundStyle(Color(red: 0.98, green: 0.80, blue: 0.28))
                .scaleEffect(0.72 + 0.42 * twinkle)
                .rotationEffect(.degrees(twinkle * 25.0))
                .opacity(0.55 + 0.45 * twinkle)
                .offset(x: size * 0.46, y: -size * 0.41)

        case .thinking, .oops:
            EmptyView()
        }
    }
}

private struct ClosedEyeArc: Shape {
    let curvedUp: Bool

    func path(in rect: CGRect) -> Path {
        var path = Path()
        if curvedUp {
            path.move(to: CGPoint(x: rect.minX, y: rect.maxY))
            path.addQuadCurve(
                to: CGPoint(x: rect.maxX, y: rect.maxY),
                control: CGPoint(x: rect.midX, y: rect.minY)
            )
        } else {
            path.move(to: CGPoint(x: rect.minX, y: rect.minY))
            path.addQuadCurve(
                to: CGPoint(x: rect.maxX, y: rect.minY),
                control: CGPoint(x: rect.midX, y: rect.maxY)
            )
        }
        return path
    }
}

private struct SmileArc: Shape {
    let depth: CGFloat

    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addQuadCurve(
            to: CGPoint(x: rect.maxX, y: rect.minY),
            control: CGPoint(x: rect.midX, y: rect.minY + rect.height * (0.4 + depth * 0.8))
        )
        return path
    }
}

private struct CrossEyeShape: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        p.move(to: CGPoint(x: rect.maxX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        return p
    }
}

/// Delicate Apple-native breathing shimmer line along the bottom of an active running card.
struct BreathingShimmerBar: View {
    let color: Color

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1.0 / 30.0)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            let phase = (sin(t * 2.2) + 1.0) / 2.0 // smooth 0 -> 1 -> 0
            GeometryReader { geo in
                let barWidth = geo.size.width * 0.42
                let travel = geo.size.width - barWidth
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(color.opacity(0.14))
                    Capsule()
                        .fill(
                            LinearGradient(
                                colors: [.clear, color.opacity(0.85), .clear],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .frame(width: barWidth)
                        .offset(x: travel * CGFloat(phase))
                }
            }
        }
        .frame(height: 2)
        .clipShape(Capsule())
    }
}
