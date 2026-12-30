import Foundation

/// CSV à la française (« ; » et virgule décimale) : s'ouvre tel quel dans Numbers et Excel.
enum CSVExport {
    static func make(_ b: Backup) -> String {
        let day = Day.formatter
        func n(_ v: Double?, _ digits: Int = 0) -> String {
            guard let v, v != 0 else { return "" }
            return v.formatted(.number.locale(Fmt.locale).precision(.fractionLength(digits)).grouping(.never))
        }
        func d(_ v: Date?) -> String { v.map(day.string) ?? "" }

        let sections: [(String, [String], [[String]])] = [
            ("Essence", ["Date", "Compteur (km)", "Litres", "Prix/L (€)", "Total (€)", "Plein complet", "Carburant", "Station", "Note"],
             b.fuel.sorted { $0.date < $1.date }.map {
                 [d($0.date), n($0.odometer), n($0.liters, 2), n($0.pricePerLiter, 3), n($0.totalCost, 2),
                  $0.fullTank ? "oui" : "non", $0.fuelType ?? "", $0.station ?? "", $0.note ?? ""]
             }),
            ("Kilométrage", ["Date", "Compteur (km)", "Note"],
             b.mileage.sorted { $0.date < $1.date }.map { [d($0.date), n($0.odometer), $0.note ?? ""] }),
            ("Entretien", ["Date", "Catégorie", "Intitulé", "Coût (€)", "Compteur (km)", "Garage", "Note"],
             b.maintenance.sorted { $0.date < $1.date }.map {
                 [d($0.date), $0.category, $0.title, n($0.cost, 2), n($0.odometer), $0.garage ?? "", $0.note ?? ""]
             }),
            ("Assurance", ["Date", "Assureur", "Formule", "Montant (€)", "Période (mois)", "Échéance", "Note"],
             b.insurance.sorted { $0.date < $1.date }.map {
                 [d($0.date), $0.insurer ?? "", $0.formula ?? "", n($0.amount, 2), n($0.periodMonths.map(Double.init)), d($0.renewalDate), $0.note ?? ""]
             }),
            ("Autres dépenses", ["Date", "Catégorie", "Montant (€)", "Professionnel", "Note"],
             b.expenses.sorted { $0.date < $1.date }.map { [d($0.date), $0.category, n($0.amount, 2), $0.isWork ? "oui" : "non", $0.note ?? ""] }),
            ("Trajets professionnels", ["Date", "Motif", "Destination", "Aller (km)", "Aller-retour", "Total (km)", "Note"],
             b.trips.sorted { $0.date < $1.date }.map {
                 [d($0.date), $0.purpose, $0.destination ?? "", n($0.km, 1), $0.isRoundTrip ? "oui" : "non", n($0.isRoundTrip ? $0.km * 2 : $0.km, 1), $0.note ?? ""]
             }),
            ("Documents", ["Intitulé", "Type", "Expiration", "Référence", "Note"],
             b.documents.map { [$0.title, $0.type, d($0.expiryDate), $0.reference ?? "", $0.note ?? ""] }),
            ("Rappels", ["Intitulé", "Catégorie", "Tous les (km)", "Tous les (mois)", "Dernier le", "Dernier à (km)"],
             b.reminders.map {
                 [$0.title, $0.category, n($0.intervalKm), n($0.intervalMonths.map(Double.init)), d($0.anchorDate), n($0.anchorOdometer)]
             }),
        ]
        let body = sections.filter { !$0.2.isEmpty }.map { title, header, rows in
            ([[title], header] + rows).map { $0.map(escape).joined(separator: ";") }.joined(separator: "\r\n")
        }
        return "\u{FEFF}" + body.joined(separator: "\r\n\r\n")
    }

    private static func escape(_ s: String) -> String {
        s.contains(where: { ";\"\n\r".contains($0) }) ? "\"" + s.replacingOccurrences(of: "\"", with: "\"\"") + "\"" : s
    }
}
