import SwiftData
import SwiftUI

struct InsuranceScreen: View {
    @Query(sort: \InsurancePayment.date, order: .reverse) private var payments: [InsurancePayment]
    @Environment(\.modelContext) private var context
    @Query private var plans: [InsurancePlan]
    @State private var isAdding = false
    @State private var configuresAuto = false
    @State private var edited: InsurancePayment?

    var body: some View {
        let latest = payments.first
        let renewal = payments.first { $0.renewalDate != nil }?.renewalDate
        let year = payments.filter { Calendar.current.isDate($0.date, equalTo: .now, toGranularity: .year) }.reduce(0) { $0 + $1.amount }

        TabScreen(title: "Assurance") {
            Button("Nouvelle cotisation", systemImage: "plus") { isAdding = true }.buttonStyle(.glassProminent).accessibilityIdentifier("add")
        } content: {
            ClusterSection {
                VStack(spacing: 22) {
                    VStack(alignment: .leading, spacing: 14) {
                        HStack {
                            Text(latest?.insurer.nilIfEmpty ?? "Mon assurance").font(.title3.weight(.semibold)).lineLimit(1)
                            Spacer()
                            if let f = latest?.formula { Text(f).font(.footnote.weight(.semibold)).foregroundStyle(Theme.OnCluster.secondary) }
                        }
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text(latest.map { Fmt.euros($0.monthlyCost) } ?? "–")
                                .font(.system(size: 42, weight: .semibold).monospacedDigit()).contentTransition(.numericText())
                            Text("par mois").foregroundStyle(Theme.OnCluster.secondary)
                        }
                        .lineLimit(1).minimumScaleFactor(0.6)
                        renewalStrip(renewal)
                    }
                    ClusterFigures(items: [
                        ("Cette année", Fmt.eurosShort(year)),
                        ("Sur 12 mois", latest.map { Fmt.eurosShort($0.monthlyCost * 12) } ?? "–"),
                        ("Total payé", Fmt.eurosShort(payments.reduce(0) { $0 + $1.amount })),
                    ])
                }
            }

            Section {
                Button { configuresAuto = true } label: { AutoInsuranceRow(schedule: plans.first?.schedule) }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("autoInsurance")
            }
            .listRowBackground(Theme.card)

            if payments.count >= 2 {
                Section {
                    PeriodChart("Cotisations", format: Fmt.euros) { Buckets.sum(payments.map { ($0.date, $0.amount) }, by: $0, now: .now) }
                }
                .listRowBackground(Theme.card)
            }

            if payments.isEmpty {
                Section { EmptyRow(symbol: "shield.lefthalf.filled", title: "Aucune cotisation", message: "Note ta prime, mensuelle ou annuelle, et joins ton contrat.") }
            }
            ForEach(grouped(payments, by: .year, date: \.date), id: \.start) { group in
                Section {
                    ForEach(group.items) { p in
                        EntryRow(symbol: "shield.lefthalf.filled", title: p.insurer.nilIfEmpty ?? "Cotisation",
                                 subtitle: [Fmt.dayMonth(p.date), p.formula, (p.attachments?.isEmpty ?? true) ? nil : "contrat joint"].compactMap { $0 }.joined(separator: " · "),
                                 value: Fmt.euros(p.amount), detail: PaymentPeriod.label(p.periodMonths))
                            .entryActions { edited = p } delete: { AutoInsurance.delete(p, in: context) }
                    }
                } header: {
                    HStack {
                        Text(String(Calendar.current.component(.year, from: group.start)))
                        Spacer()
                        Text(Fmt.euros(group.items.reduce(0) { $0 + $1.amount })).monospacedDigit()
                    }
                }
            }
        }
        .sheet(isPresented: $isAdding) { PaymentEditor(payment: nil, previous: latest, renewal: renewal) }
        .sheet(isPresented: $configuresAuto) { AutoInsuranceEditor(plan: plans.first, latest: latest) }
        .sheet(item: $edited) { PaymentEditor(payment: $0, previous: nil, renewal: nil) }
    }

    @ViewBuilder private func renewalStrip(_ renewal: Date?) -> some View {
        if let renewal {
            let days = Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: .now), to: Calendar.current.startOfDay(for: renewal)).day ?? 0
            let status: DueStatus = days < 0 ? .overdue : days <= 60 ? .soon : .ok
            TickStrip(progress: 1 - Double(days) / 365, count: 36, color: status == .ok ? Theme.OnCluster.primary : status.lamp).frame(height: 20)
            Text(days < 0 ? "Échéance passée le \(Fmt.date(renewal))" : "Renouvellement le \(Fmt.date(renewal)), dans \(days) jour\(days > 1 ? "s" : "")")
                .font(.footnote).foregroundStyle(status == .ok ? Theme.OnCluster.secondary : status.lamp)
        } else if !payments.isEmpty {
            Text("Ajoute la date de renouvellement sur une cotisation pour suivre l'échéance.").font(.footnote).foregroundStyle(Theme.OnCluster.secondary)
        }
    }
}

