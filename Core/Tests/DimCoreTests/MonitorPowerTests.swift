import Foundation
import Testing
@testable import DimCore

/// A monitor that, like the real ones, may be slow to act and to answer.
private final class FakeMonitor: MonitorLink {
    let key: String
    var supports: Bool? = true
    var mode: UInt8? = 1
    var wakesAfterWrites = 1
    var sent: [MonitorPowerMode] = []
    private var wakeWrites = 0

    init(_ key: String) { self.key = key }

    func supportsStandby() -> Bool? { supports }
    func powerMode() -> UInt8? { mode }
    func setPowerMode(_ mode: MonitorPowerMode) {
        sent.append(mode)
        switch mode {
        case .standby:
            self.mode = 4
            wakeWrites = 0
        case .on:
            wakeWrites += 1
            if wakeWrites >= wakesAfterWrites { self.mode = 1 }
        }
    }
}

private final class FakeBus: MonitorBus {
    var connected: [FakeMonitor]
    init(_ monitors: [FakeMonitor]) { connected = monitors }
    func monitors() -> [MonitorLink] { connected }
}

private final class MemoryStore: MonitorStore {
    var record = MonitorRecord()
    func load() -> MonitorRecord { record }
    func save(_ record: MonitorRecord) { self.record = record }
}

private struct Rig {
    let monitor = FakeMonitor("dell")
    let bus: FakeBus
    let store = MemoryStore()
    let power: MonitorPower

    init() {
        bus = FakeBus([monitor])
        power = MonitorPower(bus: bus, store: store, log: NullLog())
    }

    /// Steps as the runner would; returns the time when nothing was left to do.
    @discardableResult
    func run(standby: Bool, from start: TimeInterval, until end: TimeInterval = .infinity) -> TimeInterval {
        var now = start
        while now < end, let delay = power.step(standby: standby, now: now) { now += delay }
        return now
    }
}

struct MonitorPowerTests {
    @Test func standbyThenWake() {
        let rig = Rig()
        rig.run(standby: true, from: 0)
        #expect(rig.monitor.sent == [.standby])
        #expect(rig.store.record.asleep == ["dell"])
        #expect(!rig.power.allAwake)

        rig.monitor.wakesAfterWrites = 5
        let end = rig.run(standby: false, from: 100)
        #expect(rig.monitor.mode == 1)
        #expect(rig.store.record == MonitorRecord())
        #expect(rig.power.allAwake)
        #expect(end < 103)
    }

    @Test func neverSendsFullOff() {
        #expect(MonitorPowerMode(rawValue: 5) == nil)
    }

    @Test func leavesMonitorsWithoutStandbyAlone() {
        let rig = Rig()
        rig.monitor.supports = false
        rig.run(standby: true, from: 0)
        rig.run(standby: false, from: 100)
        #expect(rig.monitor.sent.isEmpty)
    }

    @Test func givesUpAskingASilentMonitor() {
        let rig = Rig()
        rig.monitor.supports = nil
        #expect(rig.run(standby: true, from: 0) < 5)
        #expect(rig.monitor.sent.isEmpty)
    }

    @Test func recordsBeforeSending() {
        // A crash straight after the command must leave a monitor to wake.
        let rig = Rig()
        _ = rig.power.step(standby: true, now: 0)
        let relaunched = MonitorPower(bus: rig.bus, store: rig.store, log: NullLog())
        #expect(!relaunched.allAwake)
        var now: TimeInterval = 500
        while let delay = relaunched.step(standby: false, now: now) { now += delay }
        #expect(rig.monitor.mode == 1)
        #expect(rig.store.record.asleep.isEmpty)
    }

    @Test func earlyWakeOutlastsALateStandby() {
        // The monitor still says "on" when woken, then acts on the standby.
        let rig = Rig()
        _ = rig.power.step(standby: true, now: 0)
        _ = rig.power.step(standby: false, now: 2)
        #expect(rig.power.allAwake)
        #expect(rig.store.record.asleep == ["dell"])
        rig.monitor.mode = 4
        let end = rig.run(standby: false, from: 7)
        #expect(rig.monitor.mode == 1)
        #expect(end >= MonitorPower.settleTime)
        #expect(rig.store.record.asleep.isEmpty)
    }

    @Test func leavesAMonitorAloneAfterItTwiceWontWake() {
        let rig = Rig()
        for cycle in 0..<2 {
            let start = Double(cycle) * 1000
            rig.run(standby: true, from: start)
            rig.monitor.wakesAfterWrites = .max
            rig.run(standby: false, from: start + 100, until: start + 200)
            #expect(rig.store.record.strikes["dell"] == cycle + 1)
            // Someone presses its power button.
            rig.monitor.mode = 1
            rig.run(standby: false, from: start + 200)
            #expect(rig.store.record.asleep.isEmpty)
        }
        rig.monitor.sent = []
        rig.run(standby: true, from: 5000)
        #expect(rig.monitor.sent.isEmpty)
    }

    @Test func aGoodWakeClearsStrikes() {
        let rig = Rig()
        rig.store.record.strikes = ["dell": 1]
        let power = MonitorPower(bus: rig.bus, store: rig.store, log: NullLog())
        _ = power.step(standby: true, now: 0)
        _ = power.step(standby: false, now: 100)
        #expect(rig.store.record.strikes.isEmpty)
    }

