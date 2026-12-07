import Foundation
import Testing
@testable import DimCore

struct FormatTests {
    @Test(arguments: [
        (0.0, "0 s"), (-5, "0 s"), (45, "45 s"), (59.6, "1 min"), (60, "1 min"), (125, "2 min"),
        (3600, "1 h"), (5400, "1 h 30 min"), (86400, "24 h"),
    ])
    func duration(seconds: Double, text: String) {
        #expect(Format.duration(seconds) == text)
    }

    @Test func percent() {
        #expect(Format.percent(0) == "0%")
        #expect(Format.percent(0.1) == "10%")
        #expect(Format.percent(0.055) == "6%")
        #expect(Format.percent(1) == "100%")
    }
}

struct StatusTextTests {
    let s = DimSettings()

    @Test func phases() {
        #expect(StatusText.describe(phase: .watching, settings: s, pauseRemaining: nil) == "Dims after 2 min idle")
        #expect(StatusText.describe(phase: .dimming, settings: s, pauseRemaining: nil) == "Dimmed")
        #expect(StatusText.describe(phase: .dimmed, settings: s, pauseRemaining: nil) == "Dimmed")
        #expect(StatusText.describe(phase: .blacking, settings: s, pauseRemaining: nil) == "Screen black")
        #expect(StatusText.describe(phase: .black, settings: s, pauseRemaining: nil) == "Screen black")
    }

    @Test func offStates() {
        var off = s
        off.dimmingEnabled = false
        #expect(StatusText.describe(phase: .off, settings: off, pauseRemaining: 100) == "Dimming is off")
        #expect(StatusText.describe(phase: .off, settings: s, pauseRemaining: nil) == "Dimming is off")
        #expect(StatusText.describe(phase: .off, settings: s, pauseRemaining: .infinity) == "Paused until resumed")
        #expect(StatusText.describe(phase: .off, settings: s, pauseRemaining: 899) == "Paused for 15 min")
        #expect(StatusText.describe(phase: .off, settings: s, pauseRemaining: 3) == "Paused for 1 min")
    }
}

@MainActor
struct EngineEdgeTests {
    let clock = FakeClock()
    let idle: FakeIdle
    let displays = FakeDisplays()
    let journal = MemoryJournal()
    let log = RecordingLog()
    let engine: DimEngine

    init() {
        idle = FakeIdle(clock: clock)
        var s = DimSettings()
        s.dimDelay = 60
        s.blackDelay = 60
        s.fadeDuration = 2
        engine = DimEngine(settings: s, clock: clock, idleSource: idle, displays: displays, journal: journal, log: log)
    }

    func run(_ seconds: TimeInterval, step: TimeInterval = 0.5) {
        var t = 0.0
        while t < seconds { clock.advance(step); engine.tick(); t += step }
    }

    @Test func restoreClearsAStaleJournalEvenWhenNotDimmed() {
        journal.record = DimRecord(dimmedAt: clock.date, displays: [])
        engine.restoreNow(reason: "test")
        #expect(journal.record == nil)
    }

    @Test func restoreLogsBacklightFailure() {
        run(70)
        displays.failSetBacklight = [1]
        idle.hardwareInput()
        engine.tick()
        #expect(log.lines.contains { $0.contains("restore: backlight on display 1 failed") })
        #expect(journal.record == nil, "journal cleared even if one display fails")
    }

    @Test func recoverWithoutJournalDoesNothing() {
        engine.recoverFromPreviousRun()
        #expect(displays.setBacklightCalls == 0)
        #expect(displays.restoreGammaCalls == 0)
    }

    @Test func dimNowIgnoredWhileAsleep() {
        engine.systemWillSleep()
        engine.dimNow()
        #expect(engine.phase == .off)
        #expect(!engine.isDimmed)
    }

    @Test func dimNowCancelsAPause() {
        engine.pause(for: nil)
        engine.dimNow()
        #expect(!engine.isPaused)
        run(5)
        #expect(engine.isDimmed)
    }

    @Test func displaysChangedWhenNotDimmedIsANoOp() {
        run(10)
        engine.displaysChanged()
        #expect(journal.saves == 0)
        #expect(engine.phase == .watching)
    }

