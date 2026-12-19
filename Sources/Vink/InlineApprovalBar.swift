import SwiftUI
import VinkCore

/// Compact Apple-native Allow / Deny / Always action row rendered inside Notch, HUD, and Popover cards
/// whenever `ApprovalServer` is holding a pending `PreToolUse` hook request.
struct InlineApprovalBar: View {
    let approval: PendingApproval
    var onDarkSurface: Bool = false

    @Environment(\.colorScheme) private var colorScheme

    private var effectiveScheme: ColorScheme {
        onDarkSurface ? .dark : colorScheme
    }

    private var commandPrefix: String? {
        guard let cmd = approval.command?.trimmingCharacters(in: .whitespacesAndNewlines),
              !cmd.isEmpty else { return nil }
        let firstToken = cmd.split(whereSeparator: { $0.isWhitespace }).first.map(String.init)
        guard let firstToken, firstToken.count >= 2, firstToken.count <= 24 else { return nil }
        return firstToken
    }

    var body: some View {
        HStack(spacing: 6) {
            Button {
                ApprovalServer.shared.resolve(approvalId: approval.id, allow: true)
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "checkmark")
                        .font(.system(size: 9.5, weight: .bold))
                    Text("Allow")
                        .font(.system(size: 10.5, weight: .semibold))
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 10)
                .padding(.vertical, 4.5)
                .background(AgentStatus.done.color, in: Capsule())
            }
            .buttonStyle(.plain)

            Button {
                ApprovalServer.shared.resolve(approvalId: approval.id, allow: false)
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "xmark")
                        .font(.system(size: 9.5, weight: .bold))
                    Text("Deny")
                        .font(.system(size: 10.5, weight: .semibold))
                }
                .foregroundStyle(AgentStatus.error.textColor(for: effectiveScheme))
                .padding(.horizontal, 10)
                .padding(.vertical, 4.5)
                .background(AgentStatus.error.color.opacity(0.18), in: Capsule())
            }
            .buttonStyle(.plain)

            if let prefix = commandPrefix {
                Button {
                    ApprovalServer.shared.resolve(
                        approvalId: approval.id,
                        allow: true,
                        alwaysAllowPrefix: prefix
                    )
                } label: {
                    Text("Always `\(prefix)`")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(onDarkSurface ? Color.white.opacity(0.75) : Color.secondary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4.5)
                        .background(
                            (onDarkSurface ? Color.white : Color.primary).opacity(0.09),
                            in: Capsule()
                        )
                }
                .buttonStyle(.plain)
                .help("Allow and auto-approve future '\(prefix)' commands")
            }

            Spacer(minLength: 0)
        }
        .padding(.top, 2)
    }
}
