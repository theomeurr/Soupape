import Foundation

enum Day {
    static let formatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.calendar = Calendar(identifier: .gregorian)
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    /// Heure « 14:32 », absente à minuit pile (jour saisi sans heure).
    static func time(_ d: Date) -> String? {
        let c = Calendar.current.dateComponents([.hour, .minute], from: d)
        guard let h = c.hour, let m = c.minute, h + m > 0 else { return nil }
        return String(format: "%02d:%02d", h, m)
    }

    static func date(_ day: Date, time: String?) -> Date {
        let p = (time ?? "").split(separator: ":").compactMap { Int($0) }
        guard p.count == 2 else { return day }
        return Calendar.current.date(bySettingHour: p[0], minute: p[1], second: 0, of: day) ?? day
    }
}

enum Fmt {
    static let locale = Locale(identifier: "fr_FR")

    static func number(_ v: Double, _ digits: Int = 0) -> String {
        v.formatted(.number.locale(locale).precision(.fractionLength(digits)))
    }

    static func km(_ v: Double) -> String { number(v.rounded()) + " km" }
    /// Trajets : une décimale si besoin.
    static func trip(_ v: Double) -> String { v.formatted(.number.locale(locale).precision(.fractionLength(0...1))) + " km" }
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

    /// Même chose avec toutes ses décimales : « 42,50 ».
    static func fixed(_ v: Double?, _ digits: Int = 2) -> String {
        guard let v, v.isFinite, v > 0 else { return "" }
        return v.formatted(.number.locale(locale).precision(.fractionLength(digits)).grouping(.never))
    }

    /// Valeur prête à être réaffichée dans un champ : pas de zéros inutiles, virgule décimale.
    static func input(_ v: Double?, _ digits: Int = 2) -> String {
        guard let v, v.isFinite, v > 0 else { return "" }
        return v.formatted(.number.locale(locale).precision(.fractionLength(0...digits)).grouping(.never))
    }
}
