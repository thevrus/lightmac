import Foundation

extension UInt64 {
    /// A size in Finder's decimal units, by one rule everywhere in the app and in Ask's answers: one decimal under 100
    /// and none from 100 up, always the same count for the same range ("33.0 GB", "29.3 GB", "512 MB"), so sizes
    /// in a right-aligned column end on one edge. Bytes and KB have no decimals, as in Finder.
    public var bytesText: String {
        // Unit names come from the app's catalog when one is bundled (the packaged app); elsewhere the
        // key itself is the English unit, so the CLI and tests keep reading the same. See L10n in ClmApp.
        let units = Self.unitNames
        var value = Double(self)
        var unit = 0
        while value >= 999.5, unit < units.count - 1 {
            value /= 1000
            unit += 1
        }
        let digits = unit < 2 || value.rounded(toPlaces: 1) >= 100 ? 0 : 1
        let text = value.formatted(.number.precision(.fractionLength(digits)))
        return "\(text) \(units[unit])"
    }
}

extension UInt64 {
    /// Looked up once: the bundle's strings do not change while the app runs, and a long list asks for a size per row.
    fileprivate static let unitNames = ["bytes", "KB", "MB", "GB", "TB", "PB"].map {
        NSLocalizedString($0, bundle: .main, comment: "")
    }
}

extension Double {
    fileprivate func rounded(toPlaces places: Int) -> Double {
        let scale = pow(10, Double(places))
        return (self * scale).rounded() / scale
    }
}
