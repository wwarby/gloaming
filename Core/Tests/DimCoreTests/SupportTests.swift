import Foundation
import Testing
@testable import DimCore

struct AppearanceTests {
    var s: DimSettings = {
        var s = DimSettings()
        s.dimDelay = 60
        s.blackDelay = 30
        s.fadeDuration = 10
        return s
    }()

    @Test func stages() {
        #expect(Appearance.forIdle(0, settings: s) == .normal)
        #expect(Appearance.forIdle(60, settings: s) == .normal)
        #expect(Appearance.forIdle(65, settings: s) == Appearance(dim: 0.5, black: 0))
        #expect(Appearance.forIdle(90, settings: s) == Appearance(dim: 1, black: 0))
        #expect(Appearance.forIdle(95, settings: s) == Appearance(dim: 1, black: 0.5))
        #expect(Appearance.forIdle(1e6, settings: s) == Appearance(dim: 1, black: 1))
    }

    @Test func zeroBlackDelayStartsBlackFadeWithDim() {
        var s = s
        s.blackDelay = 0
        #expect(Appearance.forIdle(65, settings: s) == Appearance(dim: 0.5, black: 0.5))
    }

    @Test func backlightTargets() {
        let t = DisplayTarget.make(original: 0.8, appearance: Appearance(dim: 0.5, black: 0), dimLevel: 0.2)
        #expect(abs(t.backlight! - 0.5) < 1e-6)
        #expect(t.gamma == 1)
        let b = DisplayTarget.make(original: 0.8, appearance: Appearance(dim: 1, black: 0.5), dimLevel: 0.2)
        #expect(abs(b.backlight! - 0.1) < 1e-6)
        #expect(b.gamma == 0.5)
    }

    @Test func gammaTargets() {
        let t = DisplayTarget.make(original: nil, appearance: Appearance(dim: 1, black: 0), dimLevel: 0.2)
        #expect(t.backlight == nil)
        #expect(abs(t.gamma - 0.2) < 1e-6)
        let b = DisplayTarget.make(original: nil, appearance: Appearance(dim: 1, black: 1), dimLevel: 0.2)
        #expect(b.gamma == 0)
    }
}

struct RestorerTests {
    @Test func matchesBuiltinWhenIdChanged() {
        let d = FakeDisplays()
        d.displays = [DisplayInfo(id: 5, isBuiltin: true)]
        d.backlights = [5: 0]
        let r = DimRecord(dimmedAt: Date(), displays: [.init(id: 1, isBuiltin: true, brightness: 0.5)])
        #expect(Restorer.restore(r, using: d, log: NullLog()) == 1)
        #expect(d.backlights[5] == 0.5)
    }

    @Test func skipsMissingExternal() {
        let d = FakeDisplays()
        let r = DimRecord(dimmedAt: Date(), displays: [.init(id: 9, isBuiltin: false, brightness: 0.5)])
        #expect(Restorer.restore(r, using: d, log: NullLog()) == 0)
        #expect(d.restoreGammaCalls == 1)
    }
}

struct RelauncherTests {
    /// Runs a relaunch where the app comes up on the given launch (nil: never).
    func relaunch(comesUpOn success: Int?, alreadyRunning: Bool = false) -> (result: Int?, launches: Int, waited: TimeInterval) {
        var launches = 0, waited = 0.0
        let result = Relauncher(isRunning: { alreadyRunning || success.map { launches >= $0 } ?? false },
                                launch: { launches += 1 }, wait: { waited += $0 }).run()
        return (result, launches, waited)
    }

    @Test func launchesOnceWhenItWorks() {
        let r = relaunch(comesUpOn: 1)
        #expect(r.result == 1 && r.launches == 1)
    }

    @Test func triesAgainUntilTheAppIsRunning() {
        let r = relaunch(comesUpOn: 3)
        #expect(r.result == 3 && r.launches == 3)
        #expect(r.waited == 3 * Relauncher.retryDelay)
    }

    @Test func countsALastAttemptThatWorks() {
        #expect(relaunch(comesUpOn: Relauncher.maxAttempts).result == Relauncher.maxAttempts)
    }

    @Test func givesUpEventually() {
        let r = relaunch(comesUpOn: nil)
        #expect(r.result == nil && r.launches == Relauncher.maxAttempts)
    }

    @Test func leavesACopySomeoneElseOpened() {
        let r = relaunch(comesUpOn: nil, alreadyRunning: true)
        #expect(r.result == 0 && r.launches == 0)
    }
}

struct WatchdogTests {
    @Test func exitPolicy() {
        #expect(WatchdogPolicy.onParentExit(cleanQuit: true, beingTerminated: false, recentRelaunches: 0) == .none)
        #expect(WatchdogPolicy.onParentExit(cleanQuit: false, beingTerminated: false, recentRelaunches: 0) == .restore(relaunch: true))
        #expect(WatchdogPolicy.onParentExit(cleanQuit: false, beingTerminated: true, recentRelaunches: 0) == .restore(relaunch: false))
        #expect(WatchdogPolicy.onParentExit(cleanQuit: false, beingTerminated: false, recentRelaunches: 3) == .restore(relaunch: false))
    }

    @Test func hangOnlyWhenDimmedAndHeartbeatStale() {
        let t = HangDetector.timeout
        var h = HangDetector(now: 100)
        #expect(!h.isHung(now: 100 + t - 0.5, dimmed: true))
        #expect(!h.isHung(now: 200, dimmed: false), "a stale heartbeat while not dimmed is harmless")
        #expect(h.isHung(now: 100 + t, dimmed: true))
        h.heartbeat(at: 109)
        #expect(!h.isHung(now: 110, dimmed: true))
        #expect(t <= 5, "a hung app must not leave the screen dark for long")
        h.heartbeat(at: 50)  // out-of-order beat never moves time backwards
        #expect(h.lastHeartbeat == 109)
    }
}

struct FileJournalTests {
    @Test func roundTripAndClear() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("dimcore-test-\(UUID().uuidString)")
        let j = FileJournal(url: dir.appendingPathComponent("sub/j.json"))
        #expect(j.load() == nil)
        let r = DimRecord(dimmedAt: Date(timeIntervalSince1970: 1_700_000_000), displays: [.init(id: 1, isBuiltin: true, brightness: 0.25)])
        j.save(r)
        #expect(j.load() == r)
        j.clear()
        #expect(j.load() == nil)
        j.clear()  // idempotent
        try? FileManager.default.removeItem(at: dir)
    }

    @Test func corruptFileReadsAsNoRecord() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("dimcore-test-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent("j.json")
        try Data("not json".utf8).write(to: url)
        #expect(FileJournal(url: url).load() == nil)
        try? FileManager.default.removeItem(at: dir)
    }
}

struct DimSettingsCodingTests {
    @Test func roundTripsIncludingNeverBlack() throws {
        var s = DimSettings()
        s.blackDelay = nil
        s.dimLevel = 0.3
        let back = try JSONDecoder().decode(DimSettings.self, from: JSONEncoder().encode(s))
        #expect(back == s)
    }

    @Test func missingKeysTakeDefaults() throws {
        let s = try JSONDecoder().decode(DimSettings.self, from: Data(#"{"dimDelay": 300}"#.utf8))
        #expect(s.dimDelay == 300)
        #expect(s.blackDelay == DimSettings().blackDelay)
        #expect(s.keepAwake)
    }
}
