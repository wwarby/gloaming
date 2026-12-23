import DimCore
import Foundation

/// Which language the app is in. The choice is stored where macOS keeps its
/// own per-app language (System Settings › General › Language & Region ›
/// Applications), so the two always agree and Sparkle's windows follow it
/// from the next launch.
enum LanguageChoice {
    private static let key = "AppleLanguages"

    /// The menu code of the app's own language, nil to follow the Mac.
    static var current: String? {
        get {
            let domain = UserDefaults.standard.persistentDomain(forName: AppController.bundleID)
            guard let own = domain?[key] as? [String], !own.isEmpty else { return nil }
            return AppLanguage.menuCode(for: bestMatch(for: own))
        }
        set {
            if let newValue {
                UserDefaults.standard.set([newValue], forKey: key)
            } else {
                UserDefaults.standard.removeObject(forKey: key)
            }
        }
    }

    /// Text in the app's own language if it has one, else in the first of the
    /// Mac's preferred languages that Gloaming is translated into.
    static func localizer() -> Localizer {
        let preferred = UserDefaults.standard.stringArray(forKey: key) ?? Locale.preferredLanguages
        return Localizer(code: bestMatch(for: preferred), in: .main)
    }

    private static func bestMatch(for languages: [String]) -> String {
        Bundle.preferredLocalizations(from: Bundle.main.localizations.filter { $0 != "Base" }, forPreferences: languages).first ?? "en"
    }
}
