import Foundation
import Darwin
import Combine
import VinkCore

/// Lightweight local Unix domain socket server (`~/.vink/approval.sock`) that receives
/// blocking `PreToolUse` approval requests from `vink-hook`, surfaces inline Allow / Deny
/// buttons in Vink's Notch & HUD, and sends the user's decision back to the hook immediately.
@MainActor
final class ApprovalServer: ObservableObject {
    static let shared = ApprovalServer()

    @Published private(set) var pendingBySessionId: [String: PendingApproval] = [:]

    private var serverFD: Int32 = -1
    private var acceptQueue = DispatchQueue(label: "com.vink.approval.server", qos: .userInteractive)
    private var openClientFDs: [String: Int32] = [:] // approvalId -> client socket fd
    private var timeoutWorkItems: [String: DispatchWorkItem] = [:]
    private var isRunning = false

    private init() {}

    func start() {
        guard !isRunning else { return }
        let sockPath = VinkPaths.approvalSocketPath
        try? FileManager.default.createDirectory(at: VinkPaths.baseDirectory, withIntermediateDirectories: true)
        unlink(sockPath)

        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { return }

        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
        let pathBytes = Array(sockPath.utf8)
        let maxLen = MemoryLayout.size(ofValue: addr.sun_path) - 1
        guard pathBytes.count <= maxLen else {
            close(fd)
            return
        }
        withUnsafeMutablePointer(to: &addr.sun_path.0) { ptr in
            for (i, b) in pathBytes.enumerated() {
                ptr[i] = CChar(bitPattern: b)
            }
            ptr[pathBytes.count] = 0
        }

        let bindResult = withUnsafePointer(to: &addr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockPtr in
                bind(fd, sockPtr, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        guard bindResult == 0, listen(fd, 16) == 0 else {
            close(fd)
            return
        }

        // Restrict socket permissions to owner only (0600)
        chmod(sockPath, 0o600)

        self.serverFD = fd
        self.isRunning = true

        acceptQueue.async { [weak self] in
            self?.acceptLoop(listenFD: fd)
        }
    }

    func stop() {
        isRunning = false
        for (_, clientFD) in openClientFDs {
            replyAndClose(fd: clientFD, decision: "allow", reason: "Vink closing")
        }
        openClientFDs.removeAll()
        pendingBySessionId.removeAll()
        if serverFD >= 0 {
            close(serverFD)
            serverFD = -1
        }
        unlink(VinkPaths.approvalSocketPath)
    }

    func pendingApproval(for sessionId: String) -> PendingApproval? {
        pendingBySessionId[sessionId]
    }

    func resolve(approvalId: String, allow: Bool, alwaysAllowPrefix: String? = nil) {
        if let prefix = alwaysAllowPrefix, allow {
            var settings = HookRuntimeSettings.load()
            if !settings.allowedPrefixes.contains(prefix) {
                settings.allowedPrefixes.append(prefix)
                settings.save()
            }
        }

        timeoutWorkItems[approvalId]?.cancel()
        timeoutWorkItems.removeValue(forKey: approvalId)

        let removedSessionId = pendingBySessionId.first(where: { $0.value.id == approvalId })?.key
        if let sid = removedSessionId {
            pendingBySessionId.removeValue(forKey: sid)
            // Immediately flip UI session back to running while hook resumes
            if var session = SessionStorage.read(id: sid) {
                session.status = .running
                session.actionReason = allow ? nil : "Denied in Vink"
                session.updatedAt = Date()
                try? SessionStorage.write(session, notify: true)
            }
        }

        if let clientFD = openClientFDs.removeValue(forKey: approvalId) {
            let decision = allow ? "allow" : "deny"
            let reason = allow ? "" : "Denied from Vink"
            acceptQueue.async {
                self.replyAndClose(fd: clientFD, decision: decision, reason: reason)
            }
        }
    }

    // MARK: - Socket Handling

    private nonisolated func acceptLoop(listenFD: Int32) {
        while true {
            var clientAddr = sockaddr_un()
            var len = socklen_t(MemoryLayout<sockaddr_un>.size)
            let clientFD = withUnsafeMutablePointer(to: &clientAddr) { ptr in
                ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockPtr in
                    accept(listenFD, sockPtr, &len)
                }
            }
            if clientFD < 0 {
                if errno == EINTR { continue }
                break
            }

            // Read request line on utility queue so accept loop never blocks
            DispatchQueue.global(qos: .userInteractive).async { [weak self] in
                self?.handleClientConnection(clientFD)
            }
        }
    }

    private nonisolated func handleClientConnection(_ clientFD: Int32) {
        // Set 2s read timeout so a broken client cannot stall the thread
        var tv = timeval(tv_sec: 2, tv_usec: 0)
        setsockopt(clientFD, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))

        var buffer = [UInt8](repeating: 0, count: 16_384)
        var data = Data()
        while data.count < 65_536 {
            let n = recv(clientFD, &buffer, buffer.count, 0)
            if n <= 0 { break }
            data.append(contentsOf: buffer[0..<n])
            if data.contains(UInt8(ascii: "\n")) { break }
        }

        guard let line = String(data: data, encoding: .utf8)?
            .components(separatedBy: .newlines).first,
              let lineData = line.data(using: .utf8),
              let request = try? JSONDecoder().decode(PendingApproval.self, from: lineData) else {
            replyAndClose(fd: clientFD, decision: "allow", reason: "")
            return
        }

        Task { @MainActor [weak self] in
            guard let self else {
                self?.replyAndClose(fd: clientFD, decision: "allow", reason: "")
                return
            }
            self.registerPendingApproval(request, clientFD: clientFD)
        }
    }

    private func registerPendingApproval(_ request: PendingApproval, clientFD: Int32) {
        openClientFDs[request.id] = clientFD
        pendingBySessionId[request.sessionId] = request

        // Auto-release safely after 52s (before the 60s hook timeout) so agent isn't hard-killed
        let work = DispatchWorkItem { [weak self] in
            Task { @MainActor in
                guard let self, self.openClientFDs[request.id] != nil else { return }
                self.resolve(approvalId: request.id, allow: true)
            }
        }
        timeoutWorkItems[request.id] = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 52, execute: work)

        SessionMonitor.shared.reloadSessions()
    }

    private nonisolated func replyAndClose(fd: Int32, decision: String, reason: String) {
        let payload: [String: String] = ["decision": decision, "reason": reason]
        if let json = try? JSONSerialization.data(withJSONObject: payload),
           var str = String(data: json, encoding: .utf8) {
            str.append("\n")
            _ = str.withCString { cstr in
                send(fd, cstr, strlen(cstr), 0)
            }
        }
        close(fd)
    }
}
