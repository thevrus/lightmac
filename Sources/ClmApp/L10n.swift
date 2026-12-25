import Foundation

/// How user-facing words reach the screen in other languages. See docs/localization.md.
///
/// The catalog is `Localization/Localizable.xcstrings` (source language English). A key is the English
/// sentence itself, so `L10n.t("Scan your Mac")` reads as the final English text and still finds its
/// translation. Sentences with values use one format key for the whole sentence
/// (`L10n.t("Moved %@ to the Trash", size)`); never join translated pieces with concatenation, because
/// word order differs between languages. Counts go through the plural helpers below, never `+ "s"`.
enum L10n {
    /// The bundle that holds the compiled strings before a language choice narrows it. In the packaged
    /// app that is the app bundle (`scripts/release` copies the .lproj folders into Contents/Resources);
    /// under `swift run` and in tests it is this target's SwiftPM bundle. With neither, lookups fall
    /// back to the key, which is the English text, so the app still reads correctly.
    private static let baseBundle: Bundle = {
        if Bundle.main.url(forResource: "Localizable", withExtension: "strings") != nil { return .main }
        return .module
    }()

    /// The language picked in Settings (`AppLanguage`), when this bundle ships it; `nil` follows the Mac.
    /// An unknown or unshipped code reads as `nil`, never as a missing bundle.
    static var overrideCode: String? { resolveOverride(UserDefaults.standard) }

    /// `overrideCode` against any defaults store, so tests never disturb the real pick while running.
    static func resolveOverride(_ defaults: UserDefaults) -> String? {
        guard let code = defaults.string(forKey: AppLanguage.defaultsKey),
            AppLanguage(rawValue: code)?.code == code,
            baseBundle.url(forResource: code, withExtension: "lproj") != nil
        else { return nil }
        return code
    }

    /// The strings to read now: the picked language's own .lproj when there is a pick, else the base
    /// bundle, whose localization follows the Mac. Resolved per call, so a Settings change applies at
    /// once wherever a view next redraws; a full relaunch switches the rest.
    static var bundle: Bundle { bundle(forCode: overrideCode) }

    /// The bundle for one picked code, or the base bundle when there is no pick or it does not ship.
    static func bundle(forCode code: String?) -> Bundle {
        guard let code,
            let lproj = baseBundle.url(forResource: code, withExtension: "lproj"),
            let picked = Bundle(url: lproj)
        else { return baseBundle }
        return picked
    }

    /// The locale numbers and plurals are formatted in: the pick when there is one, else the Mac's.
    /// Plural variants must be picked by the language the strings are in, not the Mac's: French rules
    /// would take Spanish's singular at 0, for example.
    static var locale: Locale { overrideCode.map(Locale.init(identifier:)) ?? Locale.current }

    /// The translation of a whole string, or the string itself when there is none yet.
    static func t(_ key: String) -> String {
        NSLocalizedString(key, bundle: bundle, comment: "")
    }

    /// The translation of a format key, filled with `args` in the chosen locale. The catalog entry
    /// carries the placeholders (%@, %lld, %1$@), so a translation may reorder the values.
    static func t(_ key: String, _ args: CVarArg...) -> String {
        String(format: t(key), locale: locale, arguments: args)
    }

    // Plural helpers. Each body is one literal interpolation on purpose: Foundation picks the catalog's
    // plural variant for the count and the chosen language (spike-verified; a variable key would miss).

    static func items(_ n: Int) -> String { String(localized: "\(n) items", bundle: bundle, locale: locale) }
    static func apps(_ n: Int) -> String { String(localized: "\(n) apps", bundle: bundle, locale: locale) }
    static func cleans(_ n: Int) -> String { String(localized: "\(n) cleans", bundle: bundle, locale: locale) }
    static func copies(_ n: Int) -> String { String(localized: "\(n) copies", bundle: bundle, locale: locale) }
    static func groups(_ n: Int) -> String { String(localized: "\(n) groups", bundle: bundle, locale: locale) }
    static func folders(_ n: Int) -> String { String(localized: "\(n) folders", bundle: bundle, locale: locale) }
    static func tasks(_ n: Int) -> String { String(localized: "\(n) tasks finished", bundle: bundle, locale: locale) }
    static func lists(_ n: Int) -> String { String(localized: "\(n) lists", bundle: bundle, locale: locale) }
    static func files(_ n: Int) -> String { String(localized: "\(n) files", bundle: bundle, locale: locale) }
    static func processes(_ n: Int) -> String { String(localized: "\(n) processes", bundle: bundle, locale: locale) }
}
