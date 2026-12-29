import SwiftData
import SwiftUI

struct ServiceScreen: View {
    @Query(sort: \ServiceEntry.date, order: .reverse) private var entries: [ServiceEntry]
    @Query private var reminders: [ServiceReminder]
    @Query private var fills: [FillUp]
    @Query private var readings: [OdometerReading]
    @Environment(\.modelContext) private var context
    @AppStorage(SettingsKey.alerts) private var alerts = false
    @State private var sheet: Sheet?

    enum Sheet: Identifiable {
        case newEntry, newReminder, entry(ServiceEntry), reminder(ServiceReminder)
        var id: String {
            switch self {
            case .newEntry: "newEntry"
            case .newReminder: "newReminder"
            case .entry(let e): e.uid
            case .reminder(let r): r.uid
            }
        }
    }

    var body: some View {
        let mileage = MileageStats(fuel: fills.map(\.record), mileage: readings.map(\.record), maintenance: entries.map(\.record))
        let odometer = mileage.current?.value
        let dues = ReminderDue.sorted(reminders.map(\.record), odometer: odometer, now: .now)
        let total = entries.reduce(0) { $0 + $1.cost }
        let year = entries.filter { Calendar.current.isDate($0.date, equalTo: .now, toGranularity: .year) }.reduce(0) { $0 + $1.cost }

        TabScreen(title: "Entretien") {
            Menu {
                Button("Intervention", systemImage: "wrench.and.screwdriver") { sheet = .newEntry }
                Button("Rappel", systemImage: "bell") { sheet = .newReminder }
            } label: { Label("Ajouter", systemImage: "plus") }
                .buttonStyle(.glassProminent)
                .accessibilityIdentifier("add")
        } content: {
            ClusterSection {
                VStack(spacing: 22) {
                    if let next = dues.first { hero(next) } else {
                        VStack(spacing: 12) {
                            Text("Aucun rappel").font(.title3.weight(.semibold))
                            Text("Vidange, contrôle technique, pneus : Soupape te dit quand c'est le moment.")
                                .font(.footnote).foregroundStyle(Theme.OnCluster.secondary).multilineTextAlignment(.center)
                            Button("Créer un rappel") { sheet = .newReminder }
                                .buttonStyle(.borderedProminent).tint(Theme.OnCluster.primary).foregroundStyle(Color(hex: 0x201D19))
                        }
                    }
                    ClusterFigures(items: [
                        ("Cette année", Fmt.eurosShort(year)),
                        ("Total", Fmt.eurosShort(total)),
                        ("Coût / km", mileage.total > 0 && total > 0 ? Fmt.number(total / mileage.total, 2) + " €" : "–"),
                    ])
                }
            }

            if !dues.isEmpty {
                Section {
                    ForEach(dues) { due in
                        if let r = reminders.first(where: { $0.uid == due.id }) {
                            Button { sheet = .reminder(r) } label: { ReminderRow(due: due) }
                                .buttonStyle(.plain)
                                .listRowBackground(Theme.card)
                                .swipeActions(edge: .leading) {
                                    Button("C'est fait", systemImage: "checkmark") {
                                        withAnimation { r.markDone(odometer: odometer) }
                                    }.tint(.green)
                                }
                                .swipeActions(edge: .trailing) {
                                    Button("Supprimer", systemImage: "trash", role: .destructive) { context.delete(r) }
                                }
                        }
                    }
                } header: { Text("À venir") } footer: {
                    if !alerts {
                        Button("Être prévenu avant les échéances") {
                            Task {
                                alerts = await Alerts.requestPermission()
                                Alerts.refresh(context)
                            }
                        }
                        .font(.footnote.weight(.semibold))
                    }
                }
            }

            if total > 0 {
                Section {
                    PeriodChart("Dépenses", period: .year, format: Fmt.euros) { Buckets.sum(entries.map { ($0.date, $0.cost) }, by: $0, now: .now) }
                    Breakdown(items: Dictionary(grouping: entries, by: \.category).map { ($0.key, $0.value.reduce(0) { $0 + $1.cost }) }
                        .filter { $0.1 > 0 }.sorted { $0.1 > $1.1 })
                }
                .listRowBackground(Theme.card)
            }

            if entries.isEmpty {
                Section { EmptyRow(symbol: "wrench.and.screwdriver", title: "Aucune intervention", message: "Garde ici tes vidanges, pneus et révisions, avec leurs factures.") }
            }
            ForEach(grouped(entries, by: .year, date: \.date), id: \.start) { group in
                Section {
                    ForEach(group.items) { e in
                        EntryRow(symbol: ServiceCategory.symbol(e.category), title: e.title.nilIfEmpty ?? e.category,
                                 subtitle: [Fmt.dayMonth(e.date), e.garage.nilIfEmpty, files(e)].compactMap { $0 }.joined(separator: " · "),
                                 value: Fmt.euros(e.cost), detail: e.odometer.map(Fmt.km))
                            .entryActions { sheet = .entry(e) } delete: { context.delete(e) }
                    }
                } header: {
                    HStack {
                        Text(String(Calendar.current.component(.year, from: group.start)))
                        Spacer()
                        Text(Fmt.euros(group.items.reduce(0) { $0 + $1.cost })).monospacedDigit()
                    }
                }
            }
        }
        .sheet(item: $sheet) { s in
            switch s {
            case .newEntry: ServiceEditor(entry: nil, odometer: odometer)
            case .entry(let e): ServiceEditor(entry: e, odometer: odometer)
            case .newReminder: ReminderEditor(reminder: nil, odometer: odometer)
            case .reminder(let r): ReminderEditor(reminder: r, odometer: odometer)
            }
        }
    }