    @Test func aMonitorThatDisconnectsInStandbyGetsAStrikeAndIsWokenOnReturn() {
        let rig = Rig()
        _ = rig.power.step(standby: true, now: 0)
        rig.bus.connected = []
        rig.run(standby: true, from: 2)
        #expect(rig.store.record.strikes["dell"] == 1)
        #expect(rig.power.step(standby: false, now: 60) == nil)
        #expect(rig.store.record.asleep == ["dell"])

        rig.bus.connected = [rig.monitor]
        rig.run(standby: false, from: 5000)
        #expect(rig.monitor.mode == 1)
        #expect(rig.store.record.asleep.isEmpty)
        #expect(rig.store.record.strikes["dell"] == 1)
    }

    @Test func unpluggingLongAfterStandbyIsNoStrike() {
        let rig = Rig()
        rig.run(standby: true, from: 0)
        rig.bus.connected = []
        rig.run(standby: true, from: 3600)
        #expect(rig.store.record.strikes.isEmpty)
    }

    @Test func aMonitorConnectedWhileBlackAlsoGoesToStandby() {
        let rig = Rig()
        rig.run(standby: true, from: 0)
        let second = FakeMonitor("lg")
        rig.bus.connected.append(second)
        rig.run(standby: true, from: 100)
        #expect(second.sent == [.standby])
        #expect(rig.monitor.sent == [.standby])
    }

    @Test func stopsRetryingEventually() {
        let rig = Rig()
        rig.run(standby: true, from: 0)
        rig.monitor.wakesAfterWrites = .max
        let end = rig.run(standby: false, from: 100, until: 10_000)
        #expect(end < 100 + MonitorPower.giveUpAfter + 10)
        #expect(rig.store.record.asleep == ["dell"])
    }

    @Test func runnerWakesBeforeQuitting() {
        let rig = Rig()
        let clock = FakeClock()
        let runner = MonitorPowerRunner(power: rig.power, clock: clock)
        runner.setStandby(true)
        runner.wakeAndWait(timeout: 2)
        #expect(rig.monitor.sent.first == .standby)
        #expect(rig.monitor.mode == 1)
    }

    @Test func fileStoreRoundTripsAndIgnoresDamage() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = FileMonitorStore.url(besideJournal: folder.appendingPathComponent("dim-journal.json"))
        let store = FileMonitorStore(url: url)
        #expect(store.load() == MonitorRecord())
        var record = MonitorRecord()
        record.asleep = ["dell"]
        record.strikes = ["lg": 2]
        store.save(record)
        #expect(FileMonitorStore(url: url).load() == record)
        try Data("nonsense".utf8).write(to: url)
        #expect(store.load() == MonitorRecord())
    }
}

struct DDCPacketTests {
    private func reply(_ body: [UInt8]) -> [UInt8] {
        let bytes = [0x6E, 0x80 | UInt8(body.count)] + body
        return bytes + [bytes.reduce(0x50, ^)]
    }

    @Test func requests() {
        #expect(DDCPacket.setValue(4, code: 0xD6) == [0x84, 0x03, 0xD6, 0x00, 0x04, 0x6A])
        #expect(DDCPacket.getValue(code: 0xD6) == [0x82, 0x01, 0xD6, 0x6A])
        #expect(DDCPacket.getCapabilities(offset: 0x0120).dropLast() == [0x83, 0xF3, 0x01, 0x20])
    }

    @Test func valueReplies() {
        let good = reply([0x02, 0, 0xD6, 0, 0, 5, 0, 4])
        #expect(good.count == DDCPacket.valueReplyLength)
        #expect(DDCPacket.value(fromReply: good, code: 0xD6) == 4)
        #expect(DDCPacket.value(fromReply: good, code: 0x10) == nil)
        #expect(DDCPacket.value(fromReply: reply([0x02, 1, 0xD6, 0, 0, 5, 0, 4]), code: 0xD6) == nil)
        var damaged = good
        damaged[9] = 1
        #expect(DDCPacket.value(fromReply: damaged, code: 0xD6) == nil)
        #expect(DDCPacket.value(fromReply: [UInt8](repeating: 0, count: 11), code: 0xD6) == nil)
        #expect(DDCPacket.value(fromReply: [], code: 0xD6) == nil)
    }

    @Test func capabilitiesFragments() {
        let part = reply([0xE3, 0, 32] + Array("D6(01".utf8)) + [0, 0, 0]
        #expect(DDCPacket.capabilities(fromReply: part, offset: 32) == Array("D6(01".utf8))
        #expect(DDCPacket.capabilities(fromReply: part, offset: 0) == nil)
        #expect(DDCPacket.capabilities(fromReply: reply([0xE3, 0, 64]), offset: 64) == [])
    }

    @Test func capabilitiesListing() {
        let dell = "(prot(monitor)type(lcd)vcp(02 04 10 12 60(19 0F 11 ) D6(01 04 05) DC(00 03)))"
        #expect(DDCPacket.capabilities(dell, list: 4, for: 0xD6))
        #expect(!DDCPacket.capabilities(dell, list: 2, for: 0xD6))
        #expect(!DDCPacket.capabilities("vcp(10 D6 DC(04))", list: 4, for: 0xD6))
        #expect(DDCPacket.capabilities("vcp(10 d6(1 4))", list: 4, for: 0xD6))
    }
}
