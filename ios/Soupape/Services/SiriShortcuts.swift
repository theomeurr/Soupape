import AppIntents
import SwiftData

/// Ce que Siri écrit dans l'app, séparé des intents pour être testable.
@MainActor
enum QuickEntry {
    /// Siri n'a que le montant : les litres viennent du dernier prix payé. `nil` si aucun prix n'est connu.
    static func addFill(amount: Double, liters: Double? = nil, price: Double? = nil, odometer: Double? = nil, in context: ModelContext) throws -> FillUp? {
        var latest = FetchDescriptor<FillUp>(predicate: #Predicate { $0.pricePerLiter > 0 }, sortBy: [SortDescriptor(\.date, order: .reverse)])
        latest.fetchLimit = 1
        let previous = try context.fetch(latest).first
        guard let perLiter = liters.map({ amount / $0 }) ?? price ?? previous?.pricePerLiter, perLiter > 0 else { return nil }
        let f = FillUp()
        f.totalCost = amount
        f.pricePerLiter = (perLiter * 1000).rounded() / 1000
        f.liters = liters ?? (amount / perLiter * 100).rounded() / 100
        f.odometer = odometer
        f.station = previous?.station ?? ""
        f.fuelType = previous?.fuelType ?? FuelKind.e10.rawValue
        f.note = liters == nil ? "Ajouté avec Siri, litres estimés" : "Ajouté avec Siri"
        context.insert(f)
        try context.save()
        return f
    }

    static func addExpense(amount: Double, category: ExpenseCategory, in context: ModelContext) throws {
        let e = Expense()
        e.amount = amount
        e.category = category.rawValue
        context.insert(e)
        try context.save()
    }

    static func addTrip(km: Double, purpose: String?, in context: ModelContext) throws {
        let t = WorkTrip()
        t.km = km
        t.isRoundTrip = false
        t.purpose = purpose ?? ""
        context.insert(t)
        try context.save()
    }
}

struct AddFillIntent: AppIntent {
    static let title: LocalizedStringResource = "Ajouter un plein"
    static let description = IntentDescription("Note un plein à partir du montant payé.")

    @Parameter(title: "Montant (€)", inclusiveRange: (1, 400), requestValueDialog: "Quel montant, en euros ?") var amount: Double
    @Parameter(title: "Litres", inclusiveRange: (1, 200)) var liters: Double?
    @Parameter(title: "Prix au litre (€)", inclusiveRange: (0.4, 3.5)) var price: Double?
    @Parameter(title: "Compteur (km)", inclusiveRange: (1, 2_000_000)) var odometer: Double?

    static var parameterSummary: some ParameterSummary {
        Summary("Ajouter un plein de \(\.$amount) €") { \.$liters; \.$price; \.$odometer }
    }

    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        let context = AppData.container.mainContext
        var fill = try QuickEntry.addFill(amount: amount, liters: liters, price: price, odometer: odometer, in: context)
        if fill == nil {
            let asked = try await $price.requestValue("Quel est le prix au litre ?")
            fill = try QuickEntry.addFill(amount: amount, price: asked, odometer: odometer, in: context)
        }
        guard let fill else { return .result(dialog: "Je n'ai pas pu ajouter ce plein.") }
        let place = fill.station.isEmpty ? "" : " chez \(fill.station)"
        return .result(dialog: "Plein de \(Fmt.euros(fill.totalCost))\(place) ajouté, \(liters == nil ? "environ " : "")\(Fmt.number(fill.liters, 1)) litres.")
    }
}

struct AddExpenseIntent: AppIntent {
    static let title: LocalizedStringResource = "Ajouter une dépense"
    static let description = IntentDescription("Note un péage, un parking, une amende, un lavage…")

    @Parameter(title: "Catégorie", requestValueDialog: "Quelle catégorie ?") var category: ExpenseCategory
    @Parameter(title: "Montant (€)", inclusiveRange: (0.01, 100_000), requestValueDialog: "Quel montant, en euros ?") var amount: Double

    static var parameterSummary: some ParameterSummary { Summary("Ajouter \(\.$category) de \(\.$amount) €") }

    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        try QuickEntry.addExpense(amount: amount, category: category, in: AppData.container.mainContext)
        return .result(dialog: "\(category.rawValue) de \(Fmt.euros(amount)) ajouté aux frais.")
    }
}

struct AddTripIntent: AppIntent {
    static let title: LocalizedStringResource = "Ajouter un trajet professionnel"
    static let description = IntentDescription("Note les kilomètres d'un trajet professionnel.")

    @Parameter(title: "Distance totale (km)", inclusiveRange: (0.1, 5000), requestValueDialog: "Combien de kilomètres en tout ?") var km: Double
    @Parameter(title: "Motif") var purpose: String?

    static var parameterSummary: some ParameterSummary { Summary("Ajouter un trajet pro de \(\.$km) km") { \.$purpose } }

    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        try QuickEntry.addTrip(km: km, purpose: purpose, in: AppData.container.mainContext)
        return .result(dialog: "Trajet professionnel de \(Fmt.trip(km)) ajouté.")
    }
}

extension ExpenseCategory: AppEnum {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Catégorie"
    static let caseDisplayRepresentations: [ExpenseCategory: DisplayRepresentation] = [
        .toll: "Péage", .parking: "Parking", .fine: "Amende", .wash: "Lavage", .accessory: "Accessoires", .other: "Autre",
    ]
}

/// Chaque phrase doit contenir le nom de l'app, et ne peut pas contenir de nombre libre : Siri demande le montant ensuite.
struct SoupapeShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: AddFillIntent(), phrases: [
            "Ajoute un plein dans \(.applicationName)", "Ajouter un plein dans \(.applicationName)", "Note un plein dans \(.applicationName)",
            "Nouveau plein \(.applicationName)", "J'ai fait le plein \(.applicationName)",
        ], shortTitle: "Ajouter un plein", systemImageName: "fuelpump.fill")
        AppShortcut(intent: AddExpenseIntent(), phrases: [
            "Ajoute un \(\.$category) dans \(.applicationName)", "Ajoute une \(\.$category) dans \(.applicationName)",
            "Note un \(\.$category) dans \(.applicationName)", "Note une \(\.$category) dans \(.applicationName)",
            "Ajoute une dépense dans \(.applicationName)", "Nouvelle dépense \(.applicationName)",
        ], shortTitle: "Ajouter une dépense", systemImageName: "creditcard.fill")
        AppShortcut(intent: AddTripIntent(), phrases: [
            "Ajoute un trajet pro dans \(.applicationName)", "Ajoute un trajet professionnel dans \(.applicationName)", "Note un trajet pro dans \(.applicationName)",
        ], shortTitle: "Ajouter un trajet pro", systemImageName: "briefcase.fill")
    }
}