    private func hero(_ due: ReminderDue) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(due.reminder.title).font(.title3.weight(.semibold)).lineLimit(1)
                Spacer()
                Label(due.status.label, systemImage: due.status.symbol).font(.footnote.weight(.semibold)).foregroundStyle(due.status.lamp)
            }
            if let h = due.headline {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(h.value).font(.system(size: 46, weight: .semibold).width(.expanded).monospacedDigit()).contentTransition(.numericText())
                    Text(h.unit + (due.status == .overdue ? " de retard" : " restants")).foregroundStyle(Theme.OnCluster.secondary)
                }
                .lineLimit(1).minimumScaleFactor(0.6)
            } else {
                Text(due.summary).font(.footnote).foregroundStyle(Theme.OnCluster.secondary)
            }
            TickStrip(progress: due.progress, color: due.status.lamp).frame(height: 20)
        }
        .accessibilityElement(children: .combine)
    }

    private func files(_ e: ServiceEntry) -> String? {
        let n = e.attachments?.count ?? 0
        return n == 0 ? nil : n == 1 ? "1 facture" : "\(n) factures"
    }
}

private struct ReminderRow: View {
    var due: ReminderDue

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .firstTextBaseline) {
                Text(due.reminder.title).font(.body.weight(.medium)).lineLimit(1)
                Spacer(minLength: 8)
                Label(due.summary, systemImage: due.status.symbol).font(.footnote.weight(.semibold)).foregroundStyle(due.status.color).lineLimit(1).layoutPriority(1)
            }
            TickStrip(progress: due.progress, count: 48, color: due.status.color, track: Theme.ink.opacity(0.12)).frame(height: 9)
            Text(target).font(.footnote).foregroundStyle(.secondary)
        }
        .foregroundStyle(Theme.ink)
        .padding(.vertical, 4)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }

    private var target: String {
        [due.nextOdometer.map { "à " + Fmt.km($0) }, due.nextDate.map { "le " + Fmt.date($0) }].compactMap { $0 }.joined(separator: " ou ").capitalizedFirst
    }
}

extension String {
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}

private struct Breakdown: View {
    var items: [(name: String, total: Double)]

    var body: some View {
        let top = items.first?.total ?? 1
        VStack(spacing: 12) {
            ForEach(items, id: \.name) { item in
                VStack(spacing: 5) {
                    HStack { Text(item.name); Spacer(); Text(Fmt.euros(item.total)).fontWeight(.medium).monospacedDigit() }.font(.subheadline)
                    GeometryReader { geo in Capsule().fill(Theme.ink.opacity(0.82)).frame(width: max(6, geo.size.width * item.total / top)) }.frame(height: 6)
                }
                .accessibilityElement(children: .combine)
            }
        }
        .padding(.vertical, 8)
    }
}

private struct ServiceEditor: View {
    var entry: ServiceEntry?
    @Environment(\.modelContext) private var context
    @Query private var reminders: [ServiceReminder]
    @State private var date: Date
    @State private var category: String
    @State private var title: String
    @State private var cost: String
    @State private var odometer: String
    @State private var garage: String
    @State private var note: String
    @State private var files: [DraftFile]
    @State private var resets = true
    private let last: Double?

    init(entry: ServiceEntry?, odometer: Double?) {
        self.entry = entry
        last = odometer
        _date = State(initialValue: entry?.date ?? .now)
        _category = State(initialValue: entry?.category ?? ServiceCategory.oil.rawValue)
        _title = State(initialValue: entry?.title ?? "")
        _cost = State(initialValue: Fmt.input(entry?.cost, 2))
        _odometer = State(initialValue: Fmt.input(entry?.odometer, 0))
        _garage = State(initialValue: entry?.garage ?? "")
        _note = State(initialValue: entry?.note ?? "")
        _files = State(initialValue: (entry?.attachments).ordered.map(DraftFile.init))
    }

