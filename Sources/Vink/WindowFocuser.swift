import Foundation
import AppKit
import VinkCore

/// Focuses not only the hosting macOS app, but the exact window, Terminal/iTerm2 tab,
/// or tmux pane matching the session's workspace, title, or TTY.
enum WindowFocuser {
    @MainActor
    static func focus(session: AgentSession) {
        // 1. If running inside tmux, switch to the exact tmux window & pane first
        if let pane = session.tmuxPane, !pane.isEmpty {
            selectTmuxPane(pane)
        }

        guard let bundleId = session.resolvedBundleId else {
            if let path = session.workspacePath, !path.isEmpty {
                NSWorkspace.shared.open(URL(fileURLWithPath: path))
            }
            return
        }

        // 2. Match exact tab for Terminal.app or iTerm2
        let matchHint = windowMatchHint(for: session)
        if bundleId == "com.apple.Terminal" {
            focusTerminalTab(tty: session.ttyPath, hint: matchHint)
            activateApp(bundleId: bundleId)
            return
        }
        if bundleId == "com.googlecode.iterm2" {
            focusITermTab(tty: session.ttyPath, hint: matchHint)
            activateApp(bundleId: bundleId)
            return
        }

        // 3. Activate the target app first, then raise the exact matching window (e.g. multi-window IDE/Cursor/VS Code)
        let appName = activateApp(bundleId: bundleId)
        if let appName, let hint = matchHint, !hint.isEmpty {
            raiseMatchingWindow(appName: appName, titleSubstring: hint)
        }
    }

    @MainActor
    @discardableResult
    private static func activateApp(bundleId: String) -> String? {
        if let running = NSWorkspace.shared.runningApplications.first(where: { $0.bundleIdentifier == bundleId }) {
            running.unhide()
            running.activate(options: [.activateAllWindows])
            return running.localizedName
        }
        if let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleId) {
            let config = NSWorkspace.OpenConfiguration()
            config.activates = true
            NSWorkspace.shared.openApplication(at: appURL, configuration: config)
            return appURL.deletingPathExtension().lastPathComponent
        }
        return nil
    }

    private static func windowMatchHint(for session: AgentSession) -> String? {
        if let ws = session.workspacePath, !ws.isEmpty {
            let name = URL(fileURLWithPath: ws).lastPathComponent
            if !name.isEmpty && name != "/" { return name }
        }
        let ignored: Set<String> = ["General Chat", "Session", "Antigravity", "Claude Code", "Codex", "Cursor"]
        if !session.title.isEmpty && !ignored.contains(session.title) {
            return session.title
        }
        return nil
    }

    private static func selectTmuxPane(_ pane: String) {
        DispatchQueue.global(qos: .userInitiated).async {
            for tmuxPath in ["/opt/homebrew/bin/tmux", "/usr/local/bin/tmux", "/usr/bin/tmux"] {
                if FileManager.default.isExecutableFile(atPath: tmuxPath) {
                    runSilent(executable: tmuxPath, args: ["select-window", "-t", pane])
                    runSilent(executable: tmuxPath, args: ["select-pane", "-t", pane])
                    return
                }
            }
        }
    }

    private static func focusTerminalTab(tty: String?, hint: String?) {
        let escapedTTY = escapeAppleScript(tty ?? "")
        let escapedHint = escapeAppleScript(hint ?? "")
        guard !escapedTTY.isEmpty || !escapedHint.isEmpty else { return }

        let script = """
        tell application "Terminal"
            repeat with w in windows
                repeat with t in tabs of w
                    set matched to false
                    if "\(escapedTTY)" is not "" and (tty of t as string) is "\(escapedTTY)" then
                        set matched to true
                    else if "\(escapedHint)" is not "" and (custom title of t as string) contains "\(escapedHint)" then
                        set matched to true
                    end if
                    if matched then
                        set selected of t to true
                        set index of w to 1
                        activate
                        return
                    end if
                end repeat
            end repeat
        end tell
        """
        runAppleScriptAsync(script)
    }

    private static func focusITermTab(tty: String?, hint: String?) {
        let escapedTTY = escapeAppleScript(tty ?? "")
        let escapedHint = escapeAppleScript(hint ?? "")
        guard !escapedTTY.isEmpty || !escapedHint.isEmpty else { return }

        let script = """
        tell application "iTerm2"
            repeat with w in windows
                repeat with t in tabs of w
                    repeat with s in sessions of t
                        set matched to false
                        if "\(escapedTTY)" is not "" and (tty of s as string) is "\(escapedTTY)" then
                            set matched to true
                        else if "\(escapedHint)" is not "" and (name of s as string) contains "\(escapedHint)" then
                            set matched to true
                        end if
                        if matched then
                            select t
                            select s
                            select w
                            activate
                            return
                        end if
                    end repeat
                end repeat
            end repeat
        end tell
        """
        runAppleScriptAsync(script)
    }

    private static func raiseMatchingWindow(appName: String, titleSubstring: String) {
        let escapedApp = escapeAppleScript(appName)
        let escapedSub = escapeAppleScript(titleSubstring)

        let script = """
        tell application "System Events"
            if exists process "\(escapedApp)" then
                tell process "\(escapedApp)"
                    repeat with w in windows
                        try
                            if (name of w as string) contains "\(escapedSub)" then
                                perform action "AXRaise" of w
                                set frontmost to true
                                return
                            end if
                        end try
                    end repeat
                end tell
            end if
        end tell
        """
        runAppleScriptAsync(script)
    }

    private static func runAppleScriptAsync(_ script: String) {
        DispatchQueue.global(qos: .userInitiated).async {
            runSilent(executable: "/usr/bin/osascript", args: ["-e", script])
        }
    }

    private static func runSilent(executable: String, args: [String]) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: executable)
        p.arguments = args
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        try? p.run()
        p.waitUntilExit()
    }

    private static func escapeAppleScript(_ value: String) -> String {
        value
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
    }
}
