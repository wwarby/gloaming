import Foundation

/// Decisions for the watchdog helper, a separate process the app starts
/// that restores brightness if the app dies or hangs while dimmed.
///
/// The app holds the write end of a pipe to the watchdog's stdin. It writes
/// `quitToken` before a clean exit. EOF without the token means the app died.
public enum WatchdogPolicy {
    public static let quitToken = "Q"

    public enum ExitAction: Equatable, Sendable {
        /// Clean quit: nothing to do.
        case none
        /// Put the brightness back; relaunch the app if `relaunch`.
        case restore(relaunch: Bool)
    }

    /// - Parameters:
    ///   - cleanQuit: the app sent `quitToken` before its pipe closed.
    ///   - beingTerminated: the watchdog itself got SIGTERM (logout/shutdown).
    ///   - recentRelaunches: watchdog relaunches in the last `relaunchWindow`.
    public static func onParentExit(cleanQuit: Bool, beingTerminated: Bool, recentRelaunches: Int) -> ExitAction {
        if cleanQuit { return .none }
        let relaunch = !beingTerminated && recentRelaunches < maxRelaunches
        return .restore(relaunch: relaunch)
    }

    public static let maxRelaunches = 3
    public static let relaunchWindow: TimeInterval = 600
}

/// Detects an app that is alive but stuck while the screen is dimmed.
///
/// The app sends a heartbeat down the watchdog pipe from its main-thread tick
/// loop about once a second. If the journal says "dimmed" and no heartbeat
/// has arrived for `timeout`, the main thread is wedged and can no longer
/// undim on input, so the watchdog takes over.
///
/// Times are monotonic (system uptime, which stops during sleep), so a long
/// sleep never looks like a hang.
public struct HangDetector: Sendable {
    public static let timeout: TimeInterval = 10

    public private(set) var lastHeartbeat: TimeInterval

    public init(now: TimeInterval) {
        lastHeartbeat = now
    }

    public mutating func heartbeat(at now: TimeInterval) {
        lastHeartbeat = max(lastHeartbeat, now)
    }

    public func isHung(now: TimeInterval, dimmed: Bool) -> Bool {
        dimmed && now - lastHeartbeat >= Self.timeout
    }
}
