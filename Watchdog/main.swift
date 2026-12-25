import DimCore
import DimSystem
import Foundation

// gloaming-watchdog: a tiny helper the app starts at launch.
//
// It restores the screen brightness if the app dies (crash, kill -9) or
// hangs while the screen is dimmed, then relaunches the app. See
// WatchdogSupervisor (app side) and WatchdogPolicy/HangDetector (DimCore).
//
// Usage: gloaming-watchdog --parent-pid PID --journal PATH --app PATH
//
// Everything runs on the main queue.

@MainActor
final class Watchdog {
    let log = UnifiedLog(subsystem: "com.wwarby.gloaming", category: "watchdog")
    let parentPID: pid_t
    let appPath: String
    let journal: FileJournal
    let relaunchLog: URL
    var hang = HangDetector(now: ProcessInfo.processInfo.systemUptime)
    var sawQuitToken = false
    var beingTerminated = false
    var finished = false
    var sources: [DispatchSourceProtocol] = []

    init(parentPID: pid_t, journalPath: String, appPath: String) {
        self.parentPID = parentPID
        self.appPath = appPath
        let url = URL(fileURLWithPath: journalPath)
        journal = FileJournal(url: url, log: log)
        relaunchLog = url.deletingLastPathComponent().appendingPathComponent("watchdog-relaunches.json")
    }

    var uptime: TimeInterval { ProcessInfo.processInfo.systemUptime }

    func run() {
        watchPipe()
        watchSignals()
        watchTimer()
        log.log("watching pid \(parentPID)")
    }

