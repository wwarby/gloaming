import Foundation

/// How far into each stage the screen is. Both 0 = normal.
public struct Appearance: Equatable, Sendable {
    /// Stage 1: 0 = original brightness, 1 = fully dimmed.
    public var dim: Double
    /// Stage 2: 0 = dimmed, 1 = black.
    public var black: Double

    public init(dim: Double, black: Double) {
        self.dim = dim
        self.black = black
    }

    public static let normal = Appearance(dim: 0, black: 0)
    public var isNormal: Bool { dim <= 0 && black <= 0 }
    public var isFading: Bool { (dim > 0 && dim < 1) || (black > 0 && black < 1) }

    /// The appearance for a given (effective) idle time.
    public static func forIdle(_ idle: TimeInterval, settings: DimSettings) -> Appearance {
        let dim = progress(idle - settings.dimDelay, over: settings.fadeDuration)
        guard let blackDelay = settings.blackDelay else {
            return Appearance(dim: dim, black: 0)
        }
        let black = progress(idle - settings.dimDelay - blackDelay, over: settings.fadeDuration)
        return Appearance(dim: dim, black: black)
    }

    static func progress(_ elapsed: TimeInterval, over duration: TimeInterval) -> Double {
        if elapsed <= 0 { return elapsed == 0 && duration <= 0 ? 1 : 0 }
        if duration <= 0 { return 1 }
        return min(1, elapsed / duration)
    }
}

/// What to set on one display for a given appearance.
public struct DisplayTarget: Equatable, Sendable {
    /// nil = leave the backlight alone (display has no controllable backlight).
    public var backlight: Float?
    public var gamma: Float

    public init(backlight: Float?, gamma: Float) {
        self.backlight = backlight
        self.gamma = gamma
    }

    /// - Parameter original: the backlight before dimming, or nil when the
    ///   display has no controllable backlight and must be dimmed by gamma.
    public static func make(original: Float?, appearance a: Appearance, dimLevel: Double) -> DisplayTarget {
        let dim = Float(a.dim), black = Float(a.black), level = Float(dimLevel)
        if let original {
            let dimmedTo = min(original, level)
            let stage1 = original + (dimmedTo - original) * dim
            // Stage 2 takes the backlight to 0 and, because a backlight at 0
            // can still glow faintly, also fades the transfer table to black.
            return DisplayTarget(backlight: stage1 * (1 - black), gamma: 1 - black)
        }
        let stage1 = 1 + (level - 1) * dim
        return DisplayTarget(backlight: nil, gamma: stage1 * (1 - black))
    }
}
