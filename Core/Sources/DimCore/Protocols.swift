import Foundation

public typealias DisplayID = UInt32

/// Monotonic time for scheduling, plus wall-clock time for records that
/// outlive the process (the restore journal is read by the watchdog and by
/// the next launch).
public protocol Clock: AnyObject {
    var now: TimeInterval { get }
    var date: Date { get }
}

/// How long the user has been idle.
@MainActor
public protocol IdleSource: AnyObject {
    /// - Parameter hardwareOnly: count only real keyboard/trackpad/mouse
    ///   input, ignoring events synthesised by other processes (agents).
    func secondsSinceLastInput(hardwareOnly: Bool) -> TimeInterval
}

public struct DisplayInfo: Equatable, Sendable {
    public var id: DisplayID
    public var isBuiltin: Bool
    public init(id: DisplayID, isBuiltin: Bool) {
        self.id = id
        self.isBuiltin = isBuiltin
    }
}

/// Reads and writes display light output. Implementations must never throw
/// or crash: they report failure by returning nil/false.
public protocol DisplayControlling: AnyObject {
    func onlineDisplays() -> [DisplayInfo]
    /// Hardware backlight level 0...1, or nil if this display's backlight
    /// can't be controlled (external monitors, DisplayServices missing).
    func backlight(of id: DisplayID) -> Float?
    @discardableResult func setBacklight(_ value: Float, of id: DisplayID) -> Bool
    /// Scales the display's colour transfer table: 1 = untouched, 0 = black.
    /// Screenshots are unaffected because the table applies after capture.
    @discardableResult func setGamma(scale: Float, of id: DisplayID) -> Bool
    /// Puts every display's transfer table back to its ColorSync default.
    func restoreGamma()
}

/// Persists "we dimmed, these were the brightness levels" so that a crash,
/// a kill or a hang can't leave the screen dark.
public protocol RestoreJournal: AnyObject {
    func save(_ record: DimRecord)
    func load() -> DimRecord?
    func clear()
}

public protocol EventLog: AnyObject {
    func log(_ message: String)
}

public final class NullLog: EventLog {
    public init() {}
    public func log(_ message: String) {}
}
