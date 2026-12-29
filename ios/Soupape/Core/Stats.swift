import Foundation

enum Period: String, CaseIterable, Identifiable {
    case month = "Mois", year = "Année"
    var id: Self { self }
    var component: Calendar.Component { self == .month ? .month : .year }
}

struct Bucket: Identifiable, Equatable {
    var start: Date
    var value: Double
    var id: Date { start }
}

struct SeriesPoint: Identifiable, Equatable {
    var id: String
    var date: Date
    var value: Double
}

enum Buckets {
    /// Débuts de période : les 12 derniers mois, ou chaque année depuis `first` (3 au minimum).
    static func starts(_ period: Period, first: Date?, now: Date, calendar: Calendar = .current) -> [Date] {
        let current = calendar.dateInterval(of: period.component, for: now)!.start
        let count: Int
        switch period {
        case .month: count = 12
        case .year:
            let firstYear = calendar.component(.year, from: first ?? now)
            count = max(3, calendar.component(.year, from: now) - firstYear + 1)
        }
        return (0..<count).reversed().map { calendar.date(byAdding: period.component, value: -$0, to: current)! }
    }

    static func sum(_ entries: [(date: Date, value: Double)], by period: Period, now: Date, calendar: Calendar = .current) -> [Bucket] {
        var totals: [Date: Double] = [:]
        for e in entries {
            totals[calendar.dateInterval(of: period.component, for: e.date)!.start, default: 0] += e.value
        }
        return starts(period, first: entries.map(\.date).min(), now: now, calendar: calendar)
            .map { Bucket(start: $0, value: totals[$0] ?? 0) }
    }
}

// MARK: - Kilométrage

struct OdometerPoint: Equatable {
    var date: Date
    var value: Double
}

struct MileageStats {
    let points: [OdometerPoint]
    private let calendar: Calendar

    init(fuel: [FuelRecord], mileage: [MileageRecord], maintenance: [MaintenanceRecord], calendar: Calendar = .current) {
        self.calendar = calendar
        var all = mileage.map { OdometerPoint(date: $0.date, value: $0.odometer) }
        all += fuel.map { OdometerPoint(date: $0.date, value: $0.odometer) }
        all += maintenance.map { OdometerPoint(date: $0.date, value: $0.odometer ?? 0) }
        points = all.filter { $0.value > 0 }
            .map { OdometerPoint(date: calendar.startOfDay(for: $0.date), value: $0.value) }
            .sorted { ($0.date, $0.value) < ($1.date, $1.value) }
    }

    var current: OdometerPoint? { points.last }

    /// Kilomètres parcourus dans [start, end[ : la distance entre deux relevés est
    /// répartie régulièrement sur les jours qui les séparent.
    func distance(from start: Date, to end: Date) -> Double {
        zip(points, points.dropFirst()).reduce(0) { sum, pair in
            let (a, b) = pair
            let delta = b.value - a.value
            guard delta > 0 else { return sum }
            let length = b.date.timeIntervalSince(a.date)
            if length <= 0 { return a.date >= start && a.date < end ? sum + delta : sum }
            let overlap = min(end, b.date).timeIntervalSince(max(start, a.date))
            return overlap > 0 ? sum + delta * overlap / length : sum
        }
    }

    func distance(in component: Calendar.Component, of date: Date) -> Double {
        let i = calendar.dateInterval(of: component, for: date)!
        return distance(from: i.start, to: i.end)
    }

    var total: Double { distance(from: .distantPast, to: .distantFuture) }

    var perMonth: Double? {
        guard let first = points.first, let last = points.last else { return nil }
        let days = last.date.timeIntervalSince(first.date) / 86_400
        return days >= 1 ? total / days * 30.4375 : nil
    }

    func buckets(_ period: Period, now: Date) -> [Bucket] {
        Buckets.starts(period, first: points.first?.date, now: now, calendar: calendar).map {
            Bucket(start: $0, value: distance(from: $0, to: calendar.date(byAdding: period.component, value: 1, to: $0)!))
        }
    }
}

// MARK: - Essence

struct FuelStats {
    let entries: [FuelRecord]
    /// L/100 km entre deux pleins complets, daté du plein qui clôt le segment.
    let consumption: [SeriesPoint]
    let averageConsumption: Double?

    init(_ fuel: [FuelRecord]) {
        entries = fuel.sorted { ($0.date, $0.odometer) < ($1.date, $1.odometer) }
        var points: [SeriesPoint] = []
        var start: Double?
        var liters = 0.0, allLiters = 0.0, allDistance = 0.0
        for e in entries {
            if start != nil { liters += e.liters }
            // Sans relevé de compteur, les litres comptent mais le segment reste ouvert.
            guard e.fullTank, e.odometer > 0 else { continue }
            if let s = start, e.odometer > s {
                let d = e.odometer - s
                points.append(SeriesPoint(id: e.id, date: e.date, value: liters / d * 100))
                allLiters += liters
                allDistance += d
            }
            start = e.odometer
            liters = 0
        }
        consumption = points
        averageConsumption = allDistance > 0 ? allLiters / allDistance * 100 : nil
    }

