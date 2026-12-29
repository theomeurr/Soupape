import CoreLocation
import MapKit
import SwiftUI

struct StationsScreen: View {
    enum Order: String, CaseIterable, Identifiable {
        case price = "Prix", distance = "Distance"
        var id: Self { self }
    }

    @AppStorage(SettingsKey.stationFuel) private var fuel = FuelKind.e10
    @State private var radius = 10
    @State private var order = Order.price
    @State private var stations: [FuelStation] = []
    @State private var location: CLLocation?
    @State private var isLoading = true
    @State private var error: String?
    @State private var camera = MapCameraPosition.automatic
    @State private var selected: FuelStation?
    @State private var request: FillRequest?

    private var ranked: [FuelStation] {
        let list = stations.filter { $0.quotes[fuel] != nil }
        switch order {
        case .price: return list.sorted { ($0.quotes[fuel]!.price, $0.distance) < ($1.quotes[fuel]!.price, $1.distance) }
        case .distance: return list.sorted { $0.distance < $1.distance }
        }
    }

    var body: some View {
        let ranked = ranked
        let best = ranked.compactMap { $0.quotes[fuel]?.price }.min()
        List {
            Section {
                Map(position: $camera) {
                    UserAnnotation()
                    ForEach(ranked) { s in
                        Annotation(s.name, coordinate: s.coordinate) {
                            let price = s.quotes[fuel]!.price
                            Button { selected = s } label: {
                                Text(Fmt.number(price, 3))
                                    .font(.caption.weight(.semibold).monospacedDigit())
                                    .padding(.horizontal, 9).padding(.vertical, 5)
                                    .foregroundStyle(.white)
                                    .background(price == best ? Theme.needle : Color(hex: 0x201D19), in: .capsule)
                            }
                        }
                        .annotationTitles(.hidden)
                    }
                }
                .frame(height: 280)
                .overlay { if isLoading { ProgressView().controlSize(.large).padding(18).glassEffect(in: .circle) } }
            }
            .listRowInsets(EdgeInsets())

            if let error {
                Section {
                    ContentUnavailableView { Label("Stations indisponibles", systemImage: "location.slash") } description: { Text(error) } actions: {
                        Button("Réessayer") { Task { await load() } }.buttonStyle(.glassProminent)
                    }
                }
                .listRowBackground(Theme.card)
            } else {
                Section {
                    Picker("Trier par", selection: $order) { ForEach(Order.allCases) { Text($0.rawValue).tag($0) } }
                        .pickerStyle(.segmented)
                        .listRowSeparator(.hidden)
                    if ranked.isEmpty, !isLoading {
                        Text("Aucune station ne vend ce carburant dans un rayon de \(radius) km.").foregroundStyle(.secondary)
                    }
                    ForEach(ranked) { s in
                        Button { selected = s } label: { row(s, isBest: s.quotes[fuel]!.price == best) }.buttonStyle(.plain)
                    }
                } footer: {
                    Text("Prix officiels publiés par les stations sur prix-carburants.gouv.fr.")
                }
                .listRowBackground(Theme.card)
            }
        }
        .listSectionSpacing(18)
        .scrollContentBackground(.hidden)
        .background(Theme.canvas)
        .navigationTitle("Prix à la pompe")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Picker("Carburant", selection: $fuel) { ForEach(StationService.fuels) { Text($0.rawValue).tag($0) } }
                    Picker("Rayon", selection: $radius) { ForEach([5, 10, 20, 30], id: \.self) { Text("\($0) km").tag($0) } }.pickerStyle(.menu)
                } label: { Text(fuel.rawValue).fontWeight(.semibold) }
            }
        }
        .task(id: radius) { await load() }
        .refreshable { await load() }
        .confirmationDialog(selected?.name ?? "", isPresented: Binding(get: { selected != nil }, set: { if !$0 { selected = nil } }), titleVisibility: .visible,
                            presenting: selected) { s in
            Button("Itinéraire") {
                let item = MKMapItem(location: CLLocation(latitude: s.coordinate.latitude, longitude: s.coordinate.longitude), address: nil)
                item.name = s.name
                item.openInMaps(launchOptions: [MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeDriving])
            }
            Button("Noter un plein ici") {
                let known = Station.brands.first { s.name.localizedCaseInsensitiveContains($0) }
                request = .new(station: known ?? s.name, fuel: fuel, price: s.quotes[fuel]?.price)
            }
        } message: { Text("\($0.address), \($0.city)") }
        .sheet(item: $request) { FillEditor($0) }
    }

    private func row(_ s: FuelStation, isBest: Bool) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(s.name).font(.body.weight(.medium)).lineLimit(1)
                Text([Fmt.number(s.distance / 1000, 1) + " km", s.city, updated(s)].compactMap { $0 }.joined(separator: " · "))
                    .font(.footnote).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 2) {
                Text(Fmt.pricePerLiter(s.quotes[fuel]!.price)).font(.figure(.body)).foregroundStyle(isBest ? Theme.needle : Theme.ink)
                if isBest { Text("Le moins cher").font(.caption2.weight(.semibold)).foregroundStyle(Theme.needle) }
            }
            .layoutPriority(1)
        }
        .foregroundStyle(Theme.ink)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }

    private func updated(_ s: FuelStation) -> String? {
        guard let d = s.quotes[fuel]?.updated else { return nil }
        return Calendar.current.isDateInToday(d) ? "aujourd'hui" : "le " + Fmt.dayMonth(d)
    }

    private func load() async {
        isLoading = true
        defer { isLoading = false }
        let radius = radius
        do {
            let here = if let location { location } else { try await LocationFinder.current() }
            location = here
            stations = try await StationService.nearby(here, radiusKm: radius)
            error = nil
            withAnimation { camera = .region(MKCoordinateRegion(center: here.coordinate, latitudinalMeters: Double(radius) * 1100, longitudinalMeters: Double(radius) * 1100)) }
            // Les prix d'abord ; les enseignes complètent la liste quand Plans répond.
            isLoading = false
            let named = await StationService.addingBrands(to: stations, around: here.coordinate, radiusKm: radius)
            if !Task.isCancelled { stations = named }
        } catch is CancellationError {
        } catch let e as URLError where e.code == .cancelled {
        } catch {
            self.error = error.localizedDescription
        }
    }
}
