import SwiftData
import SwiftUI

struct MileageScreen: View {
    /// Un relevé saisi ici, ou le compteur noté avec un plein. Le plein n'est pas recopié :
    /// le modifier ou le supprimer met la liste à jour.
    private enum Entry: Identifiable {
        case reading(OdometerReading), fill(FillUp)

        var id: String {
            switch self {
            case .reading(let r): "reading-" + r.uid
            case .fill(let f): "fill-" + f.uid
            }
        }
        var date: Date {
            switch self {
            case .reading(let r): r.date
            case .fill(let f): f.date
            }
        }
    }

    @Query(sort: \OdometerReading.date, order: .reverse) private var readings: [OdometerReading]
    @Query private var fills: [FillUp]
    @Query private var services: [ServiceEntry]
    @Query private var trips: [WorkTrip]
    @Query private var expenses: [Expense]
    @Environment(\.modelContext) private var context
    @AppStorage(SettingsKey.fiscalPower) private var power = 5
    @AppStorage(SettingsKey.isElectric) private var isElectric = false
    @State private var isAdding = false
    @State private var edited: OdometerReading?
    @State private var request: FillRequest?

    private var entries: [Entry] {
        (readings.map(Entry.reading) + fills.filter { ($0.odometer ?? 0) > 0 }.map(Entry.fill)).sorted { $0.date > $1.date }
    }

    var body: some View {
        let stats = MileageStats(fuel: fills.map(\.record), mileage: readings.map(\.record), maintenance: services.map(\.record))
        let now = Date.now
        // Dès qu'un trajet pro est noté cette année, le barème ne compte plus que ceux-là.
        let current = deductible(in: now, stats)
        let previous = Calendar.current.date(byAdding: .year, value: -1, to: now).map { deductible(in: $0, stats) }
        TabScreen(title: "Kilométrage") {
            Button("Nouveau relevé", systemImage: "plus") { isAdding = true }.buttonStyle(.glassProminent).accessibilityIdentifier("add")
        } content: {
            ClusterSection {
                VStack(spacing: 22) {
                    VStack(spacing: 10) {
                        OdometerDrums(value: stats.current?.value)
                        Text(stats.current.map { "Relevé le \(Fmt.date($0.date))" } ?? "Ajoute un premier relevé avec +")
                            .font(.footnote)
                            .foregroundStyle(Theme.OnCluster.secondary)
                    }
                    ClusterFigures(items: [
                        ("Ce mois-ci", Fmt.km(stats.distance(in: .month, of: now))),
                        ("Cette année", Fmt.km(stats.distance(in: .year, of: now))),
                        ("Moyenne / mois", stats.perMonth.map(Fmt.km) ?? "–"),
                    ])
                }
            }

            if stats.points.count >= 2 {
                Section {
                    PeriodChart("Distance", format: Fmt.km) { stats.buckets($0, now: now) }
                }
                .listRowBackground(Theme.card)
            }

            Section {
                NavigationLink { WorkTripsScreen() } label: {
                    LabeledContent {
                        Text(current.trips == 0 ? "" : Fmt.trip(current.km)).font(.body.weight(.semibold).monospacedDigit()).foregroundStyle(Theme.ink)
                    } label: {
                        Text("Trajets professionnels")
                        Text(current.trips == 0 ? "Note-les pour un calcul juste" : "\(current.trips) trajet\(current.trips > 1 ? "s" : "") cette année")
                    }
                }
                .accessibilityIdentifier("trips")
                NavigationLink {
                    AllowanceScreen(years: [current] + (previous.map { [$0] } ?? []))
                } label: {
                    LabeledContent {
                        Text(Fmt.eurosShort(MileageAllowance.amount(power: power, km: current.km, electric: isElectric) + current.fees))
                            .font(.body.weight(.semibold).monospacedDigit()).foregroundStyle(Theme.ink)
                    } label: {
                        Text("Barème kilométrique")
                        Text(current.trips == 0 ? "Frais réels, tous les km de l'année" : "Frais réels, trajets pro" + (current.fees > 0 ? " et péages" : ""))
                    }
                }
            }
            .listRowBackground(Theme.card)

            Section("Relevés") {
                let entries = entries
                if entries.isEmpty {
                    EmptyRow(symbol: "gauge.with.needle", title: "Aucun relevé", message: "Ajoute ton kilométrage avec +, ou note-le avec un plein.")
                }
                ForEach(entries) { entry in
                    switch entry {
                    case .reading(let r):
                        row("gauge.with.needle", r.odometer, r.note.nilIfEmpty ?? "Relevé manuel", r.date)
                            .entryActions { edited = r } delete: { context.delete(r) }
                    case .fill(let f):
                        // Pas de suppression ici : elle effacerait tout le plein.
                        row("fuelpump.fill", f.odometer ?? 0, ["Plein", f.station.nilIfEmpty].compactMap { $0 }.joined(separator: " · "), f.date)
                            .entryActions { request = .edit(f) }
                    }
                }
            }
        }
        .sheet(isPresented: $isAdding) { ReadingEditor(reading: nil, last: stats.current?.value) }
        .sheet(item: $edited) { ReadingEditor(reading: $0, last: nil) }
        .sheet(item: $request) { FillEditor($0) }
    }

