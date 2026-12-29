import Foundation

enum Day {
    static let formatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.calendar = Calendar(identifier: .gregorian)
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()
}

enum Fmt {
    static let locale = Locale(identifier: "fr_FR")

    static func number(_ v: Double, _ digits: Int = 0) -> String {
        v.formatted(.number.locale(locale).precision(.fractionLength(digits)))
    }

    static func km(_ v: Double) -> String { number(v.rounded()) + " km" }
    static func liters(_ v: Double) -> String { number(v, 2) + " L" }
    static func pricePerLiter(_ v: Double) -> String { number(v, 3) + " €" }

    static func euros(_ v: Double) -> String {
        v.formatted(.currency(code: "EUR").locale(locale))
    }

    /// Sans centimes à partir de 100 € : pour les gros chiffres.
    static func eurosShort(_ v: Double) -> String {
        v == 0 || abs(v) >= 100 ? v.formatted(.currency(code: "EUR").locale(locale).precision(.fractionLength(0))) : euros(v)
    }

    static func date(_ d: Date) -> String {
        d.formatted(Date.FormatStyle(locale: locale).day().month(.abbreviated).year())
    }

    static func dayMonth(_ d: Date) -> String {
        d.formatted(Date.FormatStyle(locale: locale).day().month(.abbreviated))
    }

    static func monthYear(_ d: Date) -> String {
        let s = d.formatted(Date.FormatStyle(locale: locale).month(.wide).year())
        return s.prefix(1).uppercased() + s.dropFirst()
    }

    static func parse(_ text: String) -> Double? {
        let cleaned = text.filter { !$0.isWhitespace }.replacingOccurrences(of: ",", with: ".")
        guard let v = Double(cleaned), v.isFinite else { return nil }
        return v
    }

    /// Valeur prête à être réaffichée dans un champ : pas de zéros inutiles, virgule décimale.
    static func input(_ v: Double?, _ digits: Int = 2) -> String {
        guard let v, v.isFinite, v > 0 else { return "" }
        return v.formatted(.number.locale(locale).precision(.fractionLength(0...digits)).grouping(.never))
    }
}
