import PhotosUI
import SwiftData
import SwiftUI

enum FillRequest: Identifiable {
    case new(station: String? = nil, fuel: FuelKind? = nil, price: Double? = nil)
    case scan
    case edit(FillUp)

    var id: String {
        switch self {
        case .new: "new"
        case .scan: "scan"
        case .edit(let f): f.uid
        }
    }
}

struct FillEditor: View {
    private let fill: FillUp?
    private let startsWithScan: Bool

    @Query private var fills: [FillUp]
    @Query private var readings: [OdometerReading]
    @Query private var services: [ServiceEntry]
    @Environment(\.modelContext) private var context

    @State private var amounts: FuelAmounts
    @State private var date: Date
    @State private var odometer: String
    @State private var fuel: String
    @State private var station: String
    @State private var customStation: Bool
    @State private var fullTank: Bool
    @State private var note: String

    @State private var usesCamera = false
    @State private var picksPhoto = false
    @State private var photo: PhotosPickerItem?
    @State private var isReading = false
    @State private var scanMessage: String?
    @State private var didStart = false

    init(_ request: FillRequest) {
        var existing: FillUp?
        var station = Station.brands[0], fuel = FuelKind.e10, price: Double?
        if case .edit(let f) = request { existing = f }
        if case .new(let s, let k, let p) = request {
            station = s ?? station
            fuel = k ?? fuel
            price = p
        }
        fill = existing
        if case .scan = request { startsWithScan = true } else { startsWithScan = false }
        let name = existing?.station ?? station
        _amounts = State(initialValue: FuelAmounts(liters: existing?.liters, price: existing?.pricePerLiter ?? price, total: existing?.totalCost))
        _date = State(initialValue: existing?.date ?? .now)
        _odometer = State(initialValue: Fmt.input(existing?.odometer, 0))
        _fuel = State(initialValue: existing?.fuelType ?? fuel.rawValue)
        _station = State(initialValue: name)
        _customStation = State(initialValue: !Station.brands.contains(name))
        _fullTank = State(initialValue: existing?.fullTank ?? true)
        _note = State(initialValue: existing?.note ?? "")
    }

    private var stats: FuelStats { FuelStats(fills.map(\.record)) }
    private var lastOdometer: Double? {
        MileageStats(fuel: fills.map(\.record), mileage: readings.map(\.record), maintenance: services.map(\.record)).current?.value
    }

