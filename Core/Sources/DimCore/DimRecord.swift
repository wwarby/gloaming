import Foundation

/// What the screen looked like before dimming began.
public struct DimRecord: Codable, Equatable, Sendable {
    public struct Entry: Codable, Equatable, Sendable {
        public var id: DisplayID
        public var isBuiltin: Bool
        public var brightness: Float
        public init(id: DisplayID, isBuiltin: Bool, brightness: Float) {
            self.id = id
            self.isBuiltin = isBuiltin
            self.brightness = brightness
        }
    }

    public var dimmedAt: Date
    public var displays: [Entry]

    public init(dimmedAt: Date, displays: [Entry]) {
        self.dimmedAt = dimmedAt
        self.displays = displays
    }
}

public enum Restorer {
    /// Puts back every backlight in `record`. A display whose id changed
    /// (ids can change across reboots) is matched by being the built-in one.
    /// Returns the number of displays restored.
    @discardableResult
    public static func restore(_ record: DimRecord, using displays: DisplayControlling, log: EventLog) -> Int {
        let online = displays.onlineDisplays()
        var restored = 0
        var used = Set<DisplayID>()
        for entry in record.displays {
            var target: DisplayID?
            if online.contains(where: { $0.id == entry.id }) {
                target = entry.id
            } else if entry.isBuiltin, let builtin = online.first(where: { $0.isBuiltin && !used.contains($0.id) }) {
                target = builtin.id
            }
            guard let id = target else {
                log.log("restore: display \(entry.id) is offline, skipped")
                continue
            }
            used.insert(id)
            if displays.setBacklight(entry.brightness, of: id) {
                restored += 1
            } else {
                log.log("restore: setting backlight on display \(id) failed")
            }
        }
        displays.restoreGamma()
        return restored
    }
}
