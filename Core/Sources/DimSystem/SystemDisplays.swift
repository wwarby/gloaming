import CoreGraphics
import DimCore
import Foundation

/// Real display control.
///
/// Backlight: the private DisplayServices framework, loaded at runtime with
/// dlopen/dlsym so a missing or changed framework degrades to gamma dimming
/// instead of failing to launch. Works for the built-in panel (and Apple
/// displays that DisplayServices supports).
///
/// Gamma: CGSetDisplayTransferByTable, scaling the table captured when we
/// first touched the display. WindowServer reverts it automatically when our
/// process exits, which makes gamma inherently crash-safe.
public final class SystemDisplays: DisplayControlling {
    private typealias GetBrightness = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
    private typealias SetBrightness = @convention(c) (CGDirectDisplayID, Float) -> Int32

    private let getBrightness: GetBrightness?
    private let setBrightness: SetBrightness?
    private let log: EventLog
    private var originalTables: [DisplayID: ([CGGammaValue], [CGGammaValue], [CGGammaValue])] = [:]

    public static let frameworkPath = "/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices"

    public init(log: EventLog) {
        self.log = log
        if let handle = dlopen(Self.frameworkPath, RTLD_NOW),
           let get = dlsym(handle, "DisplayServicesGetBrightness"),
           let set = dlsym(handle, "DisplayServicesSetBrightness") {
            getBrightness = unsafeBitCast(get, to: GetBrightness.self)
            setBrightness = unsafeBitCast(set, to: SetBrightness.self)
        } else {
            getBrightness = nil
            setBrightness = nil
            log.log("DisplayServices unavailable; all displays will use gamma dimming")
        }
    }

    public var hasDisplayServices: Bool { getBrightness != nil }

    public func onlineDisplays() -> [DisplayInfo] {
        var ids = [CGDirectDisplayID](repeating: 0, count: 16)
        var count: UInt32 = 0
        guard CGGetOnlineDisplayList(UInt32(ids.count), &ids, &count) == .success else { return [] }
        return ids.prefix(Int(count))
            // Skip mirrored secondaries: the mirror source covers them.
            .filter { CGDisplayMirrorsDisplay($0) == kCGNullDirectDisplay }
            .map { DisplayInfo(id: $0, isBuiltin: CGDisplayIsBuiltin($0) != 0) }
    }

    public func backlight(of id: DisplayID) -> Float? {
        guard let getBrightness else { return nil }
        var value: Float = -1
        guard getBrightness(id, &value) == 0, value.isFinite, (0...1).contains(value) else { return nil }
        return value
    }

    public func setBacklight(_ value: Float, of id: DisplayID) -> Bool {
        // DisplayServices reports success even for ids that don't exist.
        guard let setBrightness, Self.isOnline(id) else { return false }
        let clamped = max(0, min(1, value))
        return setBrightness(id, clamped) == 0
    }

    public func setGamma(scale: Float, of id: DisplayID) -> Bool {
        let scale = max(0, min(1, scale))
        guard Self.isOnline(id) else { return false }
        if originalTables[id] == nil {
            guard let tables = Self.readTables(id) else {
                log.log("gamma: could not read transfer table for display \(id)")
                return false
            }
            originalTables[id] = tables
        }
        guard let (r, g, b) = originalTables[id] else { return false }
        var rs = r.map { $0 * scale }, gs = g.map { $0 * scale }, bs = b.map { $0 * scale }
        let result = CGSetDisplayTransferByTable(id, UInt32(rs.count), &rs, &gs, &bs)
        if result != .success { log.log("gamma: set failed on display \(id): \(result.rawValue)") }
        return result == .success
    }

    public func restoreGamma() {
        CGDisplayRestoreColorSyncSettings()
        originalTables = [:]
    }

    /// Online at all, including mirror secondaries (which `onlineDisplays()`
    /// leaves out of dimming but which must still be restorable).
    static func isOnline(_ id: DisplayID) -> Bool {
        var ids = [CGDirectDisplayID](repeating: 0, count: 16)
        var count: UInt32 = 0
        guard CGGetOnlineDisplayList(UInt32(ids.count), &ids, &count) == .success else { return false }
        return ids.prefix(Int(count)).contains(id)
    }

    private static func readTables(_ id: DisplayID) -> ([CGGammaValue], [CGGammaValue], [CGGammaValue])? {
        let capacity = CGDisplayGammaTableCapacity(id)
        guard capacity > 0 else { return nil }
        var r = [CGGammaValue](repeating: 0, count: Int(capacity))
        var g = r, b = r
        var count: UInt32 = 0
        guard CGGetDisplayTransferByTable(id, capacity, &r, &g, &b, &count) == .success, count > 0 else { return nil }
        return (Array(r.prefix(Int(count))), Array(g.prefix(Int(count))), Array(b.prefix(Int(count))))
    }
}
