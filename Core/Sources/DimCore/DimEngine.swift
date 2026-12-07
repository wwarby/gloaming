import Foundation

/// The idle/dim state machine. Call `tick()` on a timer at
/// `preferredTickInterval`. Everything it touches is behind a protocol, so
/// it is unit-tested with fakes.
///
/// Invariants:
/// - Brightness is captured (and journalled) *before* the first change.
/// - Leaving the dimmed state puts back exactly the captured brightness.
/// - The journal exists if and only if the screen may be dimmed.
@MainActor
public final class DimEngine {
    public enum Phase: Equatable, Sendable {
        case off          // dimming disabled, paused, or system asleep
        case watching     // normal brightness, counting idle time
        case dimming      // stage 1 fade in progress
        case dimmed
        case blacking     // stage 2 fade in progress
        case black
    }

    /// Input in the first second after "Dim now" (the click that chose it)
    /// doesn't cancel it.
    public static let manualDimGrace: TimeInterval = 1.0
    /// While dimmed, re-apply targets at least this often so ambient-light
    /// auto-brightness can't creep the backlight back up.
    static let reapplyInterval: TimeInterval = 2.0

    public var settings: DimSettings {
        didSet { settings = settings.sanitized() }
    }

    public private(set) var appearance: Appearance = .normal
    public private(set) var phase: Phase = .watching
    /// Monotonic time at which a pause ends; `.infinity` = until resumed.
    public private(set) var pausedUntil: TimeInterval?
    /// Effective idle seconds at the last tick (for status display).
    public private(set) var lastIdle: TimeInterval = 0

    private let clock: Clock
    private let idleSource: IdleSource
    private let displays: DisplayControlling
    private let journal: RestoreJournal
    private let log: EventLog

    /// Brightness captured when dimming began. Key present with nil value =
    /// display dimmed by gamma only. nil dictionary = not dimmed.
    private var originals: [DisplayID: Float?]?
    private var lastApplied: [DisplayID: DisplayTarget] = [:]
    private var lastApplyTime: TimeInterval = -.infinity
    private var manualDimAt: TimeInterval?
    private var asleep = false

    public init(settings: DimSettings, clock: Clock, idleSource: IdleSource,
                displays: DisplayControlling, journal: RestoreJournal, log: EventLog) {
        self.settings = settings.sanitized()
        self.clock = clock
        self.idleSource = idleSource
        self.displays = displays
        self.journal = journal
        self.log = log
    }

    public var isDimmed: Bool { originals != nil }
    public var isPaused: Bool {
        guard let until = pausedUntil else { return false }
        return clock.now < until
    }

    /// How often the host should call `tick()`: fast while fading, brisk
    /// while dimmed (so input wakes the screen promptly), slow otherwise.
    public var preferredTickInterval: TimeInterval {
        if appearance.isFading { return 1.0 / 30.0 }
        if isDimmed { return 0.1 }
        return 1.0
    }

    /// Seconds until stage 1 starts, if dimming is armed and not yet begun.
    public var secondsUntilDim: TimeInterval? {
        guard phase == .watching else { return nil }
        return max(0, settings.dimDelay - lastIdle)
    }

    // MARK: - Startup

    /// Restores brightness left dimmed by a previous run that crashed or was
    /// killed. Call once at launch before the first tick.
    public func recoverFromPreviousRun() {
        guard let record = journal.load() else { return }
        let n = Restorer.restore(record, using: displays, log: log)
        journal.clear()
        log.log("recovered brightness on \(n) display(s) from a previous run dimmed at \(record.dimmedAt)")
    }

    // MARK: - Commands

    public func dimNow() {
        guard !asleep else { return }
        pausedUntil = nil
        manualDimAt = clock.now
        log.log("dim now")
        tick()
    }

    /// Pauses dimming for `duration` seconds (nil = until resumed) and
    /// restores brightness immediately.
    public func pause(for duration: TimeInterval?) {
        pausedUntil = duration.map { clock.now + $0 } ?? .infinity
        manualDimAt = nil
        log.log("paused \(duration.map { "for \(Int($0))s" } ?? "until resumed")")
        tick()
    }

    public func resume() {
        pausedUntil = nil
        log.log("resumed")
        tick()
    }

    /// Restores brightness now and clears all dim state. For quit, SIGTERM
    /// and the "restore" menu item.
    public func restoreNow(reason: String) {
        manualDimAt = nil
        restore(reason: reason)
    }