    /// Une vidange notée remet à zéro le rappel de vidange.
    private var matching: ServiceReminder? { entry == nil ? reminders.first { $0.category == category } : nil }

    var body: some View {
        EditorSheet(title: entry == nil ? "Nouvelle intervention" : "Intervention", canSave: true, save: save,
                    delete: entry.map { e in { context.delete(e) } }) {
            Section {
                Picker("Catégorie", selection: $category) {
                    ForEach(ServiceCategory.allCases) { Label($0.rawValue, systemImage: ServiceCategory.symbol($0.rawValue)).tag($0.rawValue) }
                }
                TextRow(title: "Intitulé", prompt: category, text: $title)
                NumberField(title: "Coût", unit: "€", prompt: "0", text: $cost)
            }
            Section {
                DatePicker("Date", selection: $date, in: ...Date.now, displayedComponents: .date)
                NumberField(title: "Compteur", unit: "km", prompt: Fmt.input(last, 0), keyboard: .numberPad, text: $odometer)
                TextRow(title: "Garage", text: $garage)
            }
            if let r = matching {
                Section { Toggle("Remettre à zéro le rappel « \(r.title) »", isOn: $resets) }
            }
            AttachmentsSection(title: "Factures", files: $files)
            Section { TextRow(title: "Note", text: $note) }
        }
    }

    private func save() {
        let e = entry ?? ServiceEntry()
        e.date = date
        e.category = category
        e.title = title.trimmed.nilIfEmpty ?? category
        e.cost = Fmt.parse(cost) ?? 0
        e.odometer = Fmt.parse(odometer).flatMap { $0 > 0 ? $0 : nil }
        e.garage = garage.trimmed
        e.note = note.trimmed
        if let r = matching, resets { r.markDone(on: date, odometer: e.odometer ?? last) }
        if entry == nil { context.insert(e) }
        e.attachments = files.commit(replacing: e.attachments, in: context)
    }
}

private struct ReminderEditor: View {
    var reminder: ServiceReminder?
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var title: String
    @State private var category: String
    @State private var km: String
    @State private var months: String
    @State private var anchorDate: Date
    @State private var anchorOdometer: String
    private let odometer: Double?

    init(reminder: ServiceReminder?, odometer: Double?) {
        self.reminder = reminder
        self.odometer = odometer
        _title = State(initialValue: reminder?.title ?? "")
        _category = State(initialValue: reminder?.category ?? ServiceCategory.oil.rawValue)
        _km = State(initialValue: Fmt.input(reminder == nil ? 10_000 : reminder?.intervalKm, 0))
        _months = State(initialValue: Fmt.input(reminder == nil ? 12 : reminder?.intervalMonths.map(Double.init), 0))
        _anchorDate = State(initialValue: reminder?.anchorDate ?? .now)
        _anchorOdometer = State(initialValue: Fmt.input(reminder == nil ? odometer : reminder?.anchorOdometer, 0))
    }

    private func positive(_ s: String) -> Double? { Fmt.parse(s).flatMap { $0 >= 1 ? $0 : nil } }

    var body: some View {
        EditorSheet(title: reminder == nil ? "Nouveau rappel" : "Rappel", canSave: positive(km) != nil || positive(months) != nil, save: save,
                    delete: reminder.map { r in { context.delete(r) } }) {
            if let reminder {
                Section {
                    Button("Marquer comme fait aujourd'hui", systemImage: "checkmark.circle.fill") {
                        reminder.markDone(odometer: odometer)
                        dismiss()
                    }
                }
            }
            Section {
                Picker("Catégorie", selection: $category) { ForEach(ServiceCategory.allCases) { Text($0.rawValue).tag($0.rawValue) } }
                TextRow(title: "Intitulé", prompt: category, text: $title)
            }
            Section {
                NumberField(title: "Tous les", unit: "km", prompt: "–", keyboard: .numberPad, text: $km)
                NumberField(title: "Ou tous les", unit: "mois", prompt: "–", keyboard: .numberPad, text: $months)
            } footer: { Text("Le premier des deux qui arrive déclenche le rappel. Laisse vide ce qui ne s'applique pas.") }
            Section("Dernière fois") {
                DatePicker("Date", selection: $anchorDate, in: ...Date.now, displayedComponents: .date)
                NumberField(title: "Compteur", unit: "km", prompt: "–", keyboard: .numberPad, text: $anchorOdometer)
            }
        }
    }

    private func save() {
        let r = reminder ?? ServiceReminder()
        r.title = title.trimmed.nilIfEmpty ?? category
        r.category = category
        r.intervalKm = positive(km)
        r.intervalMonths = positive(months).map { Int($0) }
        r.anchorDate = anchorDate
        r.anchorOdometer = positive(anchorOdometer)
        if reminder == nil { context.insert(r) }
    }
}
