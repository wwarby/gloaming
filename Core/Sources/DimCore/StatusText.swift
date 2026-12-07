import Foundation

/// Human-readable strings for the menu, kept here so they're unit-tested.
public enum Format {
    public static func duration(_ seconds: TimeInterval) -> String {
        let s = Int(max(0, seconds).rounded())
        if s < 60 { return "\(s) s" }
        let m = s / 60
        if m < 60 { return "\(m) min" }
        let h = m / 60, rem = m % 60
        return rem == 0 ? "\(h) h" : "\(h) h \(rem) min"
    }

    public static func percent(_ value: Double) -> String { "\(Int((value * 100).rounded()))%" }
}

public enum StatusText {
    /// The first line of the menu.
    /// - Parameter pauseRemaining: seconds left in a pause; `.infinity` for
    ///   "until resumed"; nil when not paused.
    public static func describe(phase: DimEngine.Phase, settings: DimSettings, pauseRemaining: TimeInterval?) -> String {
        switch phase {
        case .off:
            guard settings.dimmingEnabled, let remaining = pauseRemaining else { return "Dimming is off" }
            if !remaining.isFinite { return "Paused until resumed" }
            // Round up to whole minutes so a pause never reads "0 s".
            return "Paused for \(Format.duration(max(60, (remaining / 60).rounded(.up) * 60)))"
        case .watching:
            return "Dims after \(Format.duration(settings.dimDelay)) idle"
        case .dimming, .dimmed:
            return "Dimmed"
        case .blacking, .black:
            return "Screen black"
        }
    }
}
