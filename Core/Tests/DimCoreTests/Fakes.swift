import Foundation
@testable import DimCore

final class FakeClock: Clock {
    var now: TimeInterval = 1000
    var date: Date { Date(timeIntervalSince1970: 1_700_000_000 + now) }
    func advance(_ s: TimeInterval) { now += s }
}

/// Idle time derived from the last input timestamps, like the real system.
@MainActor
final class FakeIdle: IdleSource {
    let clock: FakeClock
    var lastHardwareInput: TimeInterval
    var lastAnyInput: TimeInterval

    init(clock: FakeClock) {
        self.clock = clock
        lastHardwareInput = clock.now
        lastAnyInput = clock.now
    }

    func hardwareInput() { lastHardwareInput = clock.now; lastAnyInput = clock.now }
    func syntheticInput() { lastAnyInput = clock.now }

    func secondsSinceLastInput(hardwareOnly: Bool) -> TimeInterval {
        clock.now - (hardwareOnly ? lastHardwareInput : lastAnyInput)
    }
}

final class FakeDisplays: DisplayControlling {
    var displays: [DisplayInfo] = [DisplayInfo(id: 1, isBuiltin: true)]
    var backlights: [DisplayID: Float] = [1: 0.6]
    var gamma: [DisplayID: Float] = [:]
    var failSetBacklight: Set<DisplayID> = []
    var setBacklightCalls = 0
    var restoreGammaCalls = 0

    func onlineDisplays() -> [DisplayInfo] { displays }
    func backlight(of id: DisplayID) -> Float? { backlights[id] }

    func setBacklight(_ value: Float, of id: DisplayID) -> Bool {
        setBacklightCalls += 1
        guard displays.contains(where: { $0.id == id }), backlights[id] != nil, !failSetBacklight.contains(id) else { return false }
        backlights[id] = value
        return true
    }

    func setGamma(scale: Float, of id: DisplayID) -> Bool {
        gamma[id] = scale
        return true
    }

    func restoreGamma() {
        restoreGammaCalls += 1
        gamma = [:]
    }

    func gammaOf(_ id: DisplayID) -> Float { gamma[id] ?? 1 }
}

final class MemoryJournal: RestoreJournal {
    var record: DimRecord?
    var saves = 0
    func save(_ record: DimRecord) { self.record = record; saves += 1 }
    func load() -> DimRecord? { record }
    func clear() { record = nil }
}

final class RecordingLog: EventLog {
    var lines: [String] = []
    func log(_ message: String) { lines.append(message) }
}