    var totalCost: Double { entries.reduce(0) { $0 + $1.totalCost } }
    var totalLiters: Double { entries.reduce(0) { $0 + $1.liters } }
    var averagePrice: Double? { totalLiters > 0 ? totalCost / totalLiters : nil }
    var prices: [SeriesPoint] {
        entries.filter { $0.pricePerLiter > 0 }.map { SeriesPoint(id: $0.id, date: $0.date, value: $0.pricePerLiter) }
    }

    func cost(in component: Calendar.Component, of date: Date, calendar: Calendar = .current) -> Double {
        entries.filter { calendar.isDate($0.date, equalTo: date, toGranularity: component) }.reduce(0) { $0 + $1.totalCost }
    }

    /// Dernier plein fait à cette station.
    func last(at station: String, excluding id: String? = nil) -> FuelRecord? {
        let key = Self.key(station)
        guard !key.isEmpty else { return nil }
        return entries.last { Self.key($0.station ?? "") == key && $0.id != id && $0.pricePerLiter > 0 }
    }

    private static func key(_ s: String) -> String {
        s.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }
}

// MARK: - Rappels

enum DueStatus: Int, Comparable {
    case overdue, soon, ok
    static func < (a: Self, b: Self) -> Bool { a.rawValue < b.rawValue }
}

struct ReminderDue: Identifiable {
    let reminder: ReminderRecord
    let status: DueStatus
    /// Part de l'intervalle écoulée (peut dépasser 1).
    let progress: Double
    let remainingKm: Double?
    let remainingDays: Int?
    let nextOdometer: Double?
    let nextDate: Date?

    var id: String { reminder.id }

    init(_ r: ReminderRecord, odometer: Double?, now: Date, calendar: Calendar = .current) {
        reminder = r
        var kmProgress: Double?, dayProgress: Double?
        if let every = r.intervalKm, every > 0, let anchor = r.anchorOdometer, let odometer {
            nextOdometer = anchor + every
            remainingKm = anchor + every - odometer
            kmProgress = (odometer - anchor) / every
        } else {
            nextOdometer = nil
            remainingKm = nil
        }
        if let months = r.intervalMonths, months > 0 {
            let start = calendar.startOfDay(for: r.anchorDate)
            let next = calendar.date(byAdding: .month, value: months, to: start)!
            let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: next).day!
            let length = max(1, calendar.dateComponents([.day], from: start, to: next).day!)
            nextDate = next
            remainingDays = days
            dayProgress = Double(length - days) / Double(length)
        } else {
            nextDate = nil
            remainingDays = nil
        }
        progress = max(0, kmProgress ?? 0, dayProgress ?? 0)
        let late = (remainingKm ?? 0) < 0 || (remainingDays ?? 0) < 0
        status = late ? .overdue : progress >= 0.8 ? .soon : .ok
        limitedByDistance = kmProgress != nil && (dayProgress == nil || kmProgress! >= dayProgress!)
    }

    private let limitedByDistance: Bool

    /// Le facteur le plus proche de l'échéance, sous forme (valeur, unité).
    var headline: (value: String, unit: String)? {
        if limitedByDistance, let km = remainingKm { return (Fmt.number(abs(km).rounded()), "km") }
        if let d = remainingDays {
            let n = abs(d)
            return n >= 60 ? (Fmt.number((Double(n) / 30.4375).rounded()), "mois") : (Fmt.number(Double(n)), n > 1 ? "jours" : "jour")
        }
        return nil
    }

    var summary: String {
        guard let h = headline else { return "Relève ton compteur pour suivre ce rappel" }
        let late = limitedByDistance ? (remainingKm ?? 0) < 0 : (remainingDays ?? 0) < 0
        if !limitedByDistance, remainingDays == 0 { return "aujourd'hui" }
        return (late ? "en retard de " : "dans ") + h.value + " " + h.unit
    }

    static func sorted(_ reminders: [ReminderRecord], odometer: Double?, now: Date) -> [ReminderDue] {
        reminders.map { ReminderDue($0, odometer: odometer, now: now) }
            .sorted { ($0.status, -$0.progress) < ($1.status, -$1.progress) }
    }
}

// MARK: - Barème kilométrique

enum MileageAllowance {
    /// Barème 2026 (revenus 2025), identique à celui de 2025.
    static let year = 2026
    static let powers = [3, 4, 5, 6, 7]

    static func label(_ power: Int) -> String {
        switch power {
        case ...3: "3 CV et moins"
        case 7...: "7 CV et plus"
        default: "\(power) CV"
        }
    }

    static func amount(power: Int, km: Double, electric: Bool) -> Double {
        let table: [Int: (Double, Double, Double, Double)] = [
            3: (0.529, 0.316, 1065, 0.370),
            4: (0.606, 0.340, 1330, 0.407),
            5: (0.636, 0.357, 1395, 0.427),
            6: (0.665, 0.374, 1457, 0.447),
            7: (0.697, 0.394, 1515, 0.470),
        ]
        let (a, b, c, d) = table[min(7, max(3, power))]!
        let value = km <= 5000 ? km * a : km <= 20000 ? km * b + c : km * d
        return max(0, electric ? value * 1.2 : value)
    }
}
