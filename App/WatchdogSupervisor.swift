import DimCore
import Foundation

/// Starts and keeps alive the `gloaming-watchdog` helper (Contents/MacOS).
///
/// The helper's stdin is a pipe whose write end only this process holds:
/// - a heartbeat byte about once a second from the main-thread tick loop,
/// - `WatchdogPolicy.quitToken` just before a clean exit,
/// - EOF (pipe closed by the kernel) if this process dies any other way.
@MainActor
final class WatchdogSupervisor {
    private var process: Process?
    private var pipe: Pipe?
    private var lastHeartbeat: TimeInterval = 0
    private var restarts: [Date] = []
    private var shuttingDown = false
    private let journalURL: URL
    private let log: EventLog

    static let heartbeatToken = "H"

    init(journalURL: URL, log: EventLog) {
        self.journalURL = journalURL
        self.log = log
    }

    func start() {
        guard !shuttingDown, process == nil else { return }
        guard let exe = Bundle.main.url(forAuxiliaryExecutable: "gloaming-watchdog") else {
            log.log("watchdog: helper executable missing from bundle")
            return
        }
        let pipe = Pipe()
        let p = Process()
        p.executableURL = exe
        p.arguments = [
            "--parent-pid", String(getpid()),
            "--journal", journalURL.path,
            "--app", Bundle.main.bundleURL.path,
        ]
        p.standardInput = pipe
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        p.terminationHandler = { [weak self] proc in
            let status = proc.terminationStatus
            Task { @MainActor in self?.helperExited(status: status) }
        }
        do {
            try p.run()
            // Our copy of the read end isn't needed; keeping it open would
            // stop the helper ever seeing EOF from its side's perspective.
            try? pipe.fileHandleForReading.close()
            process = p
            self.pipe = pipe
            log.log("watchdog: started pid \(p.processIdentifier)")
        } catch {
            log.log("watchdog: failed to start: \(error)")
        }
    }

    /// Called from every tick; sends at most one heartbeat a second.
    func heartbeat() {
        let now = ProcessInfo.processInfo.systemUptime
        guard now - lastHeartbeat >= 1 else { return }
        lastHeartbeat = now
        write(Self.heartbeatToken)
    }

    /// Tells the helper this is a clean exit, so it neither restores nor relaunches.
    func signalCleanQuit() {
        shuttingDown = true
        write(WatchdogPolicy.quitToken)
        try? pipe?.fileHandleForWriting.close()
    }

    private func write(_ token: String) {
        guard let handle = pipe?.fileHandleForWriting else { return }
        do {
            try handle.write(contentsOf: Data(token.utf8))
        } catch {
            // Helper gone; terminationHandler will restart it.
        }
    }

    private func helperExited(status: Int32) {
        process = nil
        pipe = nil
        guard !shuttingDown else { return }
        let now = Date()
        restarts = restarts.filter { now.timeIntervalSince($0) < 600 } + [now]
        guard restarts.count <= 5 else {
            log.log("watchdog: exited \(status) too often; not restarting")
            return
        }
        log.log("watchdog: exited \(status); restarting")
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
            MainActor.assumeIsolated { self?.start() }
        }
    }
}
