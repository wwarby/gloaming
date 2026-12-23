import Foundation

/// A choice in the Language menu, named in its own language so it can be
/// found by someone who can't read the current one.
public struct AppLanguage: Identifiable, Equatable, Sendable {
    public let code: String
    public let name: String
    public var id: String { code }

    /// The same list as the website (docs/_data/languages.yml);
    /// scripts/check-translations.py keeps the two in step.
    public static let all: [AppLanguage] = [
        AppLanguage(code: "en", name: "English"),
        AppLanguage(code: "af", name: "Afrikaans"),
        AppLanguage(code: "am", name: "አማርኛ"),
        AppLanguage(code: "ar", name: "العربية"),
        AppLanguage(code: "bg", name: "Български"),
        AppLanguage(code: "bn", name: "বাংলা"),
        AppLanguage(code: "ca", name: "Català"),
        AppLanguage(code: "cs", name: "Čeština"),
        AppLanguage(code: "da", name: "Dansk"),
        AppLanguage(code: "de", name: "Deutsch"),
        AppLanguage(code: "el", name: "Ελληνικά"),
        AppLanguage(code: "es", name: "Español (España)"),
        AppLanguage(code: "es-419", name: "Español (Latinoamérica)"),
        AppLanguage(code: "et", name: "Eesti"),
        AppLanguage(code: "fa", name: "فارسی"),
        AppLanguage(code: "fi", name: "Suomi"),
        AppLanguage(code: "fr", name: "Français (France)"),
        AppLanguage(code: "fr-CA", name: "Français (Canada)"),
        AppLanguage(code: "gu", name: "ગુજરાતી"),
        AppLanguage(code: "he", name: "עברית"),
        AppLanguage(code: "hi", name: "हिन्दी"),
        AppLanguage(code: "hr", name: "Hrvatski"),
        AppLanguage(code: "hu", name: "Magyar"),
        AppLanguage(code: "id", name: "Bahasa Indonesia"),
        AppLanguage(code: "is", name: "Íslenska"),
        AppLanguage(code: "it", name: "Italiano"),
        AppLanguage(code: "ja", name: "日本語"),
        AppLanguage(code: "kk", name: "Қазақ тілі"),
        AppLanguage(code: "kn", name: "ಕನ್ನಡ"),
        AppLanguage(code: "ko", name: "한국어"),
        AppLanguage(code: "lt", name: "Lietuvių"),
        AppLanguage(code: "lv", name: "Latviešu"),
        AppLanguage(code: "mk", name: "Македонски"),
        AppLanguage(code: "ml", name: "മലയാളം"),
        AppLanguage(code: "mr", name: "मराठी"),
        AppLanguage(code: "ms", name: "Bahasa Melayu"),
        AppLanguage(code: "nl", name: "Nederlands"),
        AppLanguage(code: "no", name: "Norsk"),
        AppLanguage(code: "pa", name: "ਪੰਜਾਬੀ"),
        AppLanguage(code: "pl", name: "Polski"),
        AppLanguage(code: "pt-BR", name: "Português (Brasil)"),
        AppLanguage(code: "pt-PT", name: "Português (Portugal)"),
        AppLanguage(code: "ro", name: "Română"),
        AppLanguage(code: "ru", name: "Русский"),
        AppLanguage(code: "sk", name: "Slovenčina"),
        AppLanguage(code: "sl", name: "Slovenščina"),
        AppLanguage(code: "sr", name: "Српски"),
        AppLanguage(code: "sv", name: "Svenska"),
        AppLanguage(code: "ta", name: "தமிழ்"),
        AppLanguage(code: "te", name: "తెలుగు"),
        AppLanguage(code: "th", name: "ไทย"),
        AppLanguage(code: "tr", name: "Türkçe"),
        AppLanguage(code: "uk", name: "Українська"),
        AppLanguage(code: "ur", name: "اردو"),
        AppLanguage(code: "vi", name: "Tiếng Việt"),
        AppLanguage(code: "zh-Hans", name: "简体中文"),
        AppLanguage(code: "zh-Hant", name: "繁體中文（台灣）"),
        AppLanguage(code: "zh-HK", name: "繁體中文（香港）"),
    ]

    /// The menu choice for a localisation. The regional Englishes are picked
    /// up from the Mac's settings but share one entry in the menu, and Xcode
    /// compiles the catalog's "no" (Norwegian) into "nb" (Bokmål).
    public static func menuCode(for localization: String) -> String {
        if localization == "nb" { return "no" }
        return localization.hasPrefix("en-") ? "en" : localization
    }
}
