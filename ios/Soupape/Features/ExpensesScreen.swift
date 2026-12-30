import SwiftData
import SwiftUI

struct ExpensesScreen: View {
    @Query(sort: \Expense.date, order: .reverse) private var expenses: [Expense]
    @Environment(\.modelContext) private var context
    @State private var isAdding = false
    @State private var edited: Expense?

    private var byCategory: [(String, Double)] {
        Dictionary(grouping: expenses, by: \.category)
            .map { ($0.key, $0.value.reduce(0) { $0 + $1.amount }) }
            .filter { $0.1 > 0 }
            .sorted { $0.1 > $1.1 }
    }

    var body: some View {
        let calendar = Calendar.current
        let total = expenses.reduce(0) { $0 + $1.amount }
        let year = expenses.filter { calendar.isDate($0.date, equalTo: .now, toGranularity: .year) }.reduce(0) { $0 + $1.amount }
        let month = expenses.filter { calendar.isDate($0.date, equalTo: .now, toGranularity: .month) }.reduce(0) { $0 + $1.amount }

        TabScreen(title: "Frais") {
            Button("Nouvelle dépense", systemImage: "plus") { isAdding = true }.buttonStyle(.glassProminent).accessibilityIdentifier("add")
        } content: {
            ClusterSection {
                VStack(alignment: .leading, spacing: 22) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Autres dépenses").font(.title3.weight(.semibold))
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text(Fmt.euros(month)).font(.system(size: 42, weight: .semibold).monospacedDigit()).contentTransition(.numericText())
                            Text("ce mois-ci").foregroundStyle(Theme.OnCluster.secondary)
                        }
                        .lineLimit(1).minimumScaleFactor(0.6)
                    }
                    ClusterFigures(items: [("Cette année", Fmt.eurosShort(year)), ("Total", Fmt.eurosShort(total))])
                }
            }

            if expenses.isEmpty {
                Section { EmptyRow(symbol: "creditcard", title: "Aucune dépense", message: "Péages, parkings, amendes, lavages : tout ce qui n'est ni essence, ni entretien, ni assurance.") }
            } else {
                Section {
                    PeriodChart("Dépenses", format: Fmt.euros) { Buckets.sum(expenses.map { ($0.date, $0.amount) }, by: $0, now: .now) }
                    Breakdown(items: byCategory)
                }
                .listRowBackground(Theme.card)
            }
            ForEach(grouped(expenses, by: .month, date: \.date), id: \.start) { group in
                Section {
                    ForEach(group.items) { e in
                        EntryRow(symbol: ExpenseCategory.symbol(e.category), title: e.category,
                                 subtitle: [Fmt.dayMonth(e.date), e.isWork ? "Pro" : nil, e.note.nilIfEmpty].compactMap { $0 }.joined(separator: " · "),
                                 value: Fmt.euros(e.amount))
                            .entryActions { edited = e } delete: { context.delete(e) }
                    }
                } header: {
                    HStack {
                        Text(Fmt.monthYear(group.start))
                        Spacer()
                        Text(Fmt.euros(group.items.reduce(0) { $0 + $1.amount })).monospacedDigit()
                    }
                }
            }
        }
        .sheet(isPresented: $isAdding) { ExpenseEditor(expense: nil) }
        .sheet(item: $edited) { ExpenseEditor(expense: $0) }
    }
}

private struct ExpenseEditor: View {
    var expense: Expense?
    @Environment(\.modelContext) private var context
    @State private var amount: String
    @State private var category: String
    @State private var date: Date
    @State private var isWork: Bool
    @State private var note: String

    init(expense: Expense?) {
        self.expense = expense
        _amount = State(initialValue: Fmt.fixed(expense?.amount))
        _category = State(initialValue: expense?.category ?? ExpenseCategory.toll.rawValue)
        _date = State(initialValue: expense?.date ?? .now)
        _isWork = State(initialValue: expense?.isWork ?? false)
        _note = State(initialValue: expense?.note ?? "")
    }

    private var canBeWork: Bool { ExpenseCategory(rawValue: category)?.canBeWork ?? false }

    var body: some View {
        EditorSheet(title: expense == nil ? "Nouvelle dépense" : "Dépense", canSave: (Fmt.parse(amount) ?? 0) > 0, save: save,
                    delete: expense.map { e in { context.delete(e) } }) {
            Section {
                NumberField(title: "Montant", unit: "€", prompt: "0,00", entry: .hundredths, text: $amount)
                Picker("Catégorie", selection: $category) { ForEach(ExpenseCategory.allCases) { Text($0.rawValue).tag($0.rawValue) } }
                DatePicker("Date", selection: $date, in: ...Date.now, displayedComponents: .date)
            }
            if canBeWork {
                Section { Toggle("Trajet professionnel", isOn: $isWork) } footer: { Text("S'ajoute au barème kilométrique dans le calcul des frais réels.") }
            }
            Section { TextRow(title: "Note", text: $note) }
        }
    }

    private func save() {
        let e = expense ?? Expense()
        e.amount = Fmt.parse(amount) ?? 0
        e.category = category
        e.date = date
        e.isWork = isWork && canBeWork
        e.note = note.trimmed
        if expense == nil { context.insert(e) }
    }
}
