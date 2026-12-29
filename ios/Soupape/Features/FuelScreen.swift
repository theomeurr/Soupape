import SwiftData
import SwiftUI

struct FuelScreen: View {
    enum Metric: String, CaseIterable, Identifiable {
        case price = "Prix au litre", cost = "Dépenses", consumption = "Conso"
        var id: Self { self }
    }

    @Query(sort: \FillUp.date, order: .reverse) private var fills: [FillUp]
    @Environment(\.modelContext) private var context
    @State private var metric = Metric.price
    @State private var request: FillRequest?

    var body: some View {
        let stats = FuelStats(fills.map(\.record))
        let now = Date.now
        TabScreen(title: "Essence") {
            Button("Nouveau plein", systemImage: "plus") { request = .new() }.buttonStyle(.glassProminent).accessibilityIdentifier("add")
        } content: {
            ClusterSection {
                VStack(spacing: 18) {
                    Dial(value: stats.averageConsumption)
                        .frame(maxWidth: 250)
                        .overlay(alignment: .bottom) {
                            VStack(spacing: 0) {
                                Text(stats.averageConsumption.map { Fmt.number($0, 1) } ?? "–").font(.figure(.largeTitle)).contentTransition(.numericText())
                                Text("L/100 km").font(.caption).foregroundStyle(Theme.OnCluster.secondary)
                            }
                            .accessibilityElement(children: .combine)
                            .accessibilityLabel("Consommation moyenne")
                        }
                    if stats.averageConsumption == nil {
                        Text("Note le compteur sur deux pleins complets pour connaître ta conso.")
                            .font(.footnote).foregroundStyle(Theme.OnCluster.secondary).multilineTextAlignment(.center)
                    }
                    ClusterFigures(items: [
                        ("Ce mois-ci", Fmt.eurosShort(stats.cost(in: .month, of: now))),
                        ("Cette année", Fmt.eurosShort(stats.cost(in: .year, of: now))),
                        ("Prix moyen / L", stats.averagePrice.map(Fmt.pricePerLiter) ?? "–"),
                    ])
                }
            }

            Section {
                NavigationLink { StationsScreen() } label: {
                    Label {
                        Text("Prix à la pompe")
                        Text("Les stations les moins chères autour de toi")
                    } icon: { Image(systemName: "mappin.and.ellipse").foregroundStyle(Theme.ink) }
                }
                .accessibilityIdentifier("stations")
            }
            .listRowBackground(Theme.card)

            if !fills.isEmpty {
                Section {
                    VStack(alignment: .leading, spacing: 16) {
                        Picker("Courbe", selection: $metric) {
                            ForEach(Metric.allCases) { Text($0.rawValue).tag($0) }
                        }
                        .pickerStyle(.segmented)
                        chart(stats, now: now)
                    }
                    .padding(.vertical, 6)
                }
                .listRowBackground(Theme.card)
            }

            if fills.isEmpty {
                Section { EmptyRow(symbol: "fuelpump", title: "Aucun plein", message: "Ajoute ton premier plein, ou scanne directement le ticket.") }
            }
            ForEach(grouped(fills, by: .month, date: \.date), id: \.start) { month in
                Section {
                    ForEach(month.items) { f in
                        EntryRow(symbol: f.fullTank ? "fuelpump.fill" : "fuelpump", title: f.station.nilIfEmpty ?? "Plein",
                                 subtitle: [Fmt.dayMonth(f.date), Fmt.liters(f.liters), f.fuelType].joined(separator: " · "),
                                 value: Fmt.euros(f.totalCost), detail: Fmt.pricePerLiter(f.pricePerLiter) + "/L")
                            .entryActions { request = .edit(f) } delete: { context.delete(f) }
                    }
                } header: {
                    HStack {
                        Text(Fmt.monthYear(month.start))
                        Spacer()
                        Text(Fmt.euros(month.items.reduce(0) { $0 + $1.totalCost })).monospacedDigit()
                    }
                }
            }
        }
        .sheet(item: $request) { FillEditor($0) }
    }

    @ViewBuilder private func chart(_ stats: FuelStats, now: Date) -> some View {
        switch metric {
        case .price:
            TrendChart(points: stats.prices, format: Fmt.pricePerLiter)
        case .cost:
            PeriodChart("Dépenses", format: Fmt.euros) { Buckets.sum(stats.entries.map { ($0.date, $0.totalCost) }, by: $0, now: now) }
        case .consumption:
            if stats.consumption.isEmpty {
                ContentUnavailableView("Pas encore de mesure", systemImage: "gauge.with.dots.needle.33percent",
                                       description: Text("Il faut deux pleins complets avec le compteur noté."))
            } else {
                TrendChart(points: stats.consumption) { Fmt.number($0, 1) + " L" }
            }
        }
    }
}
