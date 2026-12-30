import SwiftData
import SwiftUI

/// Ligne de l'onglet Assurance : résume les cotisations automatiques et ouvre leurs réglages.
struct AutoInsuranceRow: View {
    var schedule: InsuranceSchedule?

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: "calendar.badge.clock").font(.title3).frame(width: 32).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text("Cotisation automatique").font(.body.weight(.medium))
                Text(summary).font(.footnote).foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary).accessibilityHidden(true)
        }
        .foregroundStyle(Theme.ink)
        .contentShape(.rect)
    }

    private var summary: String {
        guard let schedule else { return "Ajoutée chaque mois à la date de ton choix" }
        guard let next = schedule.next(after: .now) else { return "Aucune échéance à venir" }
        return "\(Fmt.euros(next.amount)), prochaine le \(Fmt.date(next.date))"
    }
}

struct AutoInsuranceEditor: View {
    private struct DraftPrice: Identifiable {
        let id = UUID()
        var from: Date
        var amount: String
    }

    var plan: InsurancePlan?
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var day: Int
    @State private var prices: [DraftPrice]
    @State private var insurer: String
    @State private var formula: String
    @State private var confirmsStop = false

    init(plan: InsurancePlan?, latest: InsurancePayment?) {
        self.plan = plan
        _day = State(initialValue: plan?.day ?? Calendar.current.component(.day, from: latest?.date ?? .now))
        let steps = (plan?.prices ?? []).sorted { $0.from < $1.from }.map { DraftPrice(from: $0.from, amount: Fmt.fixed($0.amount)) }
        _prices = State(initialValue: steps.isEmpty ? [DraftPrice(from: Calendar.current.startOfDay(for: .now), amount: Fmt.fixed(latest?.monthlyCost))] : steps)
        _insurer = State(initialValue: plan?.insurer ?? latest?.insurer ?? "")
        _formula = State(initialValue: (plan == nil ? latest?.formula : plan?.formula) ?? "")
    }

    var body: some View {
        EditorSheet(title: "Cotisation automatique", canSave: prices.allSatisfy { (Fmt.parse($0.amount) ?? 0) > 0 }, save: save) {
            Section {
                Picker("Jour du prélèvement", selection: $day) {
                    ForEach(1...31, id: \.self) { Text($0 == 1 ? "1er" : "\($0)").tag($0) }
                }
                TextRow(title: "Assureur", prompt: "Nom de l'assureur", text: $insurer)
                Picker("Formule", selection: $formula) {
                    Text("Non précisée").tag("")
                    ForEach(InsuranceFormula.allCases) { Text($0.rawValue).tag($0.rawValue) }
                }
            } footer: {
                Text(day > 28 ? "Les mois plus courts, la cotisation est notée le dernier jour." : "Une cotisation est ajoutée chaque mois à cette date.")
            }
            ForEach($prices) { $price in
                let isFirst = price.id == prices.first?.id
                Section(isFirst ? "Prix de départ" : "Changement de prix") {
                    NumberField(title: "Montant par mois", unit: "€", prompt: "0,00", entry: .hundredths, text: $price.amount)
                    DatePicker("À partir du", selection: $price.from, displayedComponents: .date)
                    if prices.count > 1 {
                        Button("Retirer ce prix", role: .destructive) { withAnimation { prices.removeAll { $0.id == price.id } } }
                    }
                }
            }
            Section {
                Button("Ajouter un changement de prix", systemImage: "plus") {
                    withAnimation { prices.append(DraftPrice(from: Calendar.current.startOfDay(for: .now), amount: "")) }
                }
            } footer: {
                Text("Les mois passés depuis la première date sont ajoutés aussi. Ceux qui ont déjà une cotisation ne sont pas doublés.")
            }
            if plan != nil {
                Section {
                    Button("Arrêter l'ajout automatique", role: .destructive) { confirmsStop = true }
                        .frame(maxWidth: .infinity)
                        .confirmationDialog("Arrêter l'ajout automatique ?", isPresented: $confirmsStop, titleVisibility: .visible) {
                            Button("Arrêter", role: .destructive) { try? AutoInsurance.stop(context); dismiss() }
                        } message: {
                            Text("Les cotisations déjà ajoutées sont conservées.")
                        }
                }
            }
        }
    }

    private func save() {
        let steps = prices.map { PriceStep(from: Calendar.current.startOfDay(for: $0.from), amount: Fmt.parse($0.amount) ?? 0) }.sorted { $0.from < $1.from }
        try? AutoInsurance.save(InsuranceSchedule(day: day, prices: steps, insurer: insurer.trimmed.nilIfEmpty, formula: formula.nilIfEmpty,
                                                  skipped: plan?.skipped ?? []), in: context)
    }
}
