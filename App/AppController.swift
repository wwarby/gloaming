import AppKit
import Combine
import DimCore
import DimSystem
import ServiceManagement

/// Owns the engine and everything around it: settings persistence, the tick
/// loop, power assertions, system notifications, signals and the watchdog.
@MainActor
final class AppController: ObservableObject {
    nonisolated static let bundleID = Bundle.main.bundleIdentifier ?? "com.wwarby.gloaming"
    static let repoURL = URL(string: "https://github.com/wwarby/gloaming")!
    /// Best-endeavours issue reports; there is no other support channel.
    static let issuesURL = repoURL.appending(path: "issues")
    /// Below the watchdog's hang timeout.
    private static let monitorWakeWait: TimeInterval = 3
    private static let settingsKey = "settings.v1"
    private static let loginItemSetupKey = "loginItemSetUp"

    @Published private(set) var phase: DimEngine.Phase = .watching
    @Published private(set) var isPaused = false
    @Published private(set) var keepAwakeActive = false
    @Published private(set) var launchAtLogin = false
    @Published private(set) var hardwareMonitorRunning = false
    /// The language chosen for Gloaming, nil when it follows the Mac.
    @Published private(set) var languageCode: String?
    @Published private(set) var text: Localizer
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
    private let monitorPower: MonitorPowerRunner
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
        languageCode = LanguageChoice.current
        text = LanguageChoice.localizer()
        journal = FileJournal(url: journalURL, log: log)
        displays = SystemDisplays(log: log)
        monitorPower = MonitorPowerRunner(
            power: MonitorPower(bus: DDCBus(log: log),
                                store: FileMonitorStore(url: FileMonitorStore.url(besideJournal: journalURL), log: log),
                                log: log),
            clock: SystemClock())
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
        monitorPower.refresh()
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
        // The watchdog finishes the job if a monitor needs longer.
        monitorPower.wakeAndWait(timeout: Self.monitorWakeWait)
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

    func setLanguage(_ code: String?) {
        LanguageChoice.current = code
        languageCode = LanguageChoice.current
        text = LanguageChoice.localizer()
    }

    // MARK: - Status

    var iconName: String {
        if !settings.dimmingEnabled { return "moon" }
        if isPaused { return "moon.zzz" }
        return "moon.fill"
    }

    var statusText: String {
        let remaining = engine.pausedUntil.map { $0 - ProcessInfo.processInfo.systemUptime }
        return StatusText.describe(phase: phase, settings: settings, pauseRemaining: isPaused ? remaining : nil, text: text)
    }

    // MARK: - Internals

    private func startTickLoop() {
        tickTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                self.engine.tick()
                self.syncMonitorPower()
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

    /// Monitors go into standby only once the picture is fully black.
    private func syncMonitorPower() {
        monitorPower.setStandby(engine.phase == .black)
    }

    private func refresh() {
        syncMonitorPower()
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
            MainActor.assumeIsolated {
                self?.engine.systemWillSleep()
                self?.monitorPower.wakeAndWait(timeout: Self.monitorWakeWait)
                self?.refresh()
            }
        })
        observers.append(ws.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.engine.systemDidWake()
                self?.monitorPower.refresh()
                self?.refresh()
            }
        })
        // Switching user or logging out: put the screen back for the next session.
        observers.append(ws.addObserver(forName: NSWorkspace.sessionDidResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.engine.systemWillSleep() }
        })
        observers.append(ws.addObserver(forName: NSWorkspace.sessionDidBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.engine.systemDidWake() }
        })
        observers.append(NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.engine.displaysChanged()
                self?.syncMonitorPower()
                self?.monitorPower.refresh()
            }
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