    @Test func tickIntervalFollowsPhase() {
        #expect(engine.preferredTickInterval == 1)
        run(61)
        #expect(engine.appearance.isFading)
        #expect(engine.preferredTickInterval == 1.0 / 30.0)
        run(5)
        #expect(engine.preferredTickInterval == 0.1)
    }

    @Test func blackingPhaseIsReported() {
        run(121)
        #expect(engine.phase == .blacking)
        run(5)
        #expect(engine.phase == .black)
    }

    @Test func secondsUntilDimNilWhenOff() {
        engine.settings.dimmingEnabled = false
        engine.tick()
        #expect(engine.secondsUntilDim == nil)
        #expect(engine.phase == .off)
    }

    @Test func gammaOnlyDisplayRestoredWithoutTouchingBacklight() {
        displays.backlights = [:]  // no controllable backlight at all
        run(70)
        #expect(displays.gammaOf(1) < 0.2)
        let calls = displays.setBacklightCalls
        idle.hardwareInput()
        engine.tick()
        #expect(displays.setBacklightCalls == calls)
        #expect(displays.gamma.isEmpty)
        #expect(journal.record == nil)
    }

    @Test func journalRecordsOnlyBacklitDisplays() {
        displays.displays.append(DisplayInfo(id: 2, isBuiltin: false))
        run(61)
        #expect(journal.record?.displays.map(\.id) == [1])
    }

    @Test func changingSettingsWhileDimmedTakesEffect() {
        run(70)
        engine.settings.dimLevel = 0.3
        run(3)
        #expect(abs(displays.backlights[1]! - 0.3) < 0.0001)
        engine.settings.dimDelay = 600
        engine.tick()
        #expect(engine.phase == .watching)
        #expect(displays.backlights[1] == 0.6)
    }
}

struct RestorerMoreTests {
    @Test func logsFailedSetAndCountsOnlySuccesses() {
        let d = FakeDisplays()
        d.failSetBacklight = [1]
        let log = RecordingLog()
        let r = DimRecord(dimmedAt: Date(), displays: [.init(id: 1, isBuiltin: true, brightness: 0.5)])
        #expect(Restorer.restore(r, using: d, log: log) == 0)
        #expect(log.lines.contains { $0.contains("failed") })
    }

    @Test func twoBuiltinEntriesDontBothTargetOneDisplay() {
        let d = FakeDisplays()
        d.displays = [DisplayInfo(id: 7, isBuiltin: true)]
        d.backlights = [7: 0]
        let r = DimRecord(dimmedAt: Date(), displays: [
            .init(id: 1, isBuiltin: true, brightness: 0.5),
            .init(id: 2, isBuiltin: true, brightness: 0.9),
        ])
        #expect(Restorer.restore(r, using: d, log: NullLog()) == 1)
        #expect(d.backlights[7] == 0.5)
    }
}

struct FileJournalMoreTests {
    @Test func defaultURLLivesInApplicationSupport() {
        let url = FileJournal.defaultURL(bundleID: "com.example.test")
        #expect(url.lastPathComponent == "dim-journal.json")
        #expect(url.deletingLastPathComponent().lastPathComponent == "com.example.test")
        #expect(url.path.contains("Application Support"))
    }

    @Test func saveFailureIsLoggedNotThrown() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("dimcore-test-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        // A regular file where the journal's folder should be.
        let blocker = dir.appendingPathComponent("blocker")
        try Data("x".utf8).write(to: blocker)
        let log = RecordingLog()
        let j = FileJournal(url: blocker.appendingPathComponent("j.json"), log: log)
        j.save(DimRecord(dimmedAt: Date(), displays: []))
        #expect(log.lines.contains { $0.contains("journal save failed") })
        #expect(j.load() == nil)
    }

    @Test func clearFailureIsLogged() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("dimcore-test-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer {
            try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: dir.path)
            try? FileManager.default.removeItem(at: dir)
        }
        let log = RecordingLog()
        let j = FileJournal(url: dir.appendingPathComponent("j.json"), log: log)
        j.save(DimRecord(dimmedAt: Date(), displays: []))
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: dir.path)
        j.clear()
        #expect(log.lines.contains { $0.contains("journal remove failed") })
    }
}
