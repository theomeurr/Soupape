import SwiftData
import SwiftUI

struct WorkTripsScreen: View {
    @Query(sort: \WorkTrip.date, order: .reverse) private var trips: [WorkTrip]
    @Environment(\.modelContext) private var context
    @State private var isAdding = false
    @State private var edited: WorkTrip?

    var body: some View {
        List {
            if trips.isEmpty {
                EmptyRow(symbol: "briefcase", title: "Aucun trajet", message: "Note tes trajets professionnels : le barème kilométrique ne comptera qu'eux.")
            }
            ForEach(grouped(trips, by: .year, date: \.date), id: \.start) { group in
                Section {
                    ForEach(group.items) { t in
                        EntryRow(symbol: t.isRoundTrip ? "arrow.left.arrow.right" : "arrow.right", title: t.purpose.nilIfEmpty ?? "Trajet professionnel",
                                 subtitle: [Fmt.dayMonth(t.date), t.destination.nilIfEmpty].compactMap { $0 }.joined(separator: " · "),
                                 value: Fmt.trip(t.distance), detail: t.isRoundTrip ? "Aller-retour" : "Aller")
                            .entryActions { edited = t } delete: { context.delete(t) }
                            .swipeActions(edge: .leading) {
                                Button("Refaire aujourd'hui", systemImage: "arrow.clockwise") { withAnimation { repeatToday(t) } }.tint(.green)
                            }
                    }
                } header: {
                    HStack {
                        Text(String(Calendar.current.component(.year, from: group.start)))
                        Spacer()
                        Text(Fmt.trip(group.items.reduce(0) { $0 + $1.distance })).monospacedDigit()
                    }
                } footer: {
                    if group.start == Calendar.current.dateInterval(of: .year, for: trips.first?.date ?? .now)?.start {
                        Text("Balaye un trajet vers la droite pour le refaire aujourd'hui.")
                    }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.canvas)
        .navigationTitle("Trajets pro")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Nouveau trajet", systemImage: "plus") { isAdding = true }.buttonStyle(.glassProminent).accessibilityIdentifier("addTrip")
            }
        }
        .sheet(isPresented: $isAdding) { TripEditor(trip: nil) }
        .sheet(item: $edited) { TripEditor(trip: $0) }
    }

    private func repeatToday(_ t: WorkTrip) {
        let copy = WorkTrip()
        (copy.purpose, copy.destination, copy.km, copy.isRoundTrip) = (t.purpose, t.destination, t.km, t.isRoundTrip)
        context.insert(copy)
    }
}

private struct TripEditor: View {
    var trip: WorkTrip?
    @Environment(\.modelContext) private var context
    @State private var km: String
    @State private var isRoundTrip: Bool
    @State private var date: Date
    @State private var purpose: String
    @State private var destination: String
    @State private var note: String

    init(trip: WorkTrip?) {
        self.trip = trip
        _km = State(initialValue: Fmt.input(trip?.km, 1))
        _isRoundTrip = State(initialValue: trip?.isRoundTrip ?? true)
        _date = State(initialValue: trip?.date ?? .now)
        _purpose = State(initialValue: trip?.purpose ?? "")
        _destination = State(initialValue: trip?.destination ?? "")
        _note = State(initialValue: trip?.note ?? "")
    }

    var body: some View {
        EditorSheet(title: trip == nil ? "Nouveau trajet" : "Trajet", canSave: (Fmt.parse(km) ?? 0) > 0, save: save,
                    delete: trip.map { t in { context.delete(t) } }) {
            Section {
                NumberField(title: "Distance de l'aller", unit: "km", prompt: "0", text: $km)
                Toggle("Aller-retour", isOn: $isRoundTrip)
                DatePicker("Date", selection: $date, in: ...Date.now, displayedComponents: .date)
            } footer: {
                if isRoundTrip, let v = Fmt.parse(km), v > 0 { Text("\(Fmt.trip(v * 2)) comptés.") }
            }
            Section {
                TextRow(title: "Motif", prompt: "Rendez-vous client", text: $purpose)
                TextRow(title: "Destination", text: $destination)
                TextRow(title: "Note", text: $note)
            } footer: {
                Text("Garde le motif et la destination : ce sont tes justificatifs. Pour le domicile-travail, le fisc limite en général l'aller à 40 km.")
            }
        }
    }

    private func save() {
        let t = trip ?? WorkTrip()
        t.km = Fmt.parse(km) ?? 0
        t.isRoundTrip = isRoundTrip
        t.date = date
        t.purpose = purpose.trimmed
        t.destination = destination.trimmed
        t.note = note.trimmed
        if trip == nil { context.insert(t) }
    }
}