    var body: some View {
        EditorSheet(title: fill == nil ? "Nouveau plein" : "Plein", canSave: amounts.values != nil && !isReading, save: save,
                    delete: fill.map { f in { context.delete(f) } }) {
            if fill == nil {
                Section {
                    Menu {
                        if DocumentCamera.isAvailable { Button("Prendre en photo", systemImage: "camera") { usesCamera = true } }
                        Button("Choisir une photo", systemImage: "photo.on.rectangle") { picksPhoto = true }
                    } label: {
                        HStack {
                            Label("Scanner le ticket", systemImage: "text.viewfinder").font(.body.weight(.medium))
                            Spacer()
                            if isReading { ProgressView() }
                        }
                    }
                    .disabled(isReading)
                } footer: {
                    if let scanMessage { Text(scanMessage) }
                }
            }

            Section {
                NumberField(title: "Litres", unit: "L", prompt: "42,50", isComputed: amounts.computed == .liters, entry: .hundredths, text: binding(.liters))
                NumberField(title: "Prix au litre", unit: "€/L", prompt: "1,850", isComputed: amounts.computed == .price, entry: .pricePerLiter, text: binding(.price))
                NumberField(title: "Montant", unit: "€", prompt: "78,63", isComputed: amounts.computed == .total, entry: .hundredths, text: binding(.total))
                if let last = stats.last(at: station, excluding: fill?.uid) {
                    Button {
                        amounts.set(.price, Fmt.fixed(last.pricePerLiter, 3))
                    } label: {
                        LabeledContent("Dernier prix payé ici, le \(Fmt.dayMonth(last.date))", value: Fmt.pricePerLiter(last.pricePerLiter)).font(.subheadline)
                    }
                }
            } footer: {
                Text("La virgule se place toute seule : tape 4250 pour 42,50. Remplis deux champs, le troisième se calcule.")
            }

            Section {
                Picker("Station", selection: Binding(get: { customStation ? "" : station }, set: { customStation = $0.isEmpty; station = $0 })) {
                    ForEach(Station.brands, id: \.self) { Text($0).tag($0) }
                    Text("Autre…").tag("")
                }
                if customStation { TextRow(title: "Nom", prompt: "Nom de la station", text: $station) }
                Picker("Carburant", selection: $fuel) {
                    ForEach(FuelKind.allCases) { Text($0.rawValue).tag($0.rawValue) }
                }
            }

            Section {
                NumberField(title: "Compteur", unit: "km", prompt: Fmt.input(lastOdometer, 0), keyboard: .numberPad, text: $odometer)
                Toggle("Plein complet", isOn: $fullTank)
                DatePicker("Date", selection: $date, in: ...Date.now, displayedComponents: [.date, .hourAndMinute])
            } footer: {
                Text("Le compteur et le plein complet servent à calculer ta conso.")
            }

            Section { TextRow(title: "Note", text: $note) }
        }
        .fullScreenCover(isPresented: $usesCamera) {
            DocumentCamera { pages in
                usesCamera = false
                if !pages.isEmpty { read(pages) }
            }
            .ignoresSafeArea()
        }
        .photosPicker(isPresented: $picksPhoto, selection: $photo, matching: .images)
        .onChange(of: photo) {
            guard let item = photo else { return }
            photo = nil
            Task {
                guard let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) else {
                    scanMessage = "Cette photo est illisible."
                    return
                }
                read([image])
            }
        }
        .task {
            guard startsWithScan, !didStart else { return }
            didStart = true
            try? await Task.sleep(for: .milliseconds(500)) // laisse la fiche finir de s'ouvrir
            if DocumentCamera.isAvailable { usesCamera = true } else { picksPhoto = true }
        }
    }

    private func binding(_ field: FuelAmounts.Field) -> Binding<String> {
        Binding(get: { amounts[field] }, set: { amounts.set(field, $0) })
    }

    private func read(_ images: [UIImage]) {
        isReading = true
        scanMessage = nil
        Task {
            defer { isReading = false }
            guard let r = try? await ReceiptReader.read(images), !r.found.isEmpty else {
                scanMessage = "Rien de lisible sur cette photo. Reprends-la bien à plat, ou saisis le plein à la main."
                return
            }
            if r.liters != nil || r.pricePerLiter != nil || r.total != nil {
                amounts = FuelAmounts(liters: r.liters, price: r.pricePerLiter, total: r.total)
            }
            if let d = r.date { date = d }
            if let k = r.fuelType { fuel = k }
            if let s = r.station { station = s; customStation = !Station.brands.contains(s) }
            scanMessage = Self.summary(r)
        }
    }

    private static func summary(_ r: Receipt) -> String {
        let missing = r.missing.isEmpty ? "" : " Non trouvé : \(r.missing.joined(separator: ", "))."
        if r.isVerified { return "Lu sur le ticket : \(r.found.joined(separator: ", ")). Litres × prix donne bien le montant." + missing }
        return "Lecture incertaine, vérifie les chiffres. Lu : \(r.found.joined(separator: ", "))." + missing
    }

    private func save() {
        guard let v = amounts.values else { return }
        let f = fill ?? FillUp()
        f.date = date
        f.odometer = Fmt.parse(odometer).flatMap { $0 > 0 ? $0 : nil }
        f.liters = v.liters
        f.pricePerLiter = v.price
        f.totalCost = v.total
        f.fullTank = fullTank
        f.fuelType = fuel
        f.station = station.trimmed
        f.note = note.trimmed
        if fill == nil { context.insert(f) }
    }
}
