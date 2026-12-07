import AppKit
import Combine
import DimCore
import DimSystem
import ServiceManagement

/// Owns the engine and everything around it: settings persistence, the tick
/// loop, power assertions, system notifications, signals and the watchdog.
@MainActor
final class AppController: ObservableObject {
    static let bundleID = Bundle.main.bundleIdentifier ?? "com.wwarby.gloaming"
    static let repoURL = URL(string: "https://github.com/wwarby/gloaming")!
    private static let settingsKey = "settings.v1"
    private static let loginItemSetupKey = "loginItemSetUp"

    @Published private(set) var phase: DimEngine.Phase = .watching
    @Published private(set) var isPaused = false
    @Published private(set) var keepAwakeActive = false
    @Published private(set) var launchAtLogin = false
    @Published private(set) var hardwareMonitorRunning = false
    @Published var settings: DimSettings {
        didSet {
            guard settings != oldValue else { return }
            engine.settings = settings
            save()
            applySettings()
            engine.tick()
            refresh()
        }
    }

    let log = UnifiedLog(subsystem: AppController.bundleID, category: "app")
    let journal: FileJournal
    let engine: DimEngine
    private let displays: SystemDisplays
    private let hardwareMonitor: HardwareInputMonitor
    private let keepAwake: KeepAwake
    private let watchdog: WatchdogSupervisor
    private var tickTask: Task<Void, Never>?
    private var signalSources: [DispatchSourceSignal] = []
    private var observers: [NSObjectProtocol] = []
    private var started = false
    private var stopped = false

    init() {
        let journalURL = FileJournal.defaultURL(bundleID: Self.bundleID)
        let settings = Self.loadSettings()
        self.settings = settings
        journal = FileJournal(url: journalURL, log: log)
        displays = SystemDisplays(log: log)
        hardwareMonitor = HardwareInputMonitor(log: log)
        keepAwake = KeepAwake(reason: "Gloaming keeps the Mac awake for unattended work", log: log)
        watchdog = WatchdogSupervisor(journalURL: journalURL, log: log)
        engine = DimEngine(settings: settings, clock: SystemClock(),
                           idleSource: SystemIdleSource(hardwareMonitor: hardwareMonitor),
                           displays: displays, journal: journal, log: log)
    }

    // MARK: - Lifecycle

    func start() {
        guard !started else { return }
        started = true
        // A write to the watchdog pipe after the helper died must not kill us.
        signal(SIGPIPE, SIG_IGN)
        log.log("launch \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?") displayServices=\(displays.hasDisplayServices)")

        engine.recoverFromPreviousRun()
        installSignalHandlers()
        installObservers()
        setUpLoginItemOnFirstLaunch()
        applySettings()
        watchdog.start()
        startTickLoop()
        refresh()
    }

    /// Restores brightness and releases everything. Safe to call twice.
    func shutdown(reason: String) {
        guard !stopped else { return }
        stopped = true
        tickTask?.cancel()
        engine.restoreNow(reason: reason)
        hardwareMonitor.stop()
        keepAwake.set(false)
        watchdog.signalCleanQuit()
    }

    static func anotherInstanceIsRunning() -> Bool {
        let me = ProcessInfo.processInfo.processIdentifier
        return NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
            .contains { $0.processIdentifier != me && !$0.isTerminated }
    }

    // MARK: - Menu actions

    func dimNow() { engine.dimNow(); refresh() }
    func pause(for duration: TimeInterval?) { engine.pause(for: duration); refresh() }
    func resume() { engine.resume(); refresh() }

