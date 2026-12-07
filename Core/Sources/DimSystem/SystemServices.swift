import CoreGraphics
import DimCore
import Foundation
import IOKit.pwr_mgt
import os

public final class SystemClock: Clock {
    public init() {}
    public var now: TimeInterval { ProcessInfo.processInfo.systemUptime }
    public var date: Date { Date() }
}

/// Idle time.
///
/// Default: CGEventSource polling of `.combinedSessionState`, which needs no
/// permission. It counts every event, including ones that agents synthesise
/// (`.hidSystemState` does too: measured, see docs/agent-input.md).
///
/// Hardware-only: when `hardwareMonitor` is running (it needs Input
/// Monitoring permission), idle is measured from the last event whose
/// source pid is 0, i.e. one that came from a real device. If the monitor
/// isn't running, falls back to the polling value, which wakes more readily
/// (the safe direction).
@MainActor
public final class SystemIdleSource: IdleSource {
    private static let anyInput = CGEventType(rawValue: ~0)!
    public let hardwareMonitor: HardwareInputMonitor

    public init(hardwareMonitor: HardwareInputMonitor) {
        self.hardwareMonitor = hardwareMonitor
    }

    public func secondsSinceLastInput(hardwareOnly: Bool) -> TimeInterval {
        if hardwareOnly, let last = hardwareMonitor.lastHardwareInput {
            return max(0, ProcessInfo.processInfo.systemUptime - last)
        }
        let value = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: Self.anyInput)
        return value.isFinite ? max(0, value) : 0
    }
}

/// A listen-only event tap that records when real hardware input last
/// happened. Synthetic events posted by other processes carry the poster's
/// pid in `eventSourceUnixProcessID`; hardware events carry 0.
///
/// Listen-only taps need Input Monitoring permission
/// (CGPreflightListenEventAccess). The tap never modifies or delays events.
@MainActor
public final class HardwareInputMonitor {
    /// Uptime of the last hardware event, or nil if the tap isn't running.
    public private(set) var lastHardwareInput: TimeInterval?
    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private let log: EventLog
    private var loggedNoPermission = false

    public init(log: EventLog) {
        self.log = log
    }

    public var isRunning: Bool { tap != nil }
    public static var hasPermission: Bool { CGPreflightListenEventAccess() }

    /// Shows the system permission prompt (once) and returns whether access
    /// is already granted. Granting takes effect after relaunch.
    @discardableResult
    public static func requestPermission() -> Bool { CGRequestListenEventAccess() }

    @discardableResult
    public func start() -> Bool {
        guard tap == nil else { return true }
        guard Self.hasPermission else {
            if !loggedNoPermission {
                loggedNoPermission = true
                log.log("hardware input monitor: no Input Monitoring permission; agent input will wake the screen")
            }
            return false
        }
        let types: [CGEventType] = [
            .mouseMoved, .leftMouseDown, .leftMouseUp, .rightMouseDown, .rightMouseUp,
            .otherMouseDown, .otherMouseUp, .leftMouseDragged, .rightMouseDragged,
            .otherMouseDragged, .scrollWheel, .keyDown, .keyUp, .flagsChanged,
        ]
        let mask = types.reduce(CGEventMask(0)) { $0 | (1 << $1.rawValue) }
        let refcon = Unmanaged.passUnretained(self).toOpaque()
        guard let tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .tailAppendEventTap,
                                          options: .listenOnly, eventsOfInterest: mask,
                                          callback: hardwareTapCallback, userInfo: refcon) else {
            log.log("hardware input monitor: tapCreate failed")
            return false
        }
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        self.tap = tap
        self.source = source
        lastHardwareInput = ProcessInfo.processInfo.systemUptime
        log.log("hardware input monitor started")
        return true
    }

    public func stop() {
        guard let tap else { return }
        CGEvent.tapEnable(tap: tap, enable: false)
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        CFMachPortInvalidate(tap)
        self.tap = nil
        source = nil
        lastHardwareInput = nil
        log.log("hardware input monitor stopped")
    }

    fileprivate func handle(type: CGEventType, sourcePID: Int64) {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            // We may have missed input while disabled: treat it as activity.
            lastHardwareInput = ProcessInfo.processInfo.systemUptime
            log.log("hardware input monitor re-enabled after \(type.rawValue)")
            return
        }
        if sourcePID == 0 {
            lastHardwareInput = ProcessInfo.processInfo.systemUptime
        }
    }
}

private func hardwareTapCallback(proxy: CGEventTapProxy, type: CGEventType, event: CGEvent,
                                 refcon: UnsafeMutableRawPointer?) -> Unmanaged<CGEvent>? {
    if let refcon {
        let monitor = Unmanaged<HardwareInputMonitor>.fromOpaque(refcon).takeUnretainedValue()
        // The tap's run loop source is on the main run loop.
        let pid = event.getIntegerValueField(.eventSourceUnixProcessID)
        MainActor.assumeIsolated { monitor.handle(type: type, sourcePID: pid) }
    }
    return Unmanaged.passUnretained(event)
}

/// Holds IOPM assertions that stop idle display sleep and idle system sleep.
/// With the display never idle-sleeping, the screen never locks.
public final class KeepAwake {
    private var displayAssertion: IOPMAssertionID = 0
    private var systemAssertion: IOPMAssertionID = 0
    private let log: EventLog
    private let reason: String

    public init(reason: String, log: EventLog) {
        self.reason = reason
        self.log = log
    }

    public private(set) var isActive = false

    public func set(_ on: Bool) {
        on ? acquire() : release()
    }

    private func acquire() {
        guard !isActive else { return }
        let d = IOPMAssertionCreateWithName(kIOPMAssertPreventUserIdleDisplaySleep as CFString,
                                            IOPMAssertionLevel(kIOPMAssertionLevelOn), reason as CFString, &displayAssertion)
        let s = IOPMAssertionCreateWithName(kIOPMAssertPreventUserIdleSystemSleep as CFString,
                                            IOPMAssertionLevel(kIOPMAssertionLevelOn), reason as CFString, &systemAssertion)
        isActive = d == kIOReturnSuccess && s == kIOReturnSuccess
        log.log("keep awake on: display=\(d == kIOReturnSuccess) system=\(s == kIOReturnSuccess)")
    }

    private func release() {
        guard isActive || displayAssertion != 0 || systemAssertion != 0 else { return }
        if displayAssertion != 0 { IOPMAssertionRelease(displayAssertion); displayAssertion = 0 }
        if systemAssertion != 0 { IOPMAssertionRelease(systemAssertion); systemAssertion = 0 }
        isActive = false
        log.log("keep awake off")
    }

    deinit { release() }
}

/// Logs to the unified log (`log stream --predicate 'subsystem == "<id>"'`).
public final class UnifiedLog: EventLog {
    private let logger: Logger
    public init(subsystem: String, category: String) {
        logger = Logger(subsystem: subsystem, category: category)
    }
    public func log(_ message: String) {
        logger.notice("\(message, privacy: .public)")
    }
}
