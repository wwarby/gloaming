import Foundation

/// The only power modes Gloaming ever sends to a monitor.
///
/// Mode 5 (full off) is left out on purpose: the monitor drops off the video
/// cable, taking its USB hub with it, and only its power button brings it back.
public enum MonitorPowerMode: UInt8, Sendable {
    case on = 1
    case standby = 4
}

/// One external monitor that can be reached over its video cable.
public protocol MonitorLink: AnyObject {
    /// Identifies the physical monitor across reconnections and launches.
    var key: String { get }
    /// Whether the monitor says it has a standby mode; nil if it didn't answer.
    func supportsStandby() -> Bool?
    /// The mode the monitor reports, or nil without a valid answer.
    func powerMode() -> UInt8?
    func setPowerMode(_ mode: MonitorPowerMode)
}

public protocol MonitorBus: AnyObject {
    /// The external monitors connected right now.
    func monitors() -> [MonitorLink]
}

/// What must outlive the process: which monitors are still to be woken, and
/// which have misbehaved.
public struct MonitorRecord: Codable, Equatable, Sendable {
    public var asleep: Set<String> = []
    public var strikes: [String: Int] = [:]
    public init() {}
}

public protocol MonitorStore: AnyObject {
    func load() -> MonitorRecord
    func save(_ record: MonitorRecord)
}

/// Puts external monitors into standby while the screen is black, so their
/// backlight goes out, and wakes them afterwards.
///
/// Call `step` whenever the wanted state or the set of displays changes, and
/// again after the delay it returns. Steps block on slow monitor traffic, so
/// they belong on a background queue.
///
/// Invariants:
/// - A monitor is recorded as asleep *before* it is sent to standby, and
///   stays recorded until it has confirmed that it's on.
/// - Only a monitor that lists standby among its features is ever sent there.
/// - A monitor that twice disappears in standby or won't wake is left alone.
public final class MonitorPower {
    static let maxStrikes = 2
    /// Monitors take up to about 25 s to act on a standby command, and report
    /// "on" until then. A wake sent sooner is repeated until this has passed.
    static let settleTime: TimeInterval = 30
    /// A monitor missing this soon after standby left because of it.
    static let dropWindow: TimeInterval = 15
    static let wakeTimeout: TimeInterval = 30
    static let giveUpAfter: TimeInterval = 600
    static let maxSupportQueries = 3

    static let fastRetry: TimeInterval = 0.4
    static let slowRetry: TimeInterval = 5

    private let bus: MonitorBus
    private let store: MonitorStore
    private let log: EventLog
    private var record: MonitorRecord

    private var supported: [String: Bool] = [:]
    private var supportQueries: [String: Int] = [:]
    private var standbySentAt: [String: TimeInterval] = [:]
    private var inStandby: Set<String> = []
    private var dropped: Set<String> = []
    private var wakeStartedAt: [String: TimeInterval] = [:]
    private var confirmedOn: Set<String> = []
    private var timedOut: Set<String> = []

    public init(bus: MonitorBus, store: MonitorStore, log: EventLog) {
        self.bus = bus
        self.store = store
        self.log = log
        record = store.load()
    }

    /// True once every monitor sent to standby has reported being on.
    public var allAwake: Bool { record.asleep.isSubset(of: confirmedOn) }

    /// Moves every monitor towards the wanted state.
    /// - Returns: seconds until the next step is due, or nil if nothing is
    ///   left to do until something changes.
    public func step(standby: Bool, now: TimeInterval) -> TimeInterval? {
        standby ? stepStandby(now: now) : stepWake(now: now)
    }

    // MARK: - Standby

    private func stepStandby(now: TimeInterval) -> TimeInterval? {
        wakeStartedAt = [:]
        timedOut = []
        var next: TimeInterval?
        let monitors = bus.monitors()

        for monitor in monitors where !inStandby.contains(monitor.key) {
            let key = monitor.key
            guard record.strikes[key, default: 0] < Self.maxStrikes else { continue }
            guard let supported = isSupported(monitor) else {
                if supportQueries[key, default: 0] < Self.maxSupportQueries { next = Self.fastRetry }
                continue
            }
            guard supported else { continue }
            confirmedOn.remove(key)
            record.asleep.insert(key)
            store.save(record)
            monitor.setPowerMode(.standby)
            inStandby.insert(key)
            standbySentAt[key] = now
            log.log("monitor \(Self.short(key)): standby")
        }

        let present = Set(monitors.map(\.key))
        for key in inStandby.subtracting(dropped) {
            guard let sent = standbySentAt[key], now - sent <= Self.dropWindow else { continue }
            if present.contains(key) {
                next = min(next ?? Self.slowRetry, Self.slowRetry)
            } else {
                dropped.insert(key)
                strike(key, "disconnected in standby")
            }
        }
        return next
    }

    private func isSupported(_ monitor: MonitorLink) -> Bool? {
        if let known = supported[monitor.key] { return known }
        guard supportQueries[monitor.key, default: 0] < Self.maxSupportQueries else { return nil }
        supportQueries[monitor.key, default: 0] += 1
        guard let answer = monitor.supportsStandby() else { return nil }
        supported[monitor.key] = answer
        log.log("monitor \(Self.short(monitor.key)): standby \(answer ? "supported" : "not supported")")
        return answer
    }

    // MARK: - Wake