    func setLaunchAtLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            log.log("launch at login \(on): \(error)")
        }
        refresh()
    }

    func requestInputMonitoring() {
        if !HardwareInputMonitor.requestPermission() {
            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent")!)
        }
        applySettings()
        refresh()
    }

    var needsInputMonitoringPermission: Bool {
        settings.ignoreSyntheticInput && !hardwareMonitorRunning
    }

    // MARK: - Status

    var iconName: String {
        if !settings.dimmingEnabled { return "moon" }
        if isPaused { return "moon.zzz" }
        return "moon.fill"
    }

    var statusText: String {
        switch phase {
        case .off:
            if !settings.dimmingEnabled { return "Dimming is off" }
            return isPaused ? pausedText : "Dimming is off"
        case .watching:
            return "Dims after \(Format.duration(settings.dimDelay)) idle"
        case .dimming, .dimmed:
            return "Dimmed"
        case .blacking, .black:
            return "Screen black"
        }
    }

    private var pausedText: String {
        guard let until = engine.pausedUntil, until.isFinite else { return "Paused until resumed" }
        let remaining = until - ProcessInfo.processInfo.systemUptime
        return "Paused for \(Format.duration(max(60, remaining)))"
    }

    // MARK: - Internals

    private func startTickLoop() {
        tickTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                self.engine.tick()
                self.watchdog.heartbeat()
                self.retryHardwareMonitorIfNeeded()
                if self.engine.phase != self.phase || self.engine.isPaused != self.isPaused { self.refresh() }
                let interval = self.engine.preferredTickInterval
                try? await Task.sleep(for: .seconds(interval))
            }
        }
    }

    private var lastMonitorRetry: TimeInterval = 0

    /// Input Monitoring may be granted while we run; pick it up without a relaunch.
    private func retryHardwareMonitorIfNeeded() {
        guard settings.ignoreSyntheticInput, !hardwareMonitor.isRunning else { return }
        let now = ProcessInfo.processInfo.systemUptime
        guard now - lastMonitorRetry >= 5 else { return }
        lastMonitorRetry = now
        if hardwareMonitor.start() { refresh() }
    }

    private func applySettings() {
        keepAwake.set(settings.keepAwake)
        if settings.ignoreSyntheticInput {
            hardwareMonitor.start()
        } else {
            hardwareMonitor.stop()
        }
    }

    private func refresh() {
        phase = engine.phase
        isPaused = engine.isPaused
        keepAwakeActive = keepAwake.isActive
        launchAtLogin = SMAppService.mainApp.status == .enabled
        hardwareMonitorRunning = hardwareMonitor.isRunning
    }

    private func setUpLoginItemOnFirstLaunch() {
        let defaults = UserDefaults.standard
        guard !defaults.bool(forKey: Self.loginItemSetupKey) else { return }
        defaults.set(true, forKey: Self.loginItemSetupKey)
        setLaunchAtLogin(true)
        if settings.ignoreSyntheticInput && !HardwareInputMonitor.hasPermission {
            HardwareInputMonitor.requestPermission()
        }
    }

    private func installSignalHandlers() {
        for sig in [SIGTERM, SIGINT, SIGHUP] {
            signal(sig, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: sig, queue: .main)
            source.setEventHandler { [weak self] in
                MainActor.assumeIsolated {
                    self?.shutdown(reason: "signal \(sig)")
                    exit(0)
                }
            }
            source.resume()
            signalSources.append(source)
        }
    }

    private func installObservers() {
        let ws = NSWorkspace.shared.notificationCenter
        observers.append(ws.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.engine.systemWillSleep(); self?.refresh() }
        })
        observers.append(ws.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.engine.systemDidWake(); self?.refresh() }
        })
        // Switching user or logging out: put the screen back for the next session.
        observers.append(ws.addObserver(forName: NSWorkspace.sessionDidResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.engine.systemWillSleep() }
        })
        observers.append(ws.addObserver(forName: NSWorkspace.sessionDidBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.engine.systemDidWake() }
        })
        observers.append(NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.engine.displaysChanged() }
        })
    }

    private static func loadSettings() -> DimSettings {
        guard let data = UserDefaults.standard.data(forKey: settingsKey),
              let s = try? JSONDecoder().decode(DimSettings.self, from: data) else { return DimSettings() }
        return s.sanitized()
    }

    private func save() {
        if let data = try? JSONEncoder().encode(settings) {
            UserDefaults.standard.set(data, forKey: Self.settingsKey)
        }
    }
}

enum Format {
    static func duration(_ seconds: TimeInterval) -> String {
        let s = Int(seconds.rounded())
        if s < 60 { return "\(s) s" }
        let m = s / 60
        if m < 60 { return "\(m) min" }
        let h = m / 60, rem = m % 60
        return rem == 0 ? "\(h) h" : "\(h) h \(rem) min"
    }

    static func percent(_ v: Double) -> String { "\(Int((v * 100).rounded()))%" }
}
