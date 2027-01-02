import CryptoKit
import DimCore
import Foundation
import IOKit

/// Reaches external monitors over DDC/CI through the private IOAVService
/// calls (Apple silicon only), loaded with dlsym so that a Mac without them
/// simply has no controllable monitors.
public final class DDCBus: MonitorBus {
    fileprivate typealias Create = @convention(c) (CFAllocator?, io_service_t) -> Unmanaged<CFTypeRef>?
    fileprivate typealias CopyEDID = @convention(c) (CFTypeRef, UnsafeMutablePointer<Unmanaged<CFData>?>) -> IOReturn
    fileprivate typealias Transfer = @convention(c) (CFTypeRef, UInt32, UInt32, UnsafeMutableRawPointer, UInt32) -> IOReturn

    fileprivate struct Calls {
        let create: Create
        let copyEDID: CopyEDID
        let read: Transfer
        let write: Transfer
    }

    private let calls: Calls?

    public init(log: EventLog) {
        calls = Self.loadCalls()
        if calls == nil { log.log("IOAVService unavailable; external monitors stay on") }
    }

    public var isAvailable: Bool { calls != nil }

    public func monitors() -> [MonitorLink] {
        guard let calls else { return [] }
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("DCPAVServiceProxy"), &iterator) == KERN_SUCCESS else { return [] }
        defer { IOObjectRelease(iterator) }

        var links: [DDCLink] = []
        var seen: [String: Int] = [:]
        while case let entry = IOIteratorNext(iterator), entry != 0 {
            defer { IOObjectRelease(entry) }
            let location = IORegistryEntryCreateCFProperty(entry, "Location" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? String
            guard location == "External", let service = calls.create(kCFAllocatorDefault, entry)?.takeRetainedValue() else { continue }
            var edid: Unmanaged<CFData>?
            guard calls.copyEDID(service, &edid) == kIOReturnSuccess, let data = edid?.takeRetainedValue() as Data?, !data.isEmpty else { continue }
            // Hashed: the EDID holds the monitor's serial number.
            var key = SHA256.hash(data: data).prefix(8).map { String(format: "%02x", $0) }.joined()
            seen[key, default: 0] += 1
            if let n = seen[key], n > 1 { key += "-\(n)" }
            links.append(DDCLink(key: key, service: service, calls: calls))
        }
        return links
    }

    private static func loadCalls() -> Calls? {
        for path in ["/System/Library/Frameworks/IOKit.framework/IOKit", "/System/Library/Frameworks/CoreDisplay.framework/CoreDisplay"] {
            guard let handle = dlopen(path, RTLD_NOW),
                  let create = dlsym(handle, "IOAVServiceCreateWithService"),
                  let copyEDID = dlsym(handle, "IOAVServiceCopyEDID"),
                  let read = dlsym(handle, "IOAVServiceReadI2C"),
                  let write = dlsym(handle, "IOAVServiceWriteI2C") else { continue }
            return Calls(create: unsafeBitCast(create, to: Create.self),
                         copyEDID: unsafeBitCast(copyEDID, to: CopyEDID.self),
                         read: unsafeBitCast(read, to: Transfer.self),
                         write: unsafeBitCast(write, to: Transfer.self))
        }
        return nil
    }
}

final class DDCLink: MonitorLink {
    private static let chip: UInt32 = 0x37
    private static let address: UInt32 = 0x51
    private static let writeGap: TimeInterval = 0.02
    private static let replyWait: TimeInterval = 0.05
    private static let attempts = 3
    /// Far longer than any real capabilities string.
    private static let maxCapabilities = 4096

    let key: String
    private let service: CFTypeRef
    private let calls: DDCBus.Calls

    fileprivate init(key: String, service: CFTypeRef, calls: DDCBus.Calls) {
        self.key = key
        self.service = service
        self.calls = calls
    }

    func supportsStandby() -> Bool? {
        capabilities().map {
            DDCPacket.capabilities($0, list: MonitorPowerMode.standby.rawValue, for: DDCPacket.powerModeCode)
        }
    }

    func powerMode() -> UInt8? {
        ask(DDCPacket.getValue(code: DDCPacket.powerModeCode), replyLength: DDCPacket.valueReplyLength) {
            DDCPacket.value(fromReply: $0, code: DDCPacket.powerModeCode)
        }.map { UInt8($0 & 0xFF) }
    }

    func setPowerMode(_ mode: MonitorPowerMode) {
        // Sent twice: monitors miss the odd message, and repeats are harmless.
        for _ in 0..<2 {
            _ = send(DDCPacket.setValue(UInt16(mode.rawValue), code: DDCPacket.powerModeCode))
            Thread.sleep(forTimeInterval: Self.writeGap)
        }
    }

    private func capabilities() -> String? {
        var text: [UInt8] = []
        while text.count < Self.maxCapabilities {
            let offset = UInt16(text.count)
            guard let part = ask(DDCPacket.getCapabilities(offset: offset), replyLength: DDCPacket.capabilitiesReplyLength, parse: {
                DDCPacket.capabilities(fromReply: $0, offset: offset)
            }) else { return nil }
            if part.isEmpty { break }
            text += part
        }
        return text.isEmpty ? nil : String(decoding: text, as: UTF8.self)
    }

    private func ask<T>(_ request: [UInt8], replyLength: Int, parse: ([UInt8]) -> T?) -> T? {
        for _ in 0..<Self.attempts {
            guard send(request) else { continue }
            Thread.sleep(forTimeInterval: Self.replyWait)
            var reply = [UInt8](repeating: 0, count: replyLength)
            guard calls.read(service, Self.chip, Self.address, &reply, UInt32(replyLength)) == kIOReturnSuccess else { continue }
            if let answer = parse(reply) { return answer }
        }
        return nil
    }

    private func send(_ packet: [UInt8]) -> Bool {
        var packet = packet
        return calls.write(service, Self.chip, Self.address, &packet, UInt32(packet.count)) == kIOReturnSuccess
    }
}
