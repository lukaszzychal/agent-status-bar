import Foundation

/// The app speaks Polish or English. macOS picks the language: the system order, or the per-app
/// choice in System Settings > General > Language & Region > Applications.
enum UILanguage: String, Sendable {
    case pl, en

    static let current: UILanguage = {
        // In the .app bundle (CFBundleLocalizations) macOS resolves the per-app choice; `swift run` has no bundle.
        let bundled = Bundle.main.object(forInfoDictionaryKey: "CFBundleLocalizations") != nil
        return resolve(bundled ? Bundle.main.preferredLocalizations : Locale.preferredLanguages)
    }()

    /// First supported language in the author's order; English for everything else.
    static func resolve(_ preferred: [String]) -> UILanguage {
        for code in preferred {
            if code.hasPrefix("pl") { return .pl }
            if code.hasPrefix("en") { return .en }
        }
        return .en
    }

    var locale: Locale { Locale(identifier: self == .pl ? "pl_PL" : "en_US") }
}

/// One user-facing text in both languages, written side by side so neither is forgotten.
func tr(_ pl: String, _ en: String) -> String {
    UILanguage.current == .pl ? pl : en
}
