import SwiftUI
import AppKit
import VinkCore

struct SettingsView: View {
    @ObservedObject var monitor: SessionMonitor
    @ObservedObject var preferences: AppPreferences
    @ObservedObject private var updateChecker = UpdateChecker.shared

    @State private var copiedMessage: String?
    @State private var allowedPrefixesCount: Int = HookRuntimeSettings.load().allowedPrefixes.count

    private var availableTargets: [IslandDisplayTarget] {
        var list: [IslandDisplayTarget] = [.autoNotchFirst, .activeScreen]
        for screen in NSScreen.screens {
            let target = IslandDisplayTarget.named(screen.localizedName)
            if !list.contains(target) {
                list.append(target)
            }
        }
        return list
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                sectionCard(title: "HUD Mode & Displays") {
                    HStack {
                        Text("Style")
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Picker("", selection: $preferences.hudMode) {
                            ForEach(HudDisplayMode.allCases) { mode in
                                Text(mode.label).tag(mode)
                            }
                        }
                        .labelsHidden()
                        .pickerStyle(.menu)
                        .controlSize(.small)
                        .frame(width: 185)
                    }

                    Text(preferences.hudMode.shortDescription)
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)

                    if preferences.hudMode != .menuBarOnly {
                        Toggle("Auto-hide when idle", isOn: $preferences.autoHideWhenIdle)
                            .toggleStyle(.switch)
                            .controlSize(.small)
                    }

                    if preferences.showFloatingHud {
                        Divider()

                        Toggle("Show message previews on draggable HUD", isOn: $preferences.showPreviewsInFloatingHud)
                            .toggleStyle(.switch)
                            .controlSize(.small)

                        VStack(alignment: .leading, spacing: 5) {
                            Text("Snap draggable HUD to display (or drag it anywhere):")
                                .font(.system(size: 10.5))
                                .foregroundStyle(.secondary)

                            HStack(spacing: 6) {
                                ForEach(NSScreen.screens, id: \.localizedName) { screen in
                                    Button(screen.localizedName) {
                                        preferences.floatingSnapRequest.send((screenName: screen.localizedName, topRight: true))
                                    }
                                    .buttonStyle(.bordered)
                                    .controlSize(.small)
                                }
                            }
                        }
                    }

                    if preferences.showNotchIsland {
                        Divider()

                        Toggle("Auto-peek Notch on Needs Action & Done", isOn: $preferences.autoPeekOnAlert)
                            .toggleStyle(.switch)
                            .controlSize(.small)

                        HStack {
                            Text("Notch Display")
                                .font(.system(size: 11.5))
                                .foregroundStyle(.secondary)
                            Spacer()
                            Picker("", selection: $preferences.islandDisplayTarget) {
                                ForEach(availableTargets, id: \.self) { target in
                                    Text(target.displayLabel).tag(target)
                                }
                            }
                            .labelsHidden()
                            .pickerStyle(.menu)
                            .controlSize(.small)
                            .frame(width: 175)
                        }
                    }
                }

                sectionCard(title: "Connected Agents (Zero-Config)") {
                    let unconnectedDetected = monitor.integrationStatuses.filter { $0.isDetected && !$0.isConnected }
                    if !unconnectedDetected.isEmpty {
                        HStack {
                            Text("\(unconnectedDetected.count) detected agent\(unconnectedDetected.count == 1 ? "" : "s") ready to connect")
                                .font(.system(size: 11, weight: .medium))
                            Spacer()
                            Button("Connect All") {
                                monitor.connectAllDetected()
                            }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.small)
                        }
                        Divider()
                    }

                    ForEach(Array(monitor.integrationStatuses.enumerated()), id: \.element.id) { index, status in
                        if index > 0 {
                            Divider()
                        }
                        integrationRow(status)
                    }

                    Divider()

                    HStack {
                        Text("Custom scripts / other CLIs")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("Copy CLI Snippet") {
                            copyToClipboard(HookConfigManager.genericCLISnippet(), label: "CLI snippet copied")
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }

                    if let copiedMessage {
                        Text(copiedMessage)
                            .font(.system(size: 10.5))
                            .foregroundStyle(AgentStatus.done.color)
                    }
                }

                sectionCard(title: "Inline Approvals (Notch & HUD)") {
                    HStack {
                        Text("Approve in Vink")
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Picker("", selection: $preferences.inlineApprovalMode) {
                            ForEach(InlineApprovalMode.allCases) { mode in
                                Text(mode.displayName).tag(mode)
                            }
                        }
                        .labelsHidden()
                        .pickerStyle(.menu)
                        .controlSize(.small)
                        .frame(width: 175)
                    }

                    Text(preferences.inlineApprovalMode.description)
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)

