import SwiftData
import SwiftUI

struct MileageScreen: View {
    @Query(sort: \OdometerReading.date, order: .reverse) private var readings: [OdometerReading]
    @Query private var fills: [FillUp]
    @Query private var services: [ServiceEntry]
    @Environment(\.modelContext) private var context
    @AppStorage(SettingsKey.fiscalPower) private var power = 5
    @AppStorage(SettingsKey.isElectric) private var isElectric = false
    @State private var isAdding = false
    @State private var edited: OdometerReading?

    var body: some View {
        let stats = MileageStats(fuel: fills.map(\.record), mileage: readings.map(\.record), maintenance: services.map(\.record))
        let now = Date.now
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
                NavigationLink {
                    AllowanceScreen(yearKm: stats.distance(in: .year, of: now))
                } label: {
                    LabeledContent {
                        Text(Fmt.eurosShort(MileageAllowance.amount(power: power, km: stats.distance(in: .year, of: now), electric: isElectric)))
                            .font(.body.weight(.semibold).monospacedDigit()).foregroundStyle(Theme.ink)
                    } label: {
                        Text("Barème kilométrique")
                        Text("Frais réels, km de l'année")
                    }
                }
            }
            .listRowBackground(Theme.card)

            Section("Relevés") {
                if readings.isEmpty {
                    EmptyRow(symbol: "gauge.with.needle", title: "Aucun relevé", message: "Les compteurs notés avec tes pleins et tes entretiens comptent déjà.")
                }
                ForEach(readings) { r in
                    EntryRow(symbol: "gauge.with.needle", title: Fmt.km(r.odometer), subtitle: r.note.nilIfEmpty ?? "Relevé manuel",
                             value: Fmt.dayMonth(r.date), detail: String(Calendar.current.component(.year, from: r.date)))
                        .entryActions { edited = r } delete: { context.delete(r) }
                }
            }
        }
        .sheet(isPresented: $isAdding) { ReadingEditor(reading: nil, last: stats.current?.value) }
        .sheet(item: $edited) { ReadingEditor(reading: $0, last: nil) }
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

struct AllowanceScreen: View {
    var yearKm: Double
    @AppStorage(SettingsKey.fiscalPower) private var power = 5
    @AppStorage(SettingsKey.isElectric) private var isElectric = false
    @State private var km = ""

    var body: some View {
        let distance = Fmt.parse(km) ?? 0
        Form {
            ClusterSection {
                VStack(spacing: 6) {
                    Text(Fmt.euros(MileageAllowance.amount(power: power, km: distance, electric: isElectric)))
                        .font(.figure(.largeTitle)).minimumScaleFactor(0.6).lineLimit(1).contentTransition(.numericText())
                    Text("pour \(Fmt.km(distance))").font(.footnote).foregroundStyle(Theme.OnCluster.secondary)
                }
            }
            Section {
                NumberField(title: "Distance", unit: "km", keyboard: .numberPad, text: $km)
                Picker("Puissance fiscale", selection: $power) {
                    ForEach(MileageAllowance.powers, id: \.self) { Text(MileageAllowance.label($0)).tag($0) }
                }
                Toggle("Véhicule électrique (+20 %)", isOn: $isElectric)
            } footer: {
                Text("Barème \(String(MileageAllowance.year)) pour les revenus \(String(MileageAllowance.year - 1)). Seuls les trajets professionnels sont déductibles : ajuste la distance.")
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.canvas)
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle("Barème kilométrique")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { if km.isEmpty { km = Fmt.input(yearKm, 0) } }
    }
}
