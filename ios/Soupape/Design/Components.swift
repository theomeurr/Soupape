import SwiftUI

/// Squelette commun aux quatre onglets.
struct TabScreen<Content: View, Add: View>: View {
    var title: String
    @ViewBuilder var add: Add
    @ViewBuilder var content: Content
    @State private var showsGarage = false

    var body: some View {
        NavigationStack {
            List { content }
                .listStyle(.insetGrouped)
                .listSectionSpacing(18)
                .scrollContentBackground(.hidden)
                .background(Theme.canvas)
                .navigationTitle(title)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Button("Garage", systemImage: "car.fill") { showsGarage = true }
                            .accessibilityIdentifier("garage")
                    }
                    ToolbarItem(placement: .topBarTrailing) { add }
                }
                .sheet(isPresented: $showsGarage) { GarageScreen() }
        }
    }
}

struct EntryRow: View {
    var symbol: String
    var title: String
    var subtitle: String
    var value: String
    var detail: String?

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.callout)
                .foregroundStyle(Theme.ink)
                .frame(width: 36, height: 36)
                .background(Theme.ink.opacity(0.07), in: .circle)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.body.weight(.medium)).lineLimit(1)
                Text(subtitle).font(.footnote).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 2) {
                Text(value).font(.body.weight(.semibold).monospacedDigit())
                if let detail { Text(detail).font(.footnote.monospacedDigit()).foregroundStyle(.secondary) }
            }
            .layoutPriority(1)
        }
        .foregroundStyle(Theme.ink)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}

extension View {
    /// Ligne qui ouvre une fiche au toucher et, si `delete` est fourni, se supprime au balayage.
    func entryActions(open: @escaping () -> Void, delete: (() -> Void)? = nil) -> some View {
        Button(action: open) { self }
            .buttonStyle(.plain)
            .alignmentGuide(.listRowSeparatorLeading) { _ in 48 }
            .listRowBackground(Theme.card)
            .swipeActions(edge: .trailing) {
                if let delete { Button("Supprimer", systemImage: "trash", role: .destructive, action: delete) }
            }
    }
}

/// Voyant : symbole et texte serrés, toujours lisible sans la couleur.
struct StatusTag: View {
    var text: String
    var status: DueStatus
    var color: Color

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: status.symbol)
            Text(text)
        }
        .font(.footnote.weight(.semibold))
        .foregroundStyle(color)
        .lineLimit(1)
        .fixedSize()
        .accessibilityElement(children: .combine)
    }
}

/// Titre et voyant sur une ligne si ça tient, sinon l'un sous l'autre.
struct TitleWithStatus<Title: View>: View {
    @ViewBuilder var title: Title
    var status: StatusTag?

    var body: some View {
        if let status {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) { title.fixedSize(); Spacer(minLength: 0); status }
                VStack(alignment: .leading, spacing: 4) { title; status }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            title.frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

struct EmptyRow: View {
    var symbol: String
    var title: String
    var message: String

    var body: some View {
        ContentUnavailableView(title, systemImage: symbol, description: Text(message))
            .listRowBackground(Theme.card)
    }
}

/// Fiche d'édition : annuler à gauche, valider à droite, supprimer en bas.
struct EditorSheet<Content: View>: View {
    var title: String
    var canSave: Bool
    var save: () -> Void
    var delete: (() -> Void)?
    @ViewBuilder var content: Content
    @Environment(\.dismiss) private var dismiss
    @State private var confirmsDelete = false

    var body: some View {
        NavigationStack {
            Form {
                content
                if let delete {
                    Section {
                        Button("Supprimer", role: .destructive) { confirmsDelete = true }
                            .frame(maxWidth: .infinity)
                            .confirmationDialog("Supprimer définitivement ?", isPresented: $confirmsDelete, titleVisibility: .visible) {
                                Button("Supprimer", role: .destructive) { delete(); dismiss() }
                            }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.canvas)
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Annuler", systemImage: "xmark") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Enregistrer", systemImage: "checkmark") { save(); dismiss() }
                        .disabled(!canSave)
                        .accessibilityIdentifier("save")
                }
            }
        }
    }
}

struct NumberField: View {
    var title: String
    var unit: String
    var prompt = ""
    var isComputed = false
    var keyboard: UIKeyboardType = .decimalPad
    var entry: DecimalEntry?
    @Binding var text: String

    var body: some View {
        LabeledContent {
            HStack(spacing: 5) {
                if let entry {
                    DecimalTextField(title: title, prompt: prompt, entry: entry, color: isComputed ? Theme.needle : Theme.ink, text: $text)
                } else {
                    TextField(title, text: $text, prompt: Text(prompt))
                        .keyboardType(keyboard)
                        .multilineTextAlignment(.trailing)
                        .font(.body.weight(.medium).monospacedDigit())
                        .foregroundStyle(isComputed ? Theme.needle : Theme.ink)
                        .accessibilityIdentifier(title)
                }
                Text(unit).foregroundStyle(.secondary)
            }
        } label: {
            Text(title)
        }
    }
}

struct TextRow: View {
    var title: String
    var prompt = "Facultatif"
    @Binding var text: String

    var body: some View {
        LabeledContent(title) {
            TextField(title, text: $text, prompt: Text(prompt))
                .multilineTextAlignment(.trailing)
                .accessibilityIdentifier(title)
        }
    }
}

/// Date facultative : un interrupteur, puis le calendrier.
struct OptionalDateRow: View {
    var title: String
    @Binding var date: Date?

    var body: some View {
        Toggle(title, isOn: Binding(get: { date != nil },
                                    set: { date = $0 ? Calendar.current.date(byAdding: .year, value: 1, to: .now) : nil }).animation())
        if let value = date {
            DatePicker("Le", selection: Binding(get: { value }, set: { date = $0 }), displayedComponents: .date)
        }
    }
}

/// Regroupe des éléments déjà triés par mois ou par année.
func grouped<T>(_ items: [T], by component: Calendar.Component, date: KeyPath<T, Date>) -> [(start: Date, items: [T])] {
    Dictionary(grouping: items) { Calendar.current.dateInterval(of: component, for: $0[keyPath: date])!.start }
        .map { ($0.key, $0.value) }
        .sorted { $0.0 > $1.0 }
}