                    if allowedPrefixesCount > 0 {
                        HStack {
                            Text("\(allowedPrefixesCount) always-allowed command prefix\(allowedPrefixesCount == 1 ? "" : "es")")
                                .font(.system(size: 10.5))
                                .foregroundStyle(.secondary)
                            Spacer()
                            Button("Reset") {
                                var rt = HookRuntimeSettings.load()
                                rt.allowedPrefixes = []
                                rt.save()
                                allowedPrefixesCount = 0
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.mini)
                        }
                    }
                }

                sectionCard(title: "General & Updates") {
                    Toggle("Launch at login", isOn: $preferences.launchAtLogin)
                        .toggleStyle(.switch)
                        .controlSize(.small)

                    Toggle("Keep Mac awake while agents run", isOn: $preferences.keepAwakeWhileRunning)
                        .toggleStyle(.switch)
                        .controlSize(.small)

                    Toggle("Global shortcut (⌥⌘V) — Jump to waiting agent", isOn: $preferences.enableGlobalHotkey)
                        .toggleStyle(.switch)
                        .controlSize(.small)

                    Divider()

                    Toggle("Check for updates automatically", isOn: $preferences.autoCheckUpdates)
                        .toggleStyle(.switch)
                        .controlSize(.small)

                    HStack(spacing: 8) {
                        if let update = updateChecker.availableUpdate {
                            Button(updateChecker.isDownloading ? "Downloading…" : "Download v\(update.version)") {
                                updateChecker.downloadAndOpenDMG()
                            }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.small)
                            .disabled(updateChecker.isDownloading)
                        } else {
                            Button(updateChecker.isChecking ? "Checking…" : "Check for Updates") {
                                updateChecker.checkNow(userInitiated: true)
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .disabled(updateChecker.isChecking)
                        }

                        if let statusMsg = updateChecker.lastStatusMessage {
                            Text(statusMsg)
                                .font(.system(size: 10.5))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                }

                sectionCard(title: "Notifications & Sound") {
                    Toggle("macOS notifications", isOn: $preferences.enableNotifications)
                        .toggleStyle(.switch)
                        .controlSize(.small)

                    Toggle("Subtle sound alerts", isOn: $preferences.enableSounds)
                        .toggleStyle(.switch)
                        .controlSize(.small)

                    Toggle("Alert on Needs Action", isOn: $preferences.notifyOnNeedsAction)
                        .toggleStyle(.switch)
                        .controlSize(.small)

                    Toggle("Alert on Done", isOn: $preferences.notifyOnDone)
                        .toggleStyle(.switch)
                        .controlSize(.small)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxHeight: 430)
        .onAppear {
            monitor.refreshIntegrationStatuses()
            allowedPrefixesCount = HookRuntimeSettings.load().allowedPrefixes.count
        }
    }

    private func integrationRow(_ status: AgentIntegrationStatus) -> some View {
        HStack(spacing: 8) {
            Circle()
                .fill(status.isConnected ? AgentStatus.done.color : (status.isDetected ? AgentStatus.needsAction.color : Color.secondary.opacity(0.35)))
                .frame(width: 7, height: 7)

            VStack(alignment: .leading, spacing: 1.5) {
                HStack(spacing: 5) {
                    Text(status.kind.displayName)
                        .font(.system(size: 12, weight: .semibold))

                    if status.isConnected {
                        Text("Connected")
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(AgentStatus.done.color)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(AgentStatus.done.color.opacity(0.14), in: Capsule())
                    } else if status.isDetected {
                        Text("Detected")
                            .font(.system(size: 9.5, weight: .medium))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(Color.primary.opacity(0.07), in: Capsule())
                    }
                }

                Text(status.kind.subtitle)
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 4)

            if status.isConnected {
                Button("Disconnect") {
                    monitor.disconnectIntegration(status.kind)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            } else {
                Button("Connect") {
                    monitor.connectIntegration(status.kind)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
            }
        }
    }

    private func sectionCard<Content: View>(title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(.secondary)
                .textCase(.uppercase)

            VStack(alignment: .leading, spacing: 8) {
                content()
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(Color.primary.opacity(0.035))
                    .overlay(
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.06), lineWidth: 1)
                    )
            )
        }
    }

    private func copyToClipboard(_ text: String, label: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        copiedMessage = label
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
            if copiedMessage == label {
                copiedMessage = nil
            }
        }
    }
}
