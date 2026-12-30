import Foundation
import SwiftData

enum SettingsKey {
    static let vehicleName = "vehicleName"
    static let fiscalPower = "fiscalPower"
    static let isElectric = "isElectric"
    static let appearance = "appearance"
    static let alerts = "alertsEnabled"
    static let stationFuel = "stationFuel"
}

/// Passage entre la base de l'app et le fichier de sauvegarde (commun avec la version web).
@MainActor
enum BackupStore {
    enum ImportMode { case merge, replace }

    static func snapshot(_ context: ModelContext, withFiles: Bool) throws -> Backup {
        var b = Backup()
        let d = UserDefaults.standard
        b.settings = SettingsRecord(carName: d.string(forKey: SettingsKey.vehicleName), currency: "EUR",
                                    fiscalCv: String(d.object(forKey: SettingsKey.fiscalPower) as? Int ?? 5),
                                    isElectric: d.bool(forKey: SettingsKey.isElectric))
        b.fuel = try context.fetch(FetchDescriptor<FillUp>()).map(\.record)
        b.mileage = try context.fetch(FetchDescriptor<OdometerReading>()).map(\.record)
        b.maintenance = try context.fetch(FetchDescriptor<ServiceEntry>()).map { $0.record(withFiles: withFiles) }
        b.reminders = try context.fetch(FetchDescriptor<ServiceReminder>()).map(\.record)
        b.documents = try context.fetch(FetchDescriptor<VehicleDocument>()).map { $0.record(withFiles: withFiles) }
        b.insurance = try context.fetch(FetchDescriptor<InsurancePayment>()).map { $0.record(withFiles: withFiles) }
        b.expenses = try context.fetch(FetchDescriptor<Expense>()).map(\.record)
        b.trips = try context.fetch(FetchDescriptor<WorkTrip>()).map(\.record)
        b.insuranceSchedule = try AutoInsurance.plan(context)?.schedule
        return b
    }

    /// Renvoie le nombre d'éléments ajoutés. En fusion, ce qui est déjà présent est ignoré :
    /// importer deux fois le même fichier ne crée pas de doublons.
    @discardableResult
    static func importBackup(_ b: Backup, mode: ImportMode, into context: ModelContext) throws -> Int {
        if mode == .replace { try eraseAll(context) }
        var known = Set(try snapshot(context, withFiles: false).ids)
        var added = 0
        func isNew(_ id: String) -> Bool {
            guard known.insert(id).inserted else { return false }
            added += 1
            return true
        }

        for r in b.fuel where isNew("fuel/" + r.id) {
            let m = FillUp()
            m.uid = r.id; m.date = Day.date(r.date, time: r.time); m.odometer = r.odometer > 0 ? r.odometer : nil
            m.liters = r.liters; m.pricePerLiter = r.pricePerLiter; m.totalCost = r.totalCost; m.fullTank = r.fullTank
            m.fuelType = r.fuelType ?? FuelKind.e10.rawValue; m.station = r.station ?? ""; m.note = r.note ?? ""
            context.insert(m)
        }
        for r in b.mileage where isNew("mileage/" + r.id) {
            let m = OdometerReading()
            m.uid = r.id; m.date = r.date; m.odometer = r.odometer; m.note = r.note ?? ""
            context.insert(m)
        }
        for r in b.maintenance where isNew("maintenance/" + r.id) {
            let m = ServiceEntry()
            m.uid = r.id; m.date = r.date; m.category = r.category; m.title = r.title; m.cost = r.cost
            m.odometer = r.odometer; m.garage = r.garage ?? ""; m.note = r.note ?? ""
            context.insert(m)
            m.attachments = attachments(r.photos)
        }
        for r in b.reminders where isNew("reminders/" + r.id) {
            let m = ServiceReminder()
            m.uid = r.id; m.title = r.title; m.category = r.category; m.intervalKm = r.intervalKm
            m.intervalMonths = r.intervalMonths; m.anchorDate = r.anchorDate; m.anchorOdometer = r.anchorOdometer; m.note = r.note ?? ""
            context.insert(m)
        }
        for r in b.documents where isNew("documents/" + r.id) {
            let m = VehicleDocument()
            m.uid = r.id; m.title = r.title; m.type = r.type; m.expiryDate = r.expiryDate
            m.reference = r.reference ?? ""; m.note = r.note ?? ""
            context.insert(m)
            m.attachments = attachments(r.photos)
        }
        for r in b.insurance where isNew("insurance/" + r.id) {
            let m = InsurancePayment()
            m.uid = r.id; m.date = r.date; m.amount = r.amount; m.insurer = r.insurer ?? ""; m.formula = r.formula
            m.periodMonths = r.periodMonths ?? 12; m.renewalDate = r.renewalDate; m.note = r.note ?? ""
            context.insert(m)
            m.attachments = attachments(r.photos)
        }
        for r in b.expenses where isNew("expenses/" + r.id) {
            let m = Expense()
            m.uid = r.id; m.date = r.date; m.category = r.category; m.amount = r.amount; m.isWork = r.isWork; m.note = r.note ?? ""
            context.insert(m)
        }
        for r in b.trips where isNew("trips/" + r.id) {
            let m = WorkTrip()
            m.uid = r.id; m.date = r.date; m.purpose = r.purpose; m.destination = r.destination ?? ""
            m.km = r.km; m.isRoundTrip = r.isRoundTrip; m.note = r.note ?? ""
            context.insert(m)
        }
        if let schedule = b.insuranceSchedule, try AutoInsurance.plan(context) == nil {
            let plan = InsurancePlan()
            plan.schedule = schedule
            context.insert(plan)
        }
        try AutoInsurance.dropDuplicates(context)
        try AutoInsurance.catchUp(context)
        applySettings(b.settings, overwrite: mode == .replace)
        try context.save()
        return added
    }

