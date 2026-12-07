import Foundation

public struct DimSettings: Codable, Equatable, Sendable {
    /// Hold power assertions so the display and system never idle-sleep,
    /// which also means the lock screen never appears.
    public var keepAwake: Bool = true
    /// Dim and blacken the screen when the user is idle.
    public var dimmingEnabled: Bool = true
    /// Idle seconds before stage 1 (dim) starts.
    public var dimDelay: TimeInterval = 120
    /// Further idle seconds after the dim delay before stage 2 (black).
    /// nil means never go fully black.
    public var blackDelay: TimeInterval? = 180
    /// Backlight level for stage 1, 0...1. Never brightens a dimmer screen.
    public var dimLevel: Double = 0.10
    /// Seconds each stage takes to fade in.
    public var fadeDuration: TimeInterval = 3
    /// Only real hardware input wakes the screen; input synthesised by
    /// agents is ignored, so it stays dark while they work.
    public var ignoreSyntheticInput: Bool = true

    public init() {}

    private enum CodingKeys: String, CodingKey {
        case keepAwake, dimmingEnabled, dimDelay, blackDelay, dimLevel, fadeDuration, ignoreSyntheticInput
    }

    /// Missing keys take their defaults, so adding a setting never resets
    /// the others.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = DimSettings()
        keepAwake = try c.decodeIfPresent(Bool.self, forKey: .keepAwake) ?? d.keepAwake
        dimmingEnabled = try c.decodeIfPresent(Bool.self, forKey: .dimmingEnabled) ?? d.dimmingEnabled
        dimDelay = try c.decodeIfPresent(TimeInterval.self, forKey: .dimDelay) ?? d.dimDelay
        blackDelay = c.contains(.blackDelay) ? try c.decodeIfPresent(TimeInterval.self, forKey: .blackDelay) : d.blackDelay
        dimLevel = try c.decodeIfPresent(Double.self, forKey: .dimLevel) ?? d.dimLevel
        fadeDuration = try c.decodeIfPresent(TimeInterval.self, forKey: .fadeDuration) ?? d.fadeDuration
        ignoreSyntheticInput = try c.decodeIfPresent(Bool.self, forKey: .ignoreSyntheticInput) ?? d.ignoreSyntheticInput
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(keepAwake, forKey: .keepAwake)
        try c.encode(dimmingEnabled, forKey: .dimmingEnabled)
        try c.encode(dimDelay, forKey: .dimDelay)
        // Explicit null records "never go black", distinct from a missing key.
        try c.encode(blackDelay, forKey: .blackDelay)
        try c.encode(dimLevel, forKey: .dimLevel)
        try c.encode(fadeDuration, forKey: .fadeDuration)
        try c.encode(ignoreSyntheticInput, forKey: .ignoreSyntheticInput)
    }

    public static let dimDelayChoices: [TimeInterval] = [60, 120, 300, 600, 900, 1800]
    public static let blackDelayChoices: [TimeInterval?] = [nil, 60, 120, 180, 300, 600, 900, 1800]
    public static let dimLevelChoices: [Double] = [0, 0.05, 0.10, 0.20, 0.30, 0.50]
    public static let fadeChoices: [TimeInterval] = [0, 1, 3, 5, 10]

    /// Clamps values loaded from disk so a corrupt file can't produce an
    /// instant blackout loop or a negative delay.
    public func sanitized() -> DimSettings {
        var s = self
        s.dimDelay = max(10, min(dimDelay, 24 * 3600))
        if let b = blackDelay { s.blackDelay = max(0, min(b, 24 * 3600)) }
        s.dimLevel = max(0, min(dimLevel, 1))
        s.fadeDuration = max(0, min(fadeDuration, 60))
        return s
    }
}
