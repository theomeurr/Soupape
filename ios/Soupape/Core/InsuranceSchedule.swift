import Foundation

/// Prix valable à partir d'une date, jusqu'au prix suivant.
struct PriceStep: Codable, Equatable {
    var from: Date
    var amount: Double
}

/// Cotisation prélevée chaque mois à jour fixe. Le premier prix fixe aussi la date de début.
struct InsuranceSchedule: Codable, Equatable {
    /// Jour du mois ; ramené au dernier jour quand le mois est plus court.
    var day: Int
    var prices: [PriceStep]
    var insurer: String?
    var formula: String?
    /// Mois supprimés à la main (« 2026-07 ») : ils ne reviennent pas.
    var skipped: [String] = []

    struct Due: Equatable {
        var month: String
        var date: Date
        var amount: Double
        var id: String { InsuranceSchedule.idPrefix + month }
    }

    static let idPrefix = "auto-"

    func dues(through end: Date, calendar: Calendar = .current) -> [Due] {
        guard let start = prices.map(\.from).min() else { return [] }
        var result: [Due] = []
        var month = calendar.dateInterval(of: .month, for: start)!.start
        while month <= end {
            if let due = due(inMonth: month, calendar: calendar), due.date <= end { result.append(due) }
            month = calendar.date(byAdding: .month, value: 1, to: month)!
        }
        return result
    }

    func next(after date: Date, calendar: Calendar = .current) -> Due? {
        guard let start = prices.map(\.from).min() else { return nil }
        let first = calendar.dateInterval(of: .month, for: max(start, date))!.start
        return (0...2).lazy
            .compactMap { calendar.date(byAdding: .month, value: $0, to: first) }
            .compactMap { due(inMonth: $0, calendar: calendar) }
            .first { $0.date > date }
    }

    private func due(inMonth month: Date, calendar: Calendar) -> Due? {
        let length = calendar.range(of: .day, in: .month, for: month)!.count
        let date = calendar.date(byAdding: .day, value: min(max(day, 1), length) - 1, to: month)!
        let price = prices.filter { calendar.startOfDay(for: $0.from) <= date }.max { $0.from < $1.from }
        return price.map { Due(month: Self.key(month, calendar: calendar), date: date, amount: $0.amount) }
    }

    static func key(_ date: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month], from: date)
        return String(format: "%04d-%02d", c.year!, c.month!)
    }

    /// Mois couverts par un paiement : douze pour une prime annuelle.
    static func months(from date: Date, count: Int, calendar: Calendar = .current) -> [String] {
        let first = calendar.dateInterval(of: .month, for: date)!.start
        return (0..<max(1, count)).map { key(calendar.date(byAdding: .month, value: $0, to: first)!, calendar: calendar) }
    }
}