    // Pipe from the app: heartbeats, the quit token, then EOF when it's gone.
    private func watchPipe() {
        FileHandle.standardInput.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            if data.isEmpty { handle.readabilityHandler = nil }
            DispatchQueue.main.async {
                MainActor.assumeIsolated { self?.received(data) }
            }
        }
    }

    private func received(_ data: Data) {
        if data.isEmpty {
            parentGone()
            return
        }
        if String(decoding: data, as: UTF8.self).contains(WatchdogPolicy.quitToken) { sawQuitToken = true }
        hang.heartbeat(at: uptime)
    }

    // SIGTERM to us (logout, `killall`): give the app a moment to quit
    // cleanly, then act on whatever happened without relaunching.
    private func watchSignals() {
        for sig in [SIGTERM, SIGINT, SIGHUP] {
            signal(sig, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: sig, queue: .main)
            source.setEventHandler { [weak self] in
                MainActor.assumeIsolated { self?.terminated() }
            }
            source.resume()
            sources.append(source)
        }
    }

    private func terminated() {
        beingTerminated = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                // App still alive: it restarts us if needed; just go.
                if kill(self.parentPID, 0) == 0 { exit(0) }
                self.parentGone()
            }
        }
    }

    // Once a second: is the app hung while dimmed, or gone without EOF?
    private func watchTimer() {
        let timer = DispatchSource.makeTimerSource(queue: .main)
        timer.schedule(deadline: .now() + 1, repeating: 1)
        timer.setEventHandler { [weak self] in
            MainActor.assumeIsolated { self?.check() }
        }
        timer.resume()
        sources.append(timer)
    }

    private func check() {
        if kill(parentPID, 0) != 0 && errno == ESRCH {
            parentGone()
            return
        }
        let dimmed = journal.load() != nil
        guard hang.isHung(now: uptime, dimmed: dimmed) else { return }
        log.log("app unresponsive for \(Int(HangDetector.timeout)) s while dimmed")
        restoreBrightness(reason: "app hung")
        // Killing it makes WindowServer revert its gamma tables and closes
        // the pipe, so parentGone() relaunches it.
        kill(parentPID, SIGKILL)
        hang.heartbeat(at: uptime)
    }

    private func parentGone() {
        guard !finished else { return }
        finished = true
        let action = WatchdogPolicy.onParentExit(cleanQuit: sawQuitToken, beingTerminated: beingTerminated,
                                                 recentRelaunches: recentRelaunches().count)
        switch action {
        case .none:
            log.log("app quit cleanly")
            wakeMonitors(timeout: MonitorPowerRunner.unhurriedWake)
        case .restore(let relaunch):
            restoreBrightness(reason: "app exited unexpectedly")
            // A relaunched app carries on waking them, so don't hold it up.
            wakeMonitors(timeout: relaunch ? 3 : MonitorPowerRunner.unhurriedWake)
            if relaunch { relaunchApp() } else { log.log("not relaunching") }
        }
        exit(0)
    }

    private func restoreBrightness(reason: String) {
        guard let record = journal.load() else {
            log.log("\(reason): nothing to restore")
            return
        }
        let n = Restorer.restore(record, using: SystemDisplays(log: log), log: log)
        journal.clear()
        log.log("\(reason): restored brightness on \(n) display(s)")
    }

    /// Wakes monitors the app left in standby. Instant when there are none.
    private func wakeMonitors(timeout: TimeInterval) {
        let store = FileMonitorStore(url: FileMonitorStore.url(besideJournal: journal.url), log: log)
        guard !store.load().asleep.isEmpty else { return }
        MonitorPowerRunner(power: MonitorPower(bus: DDCBus(log: log), store: store, log: log), clock: SystemClock())
            .wakeAndWait(timeout: timeout, untilSettled: true)
    }

    private func recentRelaunches() -> [Date] {
        guard let data = try? Data(contentsOf: relaunchLog),
              let dates = try? JSONDecoder().decode([Date].self, from: data) else { return [] }
        return dates.filter { Date().timeIntervalSince($0) < WatchdogPolicy.relaunchWindow }
    }

    private func relaunchApp() {
        try? JSONEncoder().encode(recentRelaunches() + [Date()]).write(to: relaunchLog, options: .atomic)
        let relauncher = Relauncher(isRunning: { self.anotherCopyIsRunning() }, launch: { self.openApp() },
                                    wait: { Thread.sleep(forTimeInterval: $0) })
        if let attempts = relauncher.run() {
            log.log("relaunched app after \(attempts) attempt(s)")
        } else {
            log.log("relaunch failed: gave up after \(Relauncher.maxAttempts) attempts")
        }
    }

    private func openApp() {
        let open = Process()
        open.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        open.arguments = ["-g", appPath, "--args", "--relaunched-by-watchdog"]
        do {
            try open.run()
            open.waitUntilExit()
            if open.terminationStatus != 0 { log.log("open exit \(open.terminationStatus)") }
        } catch {
            log.log("open failed: \(error)")
        }
    }

    /// Asks the kernel rather than Launch Services, which can still list the
    /// dead copy. The path is built by hand because this helper lives inside
    /// the app's bundle, so Bundle's executablePath can be the helper itself.
    private func anotherCopyIsRunning() -> Bool {
        guard let name = Bundle(path: appPath)?.object(forInfoDictionaryKey: "CFBundleExecutable") as? String,
              let executable = Self.realPath("\(appPath)/Contents/MacOS/\(name)") else { return false }
        var pids = [pid_t](repeating: 0, count: Int(proc_listallpids(nil, 0)) + 64)
        let count = proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.stride))
        return pids.prefix(Int(max(0, count))).contains { pid in
            guard pid > 0, pid != parentPID else { return false }
            var buffer = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
            guard proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0 else { return false }
            return Self.realPath(String(cString: buffer)) == executable
        }
    }

    private static func realPath(_ path: String) -> String? {
        guard let resolved = realpath(path, nil) else { return nil }
        defer { free(resolved) }
        return String(cString: resolved)
    }
}

func argument(_ name: String) -> String? {
    let args = CommandLine.arguments
    guard let i = args.firstIndex(of: name), i + 1 < args.count else { return nil }
    return args[i + 1]
}

guard let parent = argument("--parent-pid").flatMap({ pid_t($0) }),
      let journalPath = argument("--journal"), let appPath = argument("--app") else {
    FileHandle.standardError.write(Data("usage: gloaming-watchdog --parent-pid PID --journal PATH --app PATH\n".utf8))
    exit(2)
}

let watchdog = Watchdog(parentPID: parent, journalPath: journalPath, appPath: appPath)
watchdog.run()
dispatchMain()
