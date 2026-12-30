import Foundation

// Format d'échange JSON, identique à celui de la version web (dates « AAAA-MM-JJ »,
// pièces jointes en data URL). Les statistiques travaillent aussi sur ces structures.

struct FuelRecord: Codable, Equatable {
    var id: String
    var date: Date
    /// 0 quand le compteur n'a pas été relevé (convention de la version web).
    var odometer: Double
    var liters: Double
    var pricePerLiter: Double
    var totalCost: Double
    var fullTank: Bool
    var fuelType: String?
    var station: String?
    var note: String?
    /// « 14:32 ». `date` ne garde que le jour dans le fichier ; la version web ignore ce champ.
    var time: String?
}

struct MileageRecord: Codable, Equatable {
    var id: String
    var date: Date
    var odometer: Double
    var note: String?
}

struct MaintenanceRecord: Codable, Equatable {
    var id: String
    var date: Date
    var category: String
    var title: String
    var cost: Double
    var odometer: Double?
    var garage: String?
    var note: String?
    var photos: [String]?
}

struct ReminderRecord: Codable, Equatable {
    var id: String
    var title: String
    var category: String
    var intervalKm: Double?
    var intervalMonths: Int?
    var anchorDate: Date
    var anchorOdometer: Double?
    var note: String?
}

struct DocumentRecord: Codable, Equatable {
    var id: String
    var title: String
    var type: String
    var expiryDate: Date?
    var reference: String?
    var note: String?
    var photos: [String]?
}

struct InsuranceRecord: Codable, Equatable {
    var id: String
    var date: Date
    var amount: Double
    var insurer: String?
    var formula: String?
    var periodMonths: Int?
    var renewalDate: Date?
    var note: String?
    var photos: [String]?
}

/// Dépenses et trajets : propres à l'app, la version web les ignore.
struct ExpenseRecord: Codable, Equatable {
    var id: String
    var date: Date
    var category: String
    var amount: Double
    var isWork: Bool
    var note: String?
}

struct TripRecord: Codable, Equatable {
    var id: String
    var date: Date
    var purpose: String
    var destination: String?
    var km: Double
    var isRoundTrip: Bool
    var note: String?
}

struct SettingsRecord: Codable, Equatable {
    var carName: String?
    var currency: String?
    var fiscalCv: String?
    var isElectric: Bool?
}

struct Backup: Codable, Equatable {
    var version = 1
    var settings: SettingsRecord?
    var fuel: [FuelRecord] = []
    var mileage: [MileageRecord] = []
    var maintenance: [MaintenanceRecord] = []
    var reminders: [ReminderRecord] = []
    var documents: [DocumentRecord] = []
    var insurance: [InsuranceRecord] = []
    var expenses: [ExpenseRecord] = []
    var trips: [TripRecord] = []
    /// Propre à l'app : la version web l'ignore.
    var insuranceSchedule: InsuranceSchedule?

    enum Failure: LocalizedError {
        case unrecognized
        var errorDescription: String? { "Ce fichier n'est pas une sauvegarde Soupape." }
    }

    var count: Int {
        fuel.count + mileage.count + maintenance.count + reminders.count + documents.count + insurance.count + expenses.count + trips.count
    }

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let lists: [CodingKeys] = [.fuel, .mileage, .maintenance, .reminders, .documents, .insurance, .expenses, .trips]
        guard lists.contains(where: { c.contains($0) }) else { throw Failure.unrecognized }
        version = try c.decodeIfPresent(Int.self, forKey: .version) ?? 1
        settings = try c.decodeIfPresent(SettingsRecord.self, forKey: .settings)
        fuel = try c.decodeIfPresent([FuelRecord].self, forKey: .fuel) ?? []
        mileage = try c.decodeIfPresent([MileageRecord].self, forKey: .mileage) ?? []
        maintenance = try c.decodeIfPresent([MaintenanceRecord].self, forKey: .maintenance) ?? []
        reminders = try c.decodeIfPresent([ReminderRecord].self, forKey: .reminders) ?? []
        documents = try c.decodeIfPresent([DocumentRecord].self, forKey: .documents) ?? []
        insurance = try c.decodeIfPresent([InsuranceRecord].self, forKey: .insurance) ?? []
        expenses = try c.decodeIfPresent([ExpenseRecord].self, forKey: .expenses) ?? []
        trips = try c.decodeIfPresent([TripRecord].self, forKey: .trips) ?? []
        insuranceSchedule = try c.decodeIfPresent(InsuranceSchedule.self, forKey: .insuranceSchedule)
    }

    static func decode(_ data: Data) throws -> Backup {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .formatted(Day.formatter)
        return try decoder.decode(Backup.self, from: data)
    }

    func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .formatted(Day.formatter)
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(self)
    }
}

/// Pièce jointe au format data URL (« data:image/jpeg;base64,… »).
enum DataURL {
    static func decode(_ string: String) -> (data: Data, isPDF: Bool)? {
        guard string.hasPrefix("data:"), let comma = string.firstIndex(of: ",") else { return nil }
        let payload = String(string[string.index(after: comma)...])
        guard let data = Data(base64Encoded: payload, options: .ignoreUnknownCharacters), !data.isEmpty else { return nil }
        return (data, string[..<comma].contains("application/pdf"))
    }

    static func encode(_ data: Data, isPDF: Bool) -> String {
        "data:\(isPDF ? "application/pdf" : "image/jpeg");base64,\(data.base64EncodedString())"
    }
}
