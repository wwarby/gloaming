import Foundation

/// Looks text up in one language's strings. Keys are the English text, so
/// anything missing reads in English rather than as a code name.
///
/// The app passes the chosen language's `.lproj` instead of relying on
/// `Bundle.main`, so the menu changes language without a relaunch.
public struct Localizer {
    public let locale: Locale
    private let bundle: Bundle?

    /// English, with no lookups.
    public init() {
        locale = Locale(identifier: "en")
        bundle = nil
    }

    /// - Parameter code: a language in `bundle`, such as "pt-BR".
    public init(code: String, in bundle: Bundle) {
        locale = Locale(identifier: code)
        self.bundle = bundle.path(forResource: code, ofType: "lproj").flatMap(Bundle.init(path:))
    }

    public func callAsFunction(_ key: String, _ arguments: CVarArg...) -> String {
        let text = bundle?.localizedString(forKey: key, value: key, table: nil) ?? key
        return arguments.isEmpty ? text : String(format: text, locale: locale, arguments: arguments)
    }
}