    static func eraseAll(_ context: ModelContext) throws {
        // Suppression objet par objet : la suppression par lot n'applique pas les cascades.
        try context.fetch(FetchDescriptor<FillUp>()).forEach(context.delete)
        try context.fetch(FetchDescriptor<OdometerReading>()).forEach(context.delete)
        try context.fetch(FetchDescriptor<ServiceEntry>()).forEach(context.delete)
        try context.fetch(FetchDescriptor<ServiceReminder>()).forEach(context.delete)
        try context.fetch(FetchDescriptor<VehicleDocument>()).forEach(context.delete)
        try context.fetch(FetchDescriptor<InsurancePayment>()).forEach(context.delete)
        try context.fetch(FetchDescriptor<InsurancePlan>()).forEach(context.delete)
        try context.fetch(FetchDescriptor<Expense>()).forEach(context.delete)
        try context.fetch(FetchDescriptor<WorkTrip>()).forEach(context.delete)
        try context.save()
    }

    private static func attachments(_ urls: [String]?) -> [Attachment] {
        (urls ?? []).compactMap(DataURL.decode).enumerated().map { Attachment(data: $1.data, isPDF: $1.isPDF, order: $0) }
    }

    private static func applySettings(_ s: SettingsRecord?, overwrite: Bool) {
        guard let s else { return }
        let d = UserDefaults.standard
        func set(_ value: Any?, _ key: String) {
            if let value, overwrite || d.object(forKey: key) == nil { d.set(value, forKey: key) }
        }
        if s.carName != "Ma voiture" { set(s.carName?.nilIfEmpty, SettingsKey.vehicleName) }
        set(s.fiscalCv.flatMap(Int.init), SettingsKey.fiscalPower)
        set(s.isElectric, SettingsKey.isElectric)
    }
}

private extension Backup {
    var ids: [String] {
        fuel.map { "fuel/" + $0.id } + mileage.map { "mileage/" + $0.id } + maintenance.map { "maintenance/" + $0.id }
            + reminders.map { "reminders/" + $0.id } + documents.map { "documents/" + $0.id } + insurance.map { "insurance/" + $0.id }
            + expenses.map { "expenses/" + $0.id } + trips.map { "trips/" + $0.id }
    }
}