    private func stepWake(now: TimeInterval) -> TimeInterval? {
        inStandby = []
        supportQueries = [:]
        guard !record.asleep.isEmpty else { return nil }
        var next: TimeInterval?

        let monitors = bus.monitors()
        // A monitor that's unplugged gets the full wake time when it's back.
        let present = Set(monitors.map(\.key))
        wakeStartedAt = wakeStartedAt.filter { present.contains($0.key) }

        for monitor in monitors where record.asleep.contains(monitor.key) {
            let key = monitor.key
            let started = wakeStartedAt[key] ?? now
            wakeStartedAt[key] = started
            // Unknown after a relaunch: assume it was only just sent.
            let sent = standbySentAt[key] ?? now
            standbySentAt[key] = sent

            monitor.setPowerMode(.on)
            let delay: TimeInterval?
            if monitor.powerMode() == MonitorPowerMode.on.rawValue {
                if confirmedOn.insert(key).inserted {
                    log.log("monitor \(Self.short(key)): on after \(String(format: "%.1f", now - started)) s")
                }
                delay = now - sent >= Self.settleTime ? nil : Self.slowRetry
                if delay == nil { finishedWaking(key) }
            } else {
                confirmedOn.remove(key)
                delay = retryDelay(for: key, waited: now - started)
            }
            if let delay { next = min(next ?? delay, delay) }
        }
        return next
    }

    private func retryDelay(for key: String, waited: TimeInterval) -> TimeInterval? {
        guard waited >= Self.wakeTimeout else { return Self.fastRetry }
        if timedOut.insert(key).inserted { strike(key, "didn't wake") }
        return waited < Self.giveUpAfter ? Self.slowRetry : nil
    }

    private func finishedWaking(_ key: String) {
        record.asleep.remove(key)
        if !dropped.contains(key) && !timedOut.contains(key) { record.strikes[key] = nil }
        store.save(record)
        dropped.remove(key)
        timedOut.remove(key)
        confirmedOn.remove(key)
        standbySentAt[key] = nil
        wakeStartedAt[key] = nil
    }

    private func strike(_ key: String, _ reason: String) {
        record.strikes[key, default: 0] += 1
        store.save(record)
        let count = record.strikes[key, default: 0]
        log.log("monitor \(Self.short(key)): \(reason) (\(count) of \(Self.maxStrikes))")
    }

    private static func short(_ key: String) -> String { String(key.suffix(8)) }
}

/// Runs `MonitorPower` on its own queue, because a monitor can take a
/// noticeable time to answer and the main thread must stay responsive.
public final class MonitorPowerRunner: @unchecked Sendable {
    // Everything below is only touched on `queue`.
    private let queue = DispatchQueue(label: "com.wwarby.gloaming.monitors", qos: .userInitiated)
    private let power: MonitorPower
    private let clock: Clock
    private var standby = false
    private var generation = 0

    public init(power: MonitorPower, clock: Clock) {
        self.power = power
        self.clock = clock
    }

    /// Sets the wanted state. Cheap when it hasn't changed.
    public func setStandby(_ wanted: Bool) {
        queue.async { [self] in
            guard wanted != standby else { return }
            standby = wanted
            run()
        }
    }

    /// Looks again now: at launch, and when displays come or go.
    public func refresh() {
        queue.async { [self] in run() }
    }

    /// Long enough for a slow monitor, and for a late standby to be undone.
    public static let unhurriedWake: TimeInterval = 40

    /// Wakes every monitor, waiting until they report being on or `timeout`
    /// passes. Used before quitting or sleeping.
    /// - Parameter untilSettled: also wait until a standby command that was
    ///   only just sent can no longer take effect.
    public func wakeAndWait(timeout: TimeInterval, untilSettled: Bool = false) {
        let deadline = Date().addingTimeInterval(timeout)
        let done = DispatchSemaphore(value: 0)
        queue.async { [self] in
            standby = false
            generation += 1
            while Date() < deadline {
                let delay = power.step(standby: false, now: clock.now)
                guard untilSettled || !power.allAwake, let delay else { break }
                Thread.sleep(forTimeInterval: min(delay, max(0, deadline.timeIntervalSinceNow)))
            }
            done.signal()
            run()
        }
        _ = done.wait(timeout: .now() + timeout)
    }

    private func run() {
        generation += 1
        let current = generation
        guard let delay = power.step(standby: standby, now: clock.now) else { return }
        queue.asyncAfter(deadline: .now() + delay) { [self] in
            if generation == current { run() }
        }
    }
}

/// `MonitorRecord` as a small JSON file, shared by the app and the watchdog.
public final class FileMonitorStore: MonitorStore {
    private let url: URL
    private let log: EventLog

    public init(url: URL, log: EventLog = NullLog()) {
        self.url = url
        self.log = log
    }

    /// monitors.json, beside the dimming journal.
    public static func url(besideJournal journal: URL) -> URL {
        journal.deletingLastPathComponent().appendingPathComponent("monitors.json")
    }

    public func load() -> MonitorRecord {
        guard let data = try? Data(contentsOf: url) else { return MonitorRecord() }
        do {
            return try JSONDecoder().decode(MonitorRecord.self, from: data)
        } catch {
            log.log("monitor record unreadable, ignoring: \(error)")
            return MonitorRecord()
        }
    }

    public func save(_ record: MonitorRecord) {
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(record).write(to: url, options: .atomic)
        } catch {
            log.log("monitor record save failed: \(error)")
        }
    }
}
