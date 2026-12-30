import Foundation
import SwiftData

// Toutes les propriétés ont une valeur par défaut et les relations sont optionnelles :
// c'est ce qu'exige CloudKit, si la synchronisation iCloud est activée un jour.

@Model final class FillUp {
    var uid = UUID().uuidString
    var date = Date.now
    var odometer: Double?
    var liters = 0.0
    var pricePerLiter = 0.0
    var totalCost = 0.0
    var fullTank = true
    var fuelType = FuelKind.e10.rawValue
    var station = ""
    var note = ""
    init() {}

    var record: FuelRecord {
        FuelRecord(id: uid, date: date, odometer: odometer ?? 0, liters: liters, pricePerLiter: pricePerLiter,
                   totalCost: totalCost, fullTank: fullTank, fuelType: fuelType, station: station.nilIfEmpty, note: note.nilIfEmpty,
                   time: Day.time(date))
    }
}

@Model final class OdometerReading {
    var uid = UUID().uuidString
    var date = Date.now
    var odometer = 0.0
    var note = ""
    init() {}

    var record: MileageRecord { MileageRecord(id: uid, date: date, odometer: odometer, note: note.nilIfEmpty) }
}

@Model final class ServiceEntry {
    var uid = UUID().uuidString
    var date = Date.now
    var category = ServiceCategory.oil.rawValue
    var title = ""
    var cost = 0.0
    var odometer: Double?
    var garage = ""
    var note = ""
    @Relationship(deleteRule: .cascade, inverse: \Attachment.service) var attachments: [Attachment]? = []
    init() {}

    var record: MaintenanceRecord { record(withFiles: false) }
    func record(withFiles: Bool) -> MaintenanceRecord {
        MaintenanceRecord(id: uid, date: date, category: category, title: title, cost: cost, odometer: odometer,
                          garage: garage.nilIfEmpty, note: note.nilIfEmpty, photos: withFiles ? attachments.dataURLs : nil)
    }
}

@Model final class ServiceReminder {
    var uid = UUID().uuidString
    var title = ""
    var category = ServiceCategory.oil.rawValue
    var intervalKm: Double?
    var intervalMonths: Int?
    var anchorDate = Date.now
    var anchorOdometer: Double?
    var note = ""
    init() {}

    var record: ReminderRecord {
        ReminderRecord(id: uid, title: title, category: category, intervalKm: intervalKm, intervalMonths: intervalMonths,
                       anchorDate: anchorDate, anchorOdometer: anchorOdometer, note: note.nilIfEmpty)
    }

    func markDone(on date: Date = .now, odometer: Double?) {
        anchorDate = date
        if let odometer { anchorOdometer = odometer }
    }
}

@Model final class VehicleDocument {
    var uid = UUID().uuidString
    var title = ""
    var type = DocumentKind.registration.rawValue
    var expiryDate: Date?
    var reference = ""
    var note = ""
    @Relationship(deleteRule: .cascade, inverse: \Attachment.document) var attachments: [Attachment]? = []
    init() {}

    func record(withFiles: Bool) -> DocumentRecord {
        DocumentRecord(id: uid, title: title, type: type, expiryDate: expiryDate, reference: reference.nilIfEmpty,
                       note: note.nilIfEmpty, photos: withFiles ? attachments.dataURLs : nil)
    }
}

@Model final class InsurancePayment {
    var uid = UUID().uuidString
    var date = Date.now
    var amount = 0.0
    var insurer = ""
    var formula: String?
    var periodMonths = 1
    var renewalDate: Date?
    var note = ""
    @Relationship(deleteRule: .cascade, inverse: \Attachment.insurance) var attachments: [Attachment]? = []
    init() {}

    var monthlyCost: Double { amount / Double(max(1, periodMonths)) }

    func record(withFiles: Bool) -> InsuranceRecord {
        InsuranceRecord(id: uid, date: date, amount: amount, insurer: insurer.nilIfEmpty, formula: formula, periodMonths: periodMonths,
                        renewalDate: renewalDate, note: note.nilIfEmpty, photos: withFiles ? attachments.dataURLs : nil)
    }
}

@Model final class Attachment {
    @Attribute(.externalStorage) var data = Data()
    var isPDF = false
    var order = 0
    var service: ServiceEntry?
    var document: VehicleDocument?
    var insurance: InsurancePayment?

    init(data: Data, isPDF: Bool, order: Int) {
        self.data = data
        self.isPDF = isPDF
        self.order = order
    }
}

extension Optional where Wrapped == [Attachment] {
    var ordered: [Attachment] { (self ?? []).sorted { $0.order < $1.order } }
    var dataURLs: [String]? {
        let urls = ordered.map { DataURL.encode($0.data, isPDF: $0.isPDF) }
        return urls.isEmpty ? nil : urls
    }
}

extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}

// MARK: - Listes de choix (mêmes libellés que la version web)

enum FuelKind: String, CaseIterable, Identifiable {
    case e10 = "SP95-E10", sp95 = "SP95", sp98 = "SP98", diesel = "Diesel", e85 = "E85", lpg = "GPL", electric = "Électrique"
    var id: Self { self }
}

enum ServiceCategory: String, CaseIterable, Identifiable {
    case oil = "Vidange", tires = "Pneus", brakes = "Freins", service = "Révision", timing = "Distribution", filters = "Filtres"
    case battery = "Batterie", body = "Carrosserie", inspection = "Contrôle technique", wash = "Lavage", other = "Autre"
    var id: Self { self }

    static func symbol(_ raw: String) -> String {
        switch ServiceCategory(rawValue: raw) {
        case .oil: "drop.fill"
        case .tires: "circle.circle"
        case .brakes: "exclamationmark.brakesignal"
        case .service: "wrench.and.screwdriver.fill"
        case .timing: "gearshape.2.fill"
        case .filters: "line.3.horizontal.decrease"
        case .battery: "minus.plus.batteryblock.fill"
        case .body: "car.side.fill"
        case .inspection: "checkmark.seal.fill"
        case .wash: "sparkles"
        case .other, nil: "wrench.adjustable.fill"
        }
    }
}

enum DocumentKind: String, CaseIterable, Identifiable {
    case registration = "Carte grise", insurance = "Assurance", inspection = "Contrôle technique"
    case warranty = "Garantie", invoice = "Facture", other = "Autre"
    var id: Self { self }

    static func symbol(_ raw: String) -> String {
        switch DocumentKind(rawValue: raw) {
        case .registration: "car.fill"
        case .insurance: "shield.lefthalf.filled"
        case .inspection: "checkmark.seal.fill"
        case .warranty: "rosette"
        case .invoice: "eurosign.square.fill"
        case .other, nil: "doc.fill"
        }
    }
}

enum InsuranceFormula: String, CaseIterable, Identifiable {
    case basic = "Tiers", extended = "Tiers étendu", full = "Tous risques", other = "Autre"
    var id: Self { self }
}

enum Station {
    static let brands = ["Leclerc", "Total", "Intermarché", "Carrefour", "Système U", "Auchan", "Esso", "BP", "Avia", "Shell"]
}
