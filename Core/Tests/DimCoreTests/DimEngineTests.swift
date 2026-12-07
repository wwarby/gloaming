import Foundation
import Testing
@testable import DimCore

@MainActor
struct DimEngineTests {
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
        s.blackDelay = 120
        s.dimLevel = 0.1
        s.fadeDuration = 4
        s.ignoreSyntheticInput = true
        engine = DimEngine(settings: s, clock: clock, idleSource: idle, displays: displays, journal: journal, log: log)
    }

    /// Advances time in tick-sized steps, ticking each step.
    func run(_ seconds: TimeInterval, step: TimeInterval = 0.5) {
        var t = 0.0
        while t < seconds {
            clock.advance(step)
            engine.tick()
            t += step
        }
    }

    @Test func staysNormalBeforeDelay() {
        run(59)
        #expect(engine.phase == .watching)
        #expect(displays.backlights[1] == 0.6)
        #expect(journal.record == nil)
        #expect(engine.preferredTickInterval == 1.0)
    }

    @Test func fadesToDimLevelThenBlack() {
        run(62)
        #expect(engine.phase == .dimming)
        let mid = displays.backlights[1]!
        #expect(mid < 0.6 && mid > 0.1)
        #expect(engine.preferredTickInterval < 0.1)

        run(3)
        #expect(engine.phase == .dimmed)
        #expect(abs(displays.backlights[1]! - 0.1) < 0.0001)
        #expect(displays.gammaOf(1) == 1)
        #expect(engine.preferredTickInterval == 0.1)

        run(120)
        #expect(engine.phase == .black)
        #expect(displays.backlights[1] == 0)
        #expect(displays.gammaOf(1) == 0)
    }

    @Test func journalIsWrittenBeforeFirstChange() {
        run(60.5)
        #expect(journal.record?.displays == [.init(id: 1, isBuiltin: true, brightness: 0.6)])
        #expect(journal.saves == 1)
        run(200)
        #expect(journal.saves == 1, "captured once per dim cycle")
    }

    @Test func hardwareInputRestoresExactBrightness() {
        run(300)
        #expect(engine.phase == .black)
        idle.hardwareInput()
        engine.tick()
        #expect(engine.phase == .watching)
        #expect(displays.backlights[1] == 0.6)
        #expect(displays.gamma.isEmpty)
        #expect(journal.record == nil)
    }

    @Test func syntheticInputIgnoredWhenHardwareOnly() {
        run(70)
        idle.syntheticInput()
        engine.tick()
        #expect(engine.phase == .dimmed)
    }

    @Test func syntheticInputWakesWhenNotHardwareOnly() {
        engine.settings.ignoreSyntheticInput = false
        run(70)
        idle.syntheticInput()
        engine.tick()
        #expect(engine.phase == .watching)
        #expect(displays.backlights[1] == 0.6)
    }

    @Test func manualBrightnessChangeBetweenCyclesIsRespected() {
        run(70)
        idle.hardwareInput()
        engine.tick()
        displays.backlights[1] = 0.9  // user turns brightness up
        run(70)
        idle.hardwareInput()
        engine.tick()
        #expect(displays.backlights[1] == 0.9)
    }

    @Test func neverBrightensAScreenAlreadyBelowDimLevel() {
        displays.backlights[1] = 0.05
        run(70)
        #expect(displays.backlights[1] == 0.05)
    }

    @Test func blackDelayNeverStaysDimmed() {
        engine.settings.blackDelay = nil
        run(3600, step: 5)
        #expect(engine.phase == .dimmed)
        #expect(displays.gammaOf(1) == 1)
    }

    @Test func zeroFadeJumpsStraightToTarget() {
        engine.settings.fadeDuration = 0
        run(60)
        #expect(engine.phase == .dimmed)
        #expect(abs(displays.backlights[1]! - 0.1) < 0.0001)
    }

    @Test func externalDisplayIsDimmedWithGamma() {
        displays.displays.append(DisplayInfo(id: 2, isBuiltin: false))
        run(70)
        #expect(abs(displays.gammaOf(2) - 0.1) < 0.0001)
        #expect(displays.gammaOf(1) == 1)
        run(200)
        #expect(displays.gammaOf(2) == 0)
        idle.hardwareInput()
        engine.tick()
        #expect(displays.gamma.isEmpty)
        #expect(journal.record?.displays == nil)
    }

    @Test func backlightFailureFallsBackToGamma() {
        run(60.5)
        displays.failSetBacklight = [1]
        run(10)
        #expect(displays.gammaOf(1) < 0.2)
        #expect(log.lines.contains { $0.contains("falling back to gamma") })
        displays.failSetBacklight = []
        idle.hardwareInput()
        engine.tick()
        #expect(displays.gamma.isEmpty)
    }

    @Test func dimNowDimsImmediatelyAndIgnoresTheClick() {
        run(5)
        engine.dimNow()
        clock.advance(0.3)
        idle.hardwareInput()  // the menu click's mouse-up
        run(5)
        #expect(engine.phase == .dimmed)
        idle.hardwareInput()
        engine.tick()
        #expect(engine.phase == .watching)
        #expect(displays.backlights[1] == 0.6)
        run(10)
        #expect(engine.phase == .watching, "manual dim does not come back after input")
    }

    @Test func pauseRestoresAndExpires() {
        run(70)
        engine.pause(for: 600)
        #expect(engine.phase == .off)
        #expect(displays.backlights[1] == 0.6)
        run(500, step: 5)
        #expect(engine.phase == .off)
        run(200, step: 5)
        #expect(engine.pausedUntil == nil)
        #expect(engine.phase != .off)
    }

    @Test func pauseUntilResumed() {
        engine.pause(for: nil)
        run(10_000, step: 50)
        #expect(engine.phase == .off)
        engine.resume()
        #expect(engine.phase == .black)
    }

    @Test func disablingDimmingRestores() {
        run(70)
        engine.settings.dimmingEnabled = false
        engine.tick()
        #expect(engine.phase == .off)
        #expect(displays.backlights[1] == 0.6)
        #expect(journal.record == nil)
    }

    @Test func sleepRestoresAndWakeResumes() {
        run(70)
        engine.systemWillSleep()
        #expect(displays.backlights[1] == 0.6)
        #expect(journal.record == nil)
        run(10)
        #expect(engine.phase == .off)
        idle.hardwareInput()  // opening the lid
        engine.systemDidWake()
        #expect(engine.phase == .watching)
    }

    @Test func displayChangeRestoresThenRedims() {
        run(70)
        displays.displays.append(DisplayInfo(id: 2, isBuiltin: false))
        engine.displaysChanged()
        // Re-captured from normal brightness, not from the dimmed value.
        #expect(journal.record?.displays.first?.brightness == 0.6)
        #expect(displays.gammaOf(2) < 1)
    }

    @Test func disconnectedDisplayIsSkippedOnRestore() {
        displays.displays.append(DisplayInfo(id: 2, isBuiltin: false))
        run(70)
        displays.displays.removeAll { $0.id == 2 }
        idle.hardwareInput()
        engine.tick()
        #expect(displays.backlights[1] == 0.6)
    }

    @Test func restoreNowClearsEverything() {
        run(300)
        engine.restoreNow(reason: "quit")
        #expect(displays.backlights[1] == 0.6)
        #expect(displays.gamma.isEmpty)
        #expect(journal.record == nil)
        #expect(!engine.isDimmed)
    }

    @Test func recoversFromAPreviousCrash() {
        displays.backlights[1] = 0
        journal.record = DimRecord(dimmedAt: clock.date, displays: [.init(id: 1, isBuiltin: true, brightness: 0.7)])
        engine.recoverFromPreviousRun()
        #expect(displays.backlights[1] == 0.7)
        #expect(journal.record == nil)
        #expect(displays.restoreGammaCalls == 1)
    }

    @Test func reappliesPeriodicallyAgainstAutoBrightness() {
        run(70)
        displays.backlights[1] = 0.4  // ambient light sensor nudges it up
        run(3)
        #expect(abs(displays.backlights[1]! - 0.1) < 0.0001)
    }

    @Test func doesNotSpamUnchangedTargets() {
        run(70)
        let before = displays.setBacklightCalls
        run(1, step: 0.1)
        #expect(displays.setBacklightCalls - before <= 1)
    }

    @Test func secondsUntilDimCountsDown() {
        run(20)
        #expect(engine.secondsUntilDim == 40)
        run(50)
        #expect(engine.secondsUntilDim == nil)
    }

    @Test func settingsAreSanitized() {
        var s = DimSettings()
        s.dimDelay = -5
        s.dimLevel = 7
        s.fadeDuration = -1
        engine.settings = s
        #expect(engine.settings.dimDelay == 10)
        #expect(engine.settings.dimLevel == 1)
        #expect(engine.settings.fadeDuration == 0)
    }
}
