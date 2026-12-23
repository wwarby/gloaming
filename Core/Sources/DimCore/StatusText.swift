import Foundation

/// Human-readable strings for the menu, kept here so they're unit-tested.
public struct Format {
    let text: Localizer

    public init(_ text: Localizer) { self.text = text }

    public func duration(_ seconds: TimeInterval) -> String {
        let s = Int(max(0, seconds).rounded())
        if s < 60 { return text("%lld s", s) }
        let m = s / 60
        if m < 60 { return text("%lld min", m) }
        let h = m / 60, rem = m % 60
        return rem == 0 ? text("%lld h", h) : text("%1$lld h %2$lld min", h, rem)
    }

    public func percent(_ value: Double) -> String {
        Int((value * 100).rounded()).formatted(.percent.locale(text.locale))
    }
}

public enum StatusText {
    /// The first line of the menu.
    /// - Parameter pauseRemaining: seconds left in a pause; `.infinity` for
    ///   "until resumed"; nil when not paused.
    public static func describe(phase: DimEngine.Phase, settings: DimSettings, pauseRemaining: TimeInterval?,
                                text: Localizer) -> String {
        let format = Format(text)
        switch phase {
        case .off:
            guard settings.dimmingEnabled, let remaining = pauseRemaining else { return text("Dimming is off") }
            if !remaining.isFinite { return text("Paused until resumed") }
            // Round up to whole minutes so a pause never reads "0 s".
            return text("Paused for %@", format.duration(max(60, (remaining / 60).rounded(.up) * 60)))
        case .watching:
            return text("Dims after %@ idle", format.duration(settings.dimDelay))
        case .dimming, .dimmed:
            return text("Dimmed")
        case .blacking, .black:
            return text("Screen black")
        }
    }
}
