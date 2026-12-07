import CoreGraphics
import DimCore
import Foundation
import IOKit.pwr_mgt
import Testing
@testable import DimSystem

final class CollectingLog: EventLog, @unchecked Sendable {
    var lines: [String] = []
    func log(_ message: String) { lines.append(message) }
}

struct SystemDisplaysTests {
    let displays = SystemDisplays(log: CollectingLog())

    @Test func listsOnlineDisplays() {
        let online = displays.onlineDisplays()
        #expect(!online.isEmpty)
        #expect(Set(online.map(\.id)).count == online.count)
    }

    @Test func builtinBacklightIsReadableInRange() {
        // Desktop Macs (no built-in panel) and a missing DisplayServices are
        // supported fallbacks, not failures: nothing to check there.
        guard displays.hasDisplayServices, let builtin = displays.onlineDisplays().first(where: { $0.isBuiltin }) else { return }
        let level = displays.backlight(of: builtin.id)
        #expect(level.map { (0...1).contains($0) } == true)
    }

    @Test func unknownDisplayFailsGracefully() {
        let bogus: DisplayID = 0x7FFF_FFF0
        #expect(displays.backlight(of: bogus) == nil)
        #expect(displays.setBacklight(0.5, of: bogus) == false)
        #expect(displays.setGamma(scale: 0.5, of: bogus) == false)
        #expect(!SystemDisplays.isOnline(bogus))
    }

    @Test func everyListedDisplayIsOnline() {
        for d in displays.onlineDisplays() { #expect(SystemDisplays.isOnline(d.id)) }
    }
}

@MainActor
struct SystemServicesTests {
    @Test func clockIsMonotonicAndCurrent() {
        let clock = SystemClock()
        let a = clock.now
        let b = clock.now
        #expect(b >= a)
        #expect(abs(clock.date.timeIntervalSinceNow) < 1)
    }

    @Test func idleFallsBackToPollingWithoutTheTap() {
        let monitor = HardwareInputMonitor(log: CollectingLog())
        let idle = SystemIdleSource(hardwareMonitor: monitor)
        #expect(idle.secondsSinceLastInput(hardwareOnly: false) >= 0)
        // Tap not started: hardware-only falls back to the same polling value.
        #expect(idle.secondsSinceLastInput(hardwareOnly: true) >= 0)
    }

    @Test func hardwareMonitorStartsOnlyWithPermission() {
        let log = CollectingLog()
        let monitor = HardwareInputMonitor(log: log)
        let started = monitor.start()
        #expect(started == HardwareInputMonitor.hasPermission)
        #expect(monitor.isRunning == started)
        if started {
            #expect(monitor.lastHardwareInput != nil)
            let idle = SystemIdleSource(hardwareMonitor: monitor)
            #expect(idle.secondsSinceLastInput(hardwareOnly: true) < 5)
            #expect(monitor.start(), "starting twice is harmless")
        } else {
            #expect(!monitor.start())
            #expect(log.lines.filter { $0.contains("no Input Monitoring") }.count == 1, "logged once")
        }
        monitor.stop()
        #expect(!monitor.isRunning)
        #expect(monitor.lastHardwareInput == nil)
        monitor.stop()  // idempotent
    }

    @Test func keepAwakeHoldsAndReleasesAssertions() {
        let reason = "DimSystemTests \(UUID().uuidString)"
        let keepAwake = KeepAwake(reason: reason, log: CollectingLog())
        keepAwake.set(true)
        #expect(keepAwake.isActive)
        #expect(Self.assertionNames().contains(reason))
        keepAwake.set(true)  // idempotent
        keepAwake.set(false)
        #expect(!keepAwake.isActive)
        #expect(!Self.assertionNames().contains(reason))
        keepAwake.set(false)
    }

    @Test func unifiedLogAcceptsMessages() {
        UnifiedLog(subsystem: "com.wwarby.gloaming.tests", category: "test").log("hello")
    }

    static func assertionNames() -> Set<String> {
        var dict: Unmanaged<CFDictionary>?
        guard IOPMCopyAssertionsByProcess(&dict) == kIOReturnSuccess,
              let byPid = dict?.takeRetainedValue() as? [NSNumber: [[String: Any]]],
              let mine = byPid[NSNumber(value: getpid())] else { return [] }
        return Set(mine.compactMap { $0[kIOPMAssertionNameKey] as? String })
    }
}