    private func deductible(in year: Date, _ stats: MileageStats) -> DeductibleYear {
        func isInYear(_ d: Date) -> Bool { Calendar.current.isDate(d, equalTo: year, toGranularity: .year) }
        let mine = trips.filter { isInYear($0.date) }
        let fees = expenses.filter { $0.isWork && isInYear($0.date) }.reduce(0) { $0 + $1.amount }
        return DeductibleYear(year: Calendar.current.component(.year, from: year), trips: mine.count,
                              km: mine.isEmpty ? stats.distance(in: .year, of: year) : mine.reduce(0) { $0 + $1.distance }, fees: fees)
    }

    private func row(_ symbol: String, _ odometer: Double, _ subtitle: String, _ date: Date) -> EntryRow {
        EntryRow(symbol: symbol, title: Fmt.km(odometer), subtitle: subtitle,
                 value: Fmt.dayMonth(date), detail: String(Calendar.current.component(.year, from: date)))
    }
}

private struct ReadingEditor: View {
    var reading: OdometerReading?
    @Environment(\.modelContext) private var context
    @State private var date: Date
    @State private var odometer: String
    @State private var note: String
    private let last: Double?

    init(reading: OdometerReading?, last: Double?) {
        self.reading = reading
        self.last = last
        _date = State(initialValue: reading?.date ?? .now)
        _odometer = State(initialValue: Fmt.input(reading?.odometer, 0))
        _note = State(initialValue: reading?.note ?? "")
    }

    var body: some View {
        EditorSheet(title: reading == nil ? "Nouveau relevé" : "Relevé", canSave: (Fmt.parse(odometer) ?? 0) > 0, save: save,
                    delete: reading.map { r in { context.delete(r) } }) {
            Section {
                NumberField(title: "Compteur", unit: "km", prompt: Fmt.input(last, 0), keyboard: .numberPad, text: $odometer)
                DatePicker("Date", selection: $date, in: ...Date.now, displayedComponents: .date)
            }
            Section { TextRow(title: "Note", text: $note) }
        }
        .presentationDetents([.medium, .large])
    }

    private func save() {
        let r = reading ?? OdometerReading()
        r.date = date
        r.odometer = Fmt.parse(odometer) ?? 0
        r.note = note.trimmed
        if reading == nil { context.insert(r) }
    }
}

struct DeductibleYear: Hashable {
    var year: Int
    var trips: Int
    /// Trajets professionnels, ou tous les kilomètres si aucun n'est noté.
    var km: Double
    /// Péages et parkings professionnels, déductibles en plus du barème.
    var fees: Double
}

struct AllowanceScreen: View {
    /// L'année en cours puis la précédente, celle qu'on déclare au printemps.
    var years: [DeductibleYear]
    @State private var picked = 0
    private var fees: Double { years[picked].fees }
    private var isFromTrips: Bool { years[picked].trips > 0 }
    @AppStorage(SettingsKey.fiscalPower) private var power = 5
    @AppStorage(SettingsKey.isElectric) private var isElectric = false
    @State private var km = ""

    var body: some View {
        let distance = Fmt.parse(km) ?? 0
        Form {
            ClusterSection {
                VStack(spacing: 6) {
                    Text(Fmt.euros(MileageAllowance.amount(power: power, km: distance, electric: isElectric) + fees))
                        .font(.figure(.largeTitle)).minimumScaleFactor(0.6).lineLimit(1).contentTransition(.numericText())
                    Text("pour \(Fmt.trip(distance))" + (fees > 0 ? " + \(Fmt.euros(fees)) de péages et parkings" : "")).font(.footnote).foregroundStyle(Theme.OnCluster.secondary)
                }
            }
            Section {
                Picker("Année des trajets", selection: $picked) { ForEach(years.indices, id: \.self) { Text(String(years[$0].year)).tag($0) } }
                NumberField(title: "Distance", unit: "km", text: $km)
                Picker("Puissance fiscale", selection: $power) {
                    ForEach(MileageAllowance.powers, id: \.self) { Text(MileageAllowance.label($0)).tag($0) }
                }
                Toggle("Véhicule électrique (+20 %)", isOn: $isElectric)
            } footer: {
                Text("Barème \(String(MileageAllowance.year)) pour les revenus \(String(MileageAllowance.year - 1)). " + (isFromTrips ? "Calculé sur tes trajets professionnels notés." : "Seuls les trajets professionnels sont déductibles : note-les, ou ajuste la distance."))
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.canvas)
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle("Barème kilométrique")
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: picked, initial: true) { km = Fmt.input(years[picked].km, isFromTrips ? 1 : 0) }
    }
}