    public func systemWillSleep() {
        asleep = true
        manualDimAt = nil
        restore(reason: "system will sleep")
    }

    public func systemDidWake() {
        asleep = false
        log.log("system did wake")
        tick()
    }

    /// Displays were connected, disconnected or reconfigured. Put everything
    /// back; the next tick re-captures and re-dims if still idle.
    public func displaysChanged() {
        guard isDimmed else { return }
        restore(reason: "display configuration changed")
        tick()
    }

    // MARK: - Tick

    public func tick() {
        let now = clock.now
        if let until = pausedUntil, now >= until {
            pausedUntil = nil
            log.log("pause ended")
        }

        let idle = effectiveIdle(now: now)
        lastIdle = idle

        let active = settings.dimmingEnabled && !isPaused && !asleep
        let target = active ? Appearance.forIdle(idle, settings: settings) : .normal
        appearance = target

        if target.isNormal {
            if isDimmed { restore(reason: active ? "user input" : "dimming switched off") }
            phase = active ? .watching : .off
            return
        }

        if !isDimmed { capture(now: now) }
        apply(target, now: now)
        phase = Self.phase(for: target)
    }

    // MARK: - Internals

    private func effectiveIdle(now: TimeInterval) -> TimeInterval {
        let idle = max(0, idleSource.secondsSinceLastInput(hardwareOnly: settings.ignoreSyntheticInput))
        guard let manual = manualDimAt else { return idle }
        let since = now - manual
        // Input after the grace window cancels the manual dim.
        if idle < since - Self.manualDimGrace {
            manualDimAt = nil
            return idle
        }
        return max(idle, settings.dimDelay + since)
    }

    private func capture(now: TimeInterval) {
        var captured: [DisplayID: Float?] = [:]
        var entries: [DimRecord.Entry] = []
        for display in displays.onlineDisplays() {
            let level = displays.backlight(of: display.id)
            captured[display.id] = level
            if let level {
                entries.append(.init(id: display.id, isBuiltin: display.isBuiltin, brightness: level))
            }
        }
        // Journal first: if we die between here and the first change, a
        // stale record only restores the brightness the screen already has.
        journal.save(DimRecord(dimmedAt: clock.date, displays: entries))
        originals = captured
        lastApplied = [:]
        lastApplyTime = -.infinity
        let summary = captured.map { "\($0.key)=\($0.value.map { String(format: "%.3f", $0) } ?? "gamma")" }
        log.log("dimming: captured \(summary.sorted().joined(separator: ", "))")
    }

    private func apply(_ appearance: Appearance, now: TimeInterval) {
        guard var originals else { return }
        let forceReapply = now - lastApplyTime >= Self.reapplyInterval
        for (id, original) in originals {
            let target = DisplayTarget.make(original: original, appearance: appearance, dimLevel: settings.dimLevel)
            if !forceReapply && lastApplied[id] == target { continue }
            if let level = target.backlight {
                if !displays.setBacklight(level, of: id) {
                    // Fall back to gamma for this display from now on.
                    log.log("backlight control failed on display \(id); falling back to gamma")
                    originals[id] = .some(nil)
                    let fallback = DisplayTarget.make(original: nil, appearance: appearance, dimLevel: settings.dimLevel)
                    displays.setGamma(scale: fallback.gamma, of: id)
                    lastApplied[id] = fallback
                    continue
                }
            }
            if target.gamma < 1 || lastApplied[id].map({ $0.gamma < 1 }) == true {
                displays.setGamma(scale: target.gamma, of: id)
            }
            lastApplied[id] = target
        }
        self.originals = originals
        if forceReapply { lastApplyTime = now }
    }

    private func restore(reason: String) {
        appearance = .normal
        phase = (settings.dimmingEnabled && !isPaused && !asleep) ? .watching : .off
        guard let originals else {
            // Nothing dimmed by us, but never leave a stale journal behind.
            if journal.load() != nil { journal.clear() }
            return
        }
        for (id, original) in originals {
            if let original, !displays.setBacklight(original, of: id) {
                log.log("restore: backlight on display \(id) failed")
            }
        }
        displays.restoreGamma()
        journal.clear()
        self.originals = nil
        lastApplied = [:]
        log.log("restored brightness (\(reason))")
    }

    static func phase(for a: Appearance) -> Phase {
        if a.black >= 1 { return .black }
        if a.black > 0 { return .blacking }
        if a.dim >= 1 { return .dimmed }
        return .dimming
    }
}
