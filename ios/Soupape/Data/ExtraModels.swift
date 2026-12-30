import Foundation
import SwiftData

/// Dépense hors essence, entretien et assurance.
@Model final class Expense {
    var uid = UUID().uuidString
    var date = Date.now
    var category = ExpenseCategory.toll.rawValue
    var amount = 0.0
    /// Payée pour un trajet professionnel : déductible en plus du barème.
    var isWork = false
    var note = ""
    init() {}

    var record: ExpenseRecord { ExpenseRecord(id: uid, date: date, category: category, amount: amount, isWork: isWork, note: note.nilIfEmpty) }
}

@Model final class WorkTrip {
    var uid = UUID().uuidString
    var date = Date.now
    var purpose = ""
    var destination = ""
    /// Distance de l'aller ; `distance` tient compte du retour.
    var km = 0.0
    var isRoundTrip = true
    var note = ""
    init() {}

    var distance: Double { isRoundTrip ? km * 2 : km }
    var record: TripRecord {
        TripRecord(id: uid, date: date, purpose: purpose, destination: destination.nilIfEmpty, km: km, isRoundTrip: isRoundTrip, note: note.nilIfEmpty)
    }
}

enum ExpenseCategory: String, CaseIterable, Identifiable, Sendable {
    case toll = "Péage", parking = "Parking", fine = "Amende", wash = "Lavage", accessory = "Accessoires", other = "Autre"
    var id: Self { self }

    /// Seuls péages et parkings s'ajoutent au barème kilométrique.
    var canBeWork: Bool { self == .toll || self == .parking }

    static func symbol(_ raw: String) -> String {
        switch ExpenseCategory(rawValue: raw) {
        case .toll: "road.lanes"
        case .parking: "parkingsign"
        case .fine: "exclamationmark.triangle.fill"
        case .wash: "sparkles"
        case .accessory: "bag.fill"
        case .other, nil: "creditcard.fill"
        }
    }
}

enum AppSchema {
    static let current = Schema([FillUp.self, OdometerReading.self, ServiceEntry.self, ServiceReminder.self, VehicleDocument.self,
                                 InsurancePayment.self, InsurancePlan.self, Expense.self, WorkTrip.self, Attachment.self])
}
