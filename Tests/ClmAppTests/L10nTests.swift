// The string catalog behind L10n: English is the key, German, Spanish, French and Japanese prove
// the other languages resolve, and counts pick their plural form. Nothing here depends on the Mac's
// own language setting: the checks read each .lproj bundle directly.
import Foundation
import Testing

@testable import ClmApp

/// The `<code>.lproj` inside the catalog bundle, before any language pick narrows it (the app bundle
/// in a package, else the target's SwiftPM bundle). Read from the base bundle directly so a pick made
/// by another test can never hide a language from these checks.
private func localeBundle(_ code: String) -> Bundle? {
    let base = Bundle.main.url(forResource: "Localizable", withExtension: "strings") != nil ? Bundle.main : Bundle.module
    return base.url(forResource: code, withExtension: "lproj").flatMap(Bundle.init(url:))
}

private func germanBundle() -> Bundle? { localeBundle("de") }

@Test func englishKeysReadAsThemselves() {
    #expect(L10n.t("Scan your Mac") == "Scan your Mac")
    #expect(L10n.t("Moved %@ to the Trash", "2 GB") == "Moved 2 GB to the Trash")
    #expect(itemCount(1) == "1 item")
    #expect(itemCount(5) == "5 items")
    #expect(L10n.apps(3) == "3 apps")
}

@Test func germanTranslationsResolve() throws {
    let german = try #require(germanBundle())
    #expect(NSLocalizedString("Scan your Mac", bundle: german, comment: "") == "Scanne deinen Mac")
    #expect(NSLocalizedString("Clean", bundle: german, comment: "") == "Bereinigen")
    #expect(
        String(
            format: NSLocalizedString("Moved %@ to the Trash", bundle: german, comment: ""),
            locale: Locale(identifier: "de"), arguments: ["2 GB"]) == "2 GB in den Papierkorb gelegt")
}

@Test func germanPluralsPickTheirForm() throws {
    let german = try #require(germanBundle())
    #expect(String(localized: "\(1) items", bundle: german, locale: Locale(identifier: "de")) == "1 Element")
    #expect(String(localized: "\(5) items", bundle: german, locale: Locale(identifier: "de")) == "5 Elemente")
}

@Test func spanishTranslationsResolve() throws {
    let spanish = try #require(localeBundle("es"))
    #expect(NSLocalizedString("Scan your Mac", bundle: spanish, comment: "") == "Escanea tu Mac")
    #expect(NSLocalizedString("Clean", bundle: spanish, comment: "") == "Limpiar")
    #expect(
        String(
            format: NSLocalizedString("Moved %@ to the Trash", bundle: spanish, comment: ""),
            locale: Locale(identifier: "es"), arguments: ["2 GB"]) == "2 GB se movió a la Papelera")
}

@Test func frenchTranslationsResolve() throws {
    let french = try #require(localeBundle("fr"))
    #expect(NSLocalizedString("Scan your Mac", bundle: french, comment: "") == "Analyse ton Mac")
    #expect(NSLocalizedString("Clean", bundle: french, comment: "") == "Nettoyer")
    #expect(
        String(
            format: NSLocalizedString("Moved %@ to the Trash", bundle: french, comment: ""),
            locale: Locale(identifier: "fr"), arguments: ["2 GB"]) == "2 GB déplacé vers la Corbeille")
}

@Test func japaneseTranslationsResolve() throws {
    let japanese = try #require(localeBundle("ja"))
    #expect(NSLocalizedString("Scan your Mac", bundle: japanese, comment: "") == "Macをスキャン")
    #expect(NSLocalizedString("Clean", bundle: japanese, comment: "") == "クリーン")
    #expect(
        String(
            format: NSLocalizedString("Moved %@ to the Trash", bundle: japanese, comment: ""),
            locale: Locale(identifier: "ja"), arguments: ["2 GB"]) == "2 GBをゴミ箱に移動しました")
}

@Test func spanishPluralsPickTheirForm() throws {
    let spanish = try #require(localeBundle("es"))
    #expect(String(localized: "\(0) items", bundle: spanish, locale: Locale(identifier: "es")) == "0 elementos")
    #expect(String(localized: "\(1) items", bundle: spanish, locale: Locale(identifier: "es")) == "1 elemento")
    #expect(String(localized: "\(5) items", bundle: spanish, locale: Locale(identifier: "es")) == "5 elementos")
}

@Test func frenchPluralsUseSingularAtZero() throws {
    let french = try #require(localeBundle("fr"))
    #expect(String(localized: "\(0) items", bundle: french, locale: Locale(identifier: "fr")) == "0 élément")
    #expect(String(localized: "\(1) items", bundle: french, locale: Locale(identifier: "fr")) == "1 élément")
    #expect(String(localized: "\(2) items", bundle: french, locale: Locale(identifier: "fr")) == "2 éléments")
}

@Test func japanesePluralsUseTheOneForm() throws {
    let japanese = try #require(localeBundle("ja"))
    #expect(String(localized: "\(1) items", bundle: japanese, locale: Locale(identifier: "ja")) == "1件の項目")
    #expect(String(localized: "\(5) items", bundle: japanese, locale: Locale(identifier: "ja")) == "5件の項目")
}

@Test func languageChoiceOverridesTheSystemLanguage() throws {
    // A throwaway suite, never the real defaults: tests run in parallel, and the real pick is global.
    let suite = testSuite("l10n-tests")
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let key = AppLanguage.defaultsKey
    // No pick (the default) follows the Mac, whatever it is.
    #expect(L10n.resolveOverride(defaults) == nil)
    defaults.set(AppLanguage.system.rawValue, forKey: key)
    #expect(L10n.resolveOverride(defaults) == nil)
    // A shipped pick reads its own .lproj, with plurals by its own rules: French at 0 is singular.
    defaults.set(AppLanguage.fr.rawValue, forKey: key)
    #expect(L10n.resolveOverride(defaults) == "fr")
    let french = L10n.bundle(forCode: "fr")
    #expect(NSLocalizedString("Scan your Mac", bundle: french, comment: "") == "Analyse ton Mac")
    #expect(String(localized: "\(0) items", bundle: french, locale: Locale(identifier: "fr")) == "0 élément")
    // An unshipped code falls back to following the Mac, never to a missing bundle.
    defaults.set("xx", forKey: key)
    #expect(L10n.resolveOverride(defaults) == nil)
}

@Test func navigationAndBucketTitlesUsePlainWords() {
    #expect(Tab.leftovers.title == "Left Behind")
    #expect(Bucket.title("deps") == "Programming tools")
    #expect(Bucket.title("leftovers") == "Left behind")
}
