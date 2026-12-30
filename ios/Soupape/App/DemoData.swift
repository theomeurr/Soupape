#if DEBUG
import SwiftData
import UIKit

/// Jeu d'essai en mémoire (argument de lancement `-demo`), pour les aperçus et les tests d'interface.
@MainActor
enum DemoData {
    static func fill(_ context: ModelContext) throws {
        func ago(_ days: Int) -> Date { Calendar.current.date(byAdding: .day, value: -days, to: .now)! }
        var km = 48_230.0
        let prices = [1.884, 1.875, 1.902, 1.869, 1.842, 1.858, 1.831, 1.799, 1.812, 1.785, 1.768, 1.794, 1.779, 1.755]
        for (i, price) in prices.enumerated() {
            let f = FillUp()
            f.date = ago(i * 23 + 2)
            f.liters = [42.5, 40.1, 38.2, 44.0][i % 4]
            f.pricePerLiter = price
            f.totalCost = (f.liters * price * 100).rounded() / 100
            f.odometer = km
            f.station = ["Leclerc", "Leclerc", "Total", "Intermarché"][i % 4]
            km -= [612, 655, 580, 634][i % 4]
            context.insert(f)
        }
        for (days, value) in [(1, 48_266.0), (95, 45_720), (330, 39_300)] {
            let r = OdometerReading(); r.date = ago(days); r.odometer = value; context.insert(r)
        }
        let services: [(Int, ServiceCategory, String, Double, Double, String)] = [
            (68, .oil, "Vidange et filtre à huile", 129, 46_480, "Norauto"), (190, .tires, "Deux pneus avant", 218.4, 43_100, "Euromaster"),
            (420, .service, "Révision annuelle", 289.9, 36_900, "Garage Renault"), (700, .inspection, "Contrôle technique", 79, 29_800, "Autosur"),
        ]
        for s in services {
            let e = ServiceEntry()
            (e.date, e.category, e.title, e.cost, e.odometer, e.garage) = (ago(s.0), s.1.rawValue, s.2, s.3, s.4, s.5)
            context.insert(e)
        }
        let reminders: [(String, ServiceCategory, Double?, Int?, Int, Double)] = [
            ("Vidange", .oil, 10_000, 12, 68, 46_480), ("Contrôle technique", .inspection, nil, 24, 700, 29_800), ("Permutation des pneus", .tires, 5_000, nil, 190, 43_100),
        ]
        for s in reminders {
            let r = ServiceReminder()
            (r.title, r.category, r.intervalKm, r.intervalMonths, r.anchorDate, r.anchorOdometer) = (s.0, s.1.rawValue, s.2, s.3, ago(s.4), s.5)
            context.insert(r)
        }
        for i in 0..<14 {
            let p = InsurancePayment()
            p.date = ago(i * 30 + 6); p.amount = i < 9 ? 54.30 : 52.80; p.insurer = "Assurance Exemple"; p.formula = InsuranceFormula.full.rawValue
            if i == 0 { p.renewalDate = ago(-98) }
            context.insert(p)
        }
        for (title, kind, days) in [("Carte grise", DocumentKind.registration, nil), ("Attestation d'assurance", .insurance, 98), ("Contrôle technique", .inspection, 21)] as [(String, DocumentKind, Int?)] {
            let d = VehicleDocument(); d.title = title; d.type = kind.rawValue; d.expiryDate = days.map { ago(-$0) }; context.insert(d)
        }
        for (days, category, amount, work) in [(3, ExpenseCategory.toll, 12.40, true), (9, .parking, 4.50, true), (21, .wash, 11, false), (48, .fine, 35, false), (80, .toll, 23.10, false)] {
            let e = Expense(); (e.date, e.category, e.amount, e.isWork) = (ago(days), category.rawValue, amount, work); context.insert(e)
        }
        for (days, purpose, place, km) in [(3, "Rendez-vous client", "Aix-en-Provence", 32.5), (17, "Formation", "Toulon", 66.0)] {
            let t = WorkTrip(); (t.date, t.purpose, t.destination, t.km) = (ago(days), purpose, place, km); context.insert(t)
        }
        try context.save()
    }
}
#endif