enum PaymentPeriod {
    static let options = [1, 3, 6, 12]
    static func label(_ months: Int) -> String {
        switch months {
        case 1: "Mensuel"
        case 3: "Trimestriel"
        case 6: "Semestriel"
        case 12: "Annuel"
        default: "\(months) mois"
        }
    }
}

private struct PaymentEditor: View {
    var payment: InsurancePayment?
    @Environment(\.modelContext) private var context
    @State private var date: Date
    @State private var amount: String
    @State private var insurer: String
    @State private var formula: String
    @State private var period: Int
    @State private var renewal: Date?
    @State private var note: String
    @State private var files: [DraftFile]

    /// Une nouvelle cotisation reprend l'assureur, la formule et le montant de la précédente.
    init(payment: InsurancePayment?, previous: InsurancePayment?, renewal: Date?) {
        self.payment = payment
        let model = payment ?? previous
        _date = State(initialValue: payment?.date ?? .now)
        _amount = State(initialValue: Fmt.fixed(model?.amount))
        _insurer = State(initialValue: model?.insurer ?? "")
        _formula = State(initialValue: model?.formula ?? "")
        _period = State(initialValue: model?.periodMonths ?? 1)
        _renewal = State(initialValue: payment?.renewalDate ?? renewal)
        _note = State(initialValue: payment?.note ?? "")
        _files = State(initialValue: (payment?.attachments).ordered.map(DraftFile.init))
    }

    var body: some View {
        EditorSheet(title: payment == nil ? "Nouvelle cotisation" : "Cotisation", canSave: (Fmt.parse(amount) ?? 0) > 0, save: save,
                    delete: payment.map { p in { AutoInsurance.delete(p, in: context) } }) {
            Section {
                NumberField(title: "Montant", unit: "€", prompt: "0,00", entry: .hundredths, text: $amount)
                Picker("Périodicité", selection: $period) {
                    ForEach(PaymentPeriod.options.contains(period) ? PaymentPeriod.options : PaymentPeriod.options + [period], id: \.self) { Text(PaymentPeriod.label($0)).tag($0) }
                }
                DatePicker("Date", selection: $date, displayedComponents: .date)
            }
            Section {
                TextRow(title: "Assureur", prompt: "Nom de l'assureur", text: $insurer)
                Picker("Formule", selection: $formula) {
                    Text("Non précisée").tag("")
                    ForEach(InsuranceFormula.allCases) { Text($0.rawValue).tag($0.rawValue) }
                }
                OptionalDateRow(title: "Date de renouvellement", date: $renewal)
            }
            AttachmentsSection(title: "Contrat et attestation", files: $files)
            Section { TextRow(title: "Note", text: $note) }
        }
    }

    private func save() {
        let p = payment ?? InsurancePayment()
        p.date = date
        p.amount = Fmt.parse(amount) ?? 0
        p.periodMonths = period
        p.insurer = insurer.trimmed
        p.formula = formula.nilIfEmpty
        p.renewalDate = renewal
        p.note = note.trimmed
        if payment == nil { context.insert(p) }
        p.attachments = files.commit(replacing: p.attachments, in: context)
    }
}
