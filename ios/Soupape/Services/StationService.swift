import CoreLocation
import MapKit

/// Prix officiels en direct (data.economie.gouv.fr, flux instantané).
struct FuelStation: Identifiable, Equatable {
    struct Quote: Equatable { var price: Double; var updated: Date? }

    var id: Int
    var brand: String?
    var address: String
    var city: String
    var coordinate: CLLocationCoordinate2D
    var distance: CLLocationDistance
    var quotes: [FuelKind: Quote]

    var name: String { brand ?? address }

    static func == (a: Self, b: Self) -> Bool { a.id == b.id && a.brand == b.brand && a.quotes == b.quotes }
}

enum StationService {
    static let fuels: [FuelKind] = [.e10, .sp95, .sp98, .diesel, .e85, .lpg]

    private static let fields: [(kind: FuelKind, key: String)] = [
        (.e10, "e10"), (.sp95, "sp95"), (.sp98, "sp98"), (.diesel, "gazole"), (.e85, "e85"), (.lpg, "gplc"),
    ]

    enum Failure: LocalizedError {
        case server(Int)
        var errorDescription: String? {
            switch self {
            case .server(let code): "Le service des prix ne répond pas (erreur \(code)). Réessaie dans un instant."
            }
        }
    }

    static func nearby(_ location: CLLocation, radiusKm: Int) async throws -> [FuelStation] {
        let point = String(format: "geom'POINT(%.5f %.5f)'", locale: Locale(identifier: "en_US_POSIX"),
                           location.coordinate.longitude, location.coordinate.latitude)
        var url = URLComponents(string: "https://data.economie.gouv.fr/api/explore/v2.1/catalog/datasets/prix-des-carburants-en-france-flux-instantane-v2/records")!
        url.queryItems = [
            URLQueryItem(name: "select", value: "id,adresse,ville,geom," + fields.map { "\($0.key)_prix,\($0.key)_maj" }.joined(separator: ",")),
            URLQueryItem(name: "where", value: "within_distance(geom, \(point), \(radiusKm)km)"),
            URLQueryItem(name: "order_by", value: "distance(geom, \(point))"),
            URLQueryItem(name: "limit", value: "100"),
        ]
        let (data, response) = try await URLSession.shared.data(for: URLRequest(url: url.url!, timeoutInterval: 20))
        if let code = (response as? HTTPURLResponse)?.statusCode, code != 200 { throw Failure.server(code) }
        return parse(data, from: location)
    }

    static func parse(_ data: Data, from location: CLLocation) -> [FuelStation] {
        let results = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["results"] as? [[String: Any]] ?? []
        return results.compactMap { r in
            guard let id = r["id"] as? Int, let geom = r["geom"] as? [String: Any],
                  let lat = geom["lat"] as? Double, let lon = geom["lon"] as? Double else { return nil }
            var quotes: [FuelKind: FuelStation.Quote] = [:]
            for f in fields {
                guard let price = r[f.key + "_prix"] as? Double, price > 0 else { continue }
                quotes[f.kind] = .init(price: price, updated: (r[f.key + "_maj"] as? String).flatMap { try? Date($0, strategy: .iso8601) })
            }
            guard !quotes.isEmpty else { return nil }
            let place = CLLocation(latitude: lat, longitude: lon)
            return FuelStation(id: id, address: (r["adresse"] as? String ?? "Station").capitalized(with: Fmt.locale),
                               city: (r["ville"] as? String ?? "").capitalized(with: Fmt.locale), coordinate: place.coordinate,
                               distance: place.distance(from: location), quotes: quotes)
        }
    }

    /// Les données officielles ne donnent pas l'enseigne : on la retrouve dans Plans, par proximité.
    static func addingBrands(to stations: [FuelStation], around center: CLLocationCoordinate2D, radiusKm: Int) async -> [FuelStation] {
        let request = MKLocalPointsOfInterestRequest(center: center, radius: Double(radiusKm) * 1000)
        request.pointOfInterestFilter = MKPointOfInterestFilter(including: [.gasStation])
        guard let items = try? await MKLocalSearch(request: request).start().mapItems else { return stations }
        return stations.map { s in
            let place = CLLocation(latitude: s.coordinate.latitude, longitude: s.coordinate.longitude)
            var s = s
            s.brand = items.map { ($0.name, $0.location.distance(from: place)) }.filter { $0.1 < 150 }.min { $0.1 < $1.1 }?.0
            return s
        }
    }
}

enum LocationFinder {
    enum Failure: LocalizedError {
        case denied, unavailable
        var errorDescription: String? {
            switch self {
            case .denied: "Soupape n'a pas accès à ta position. Autorise-la dans Réglages › Soupape › Position."
            case .unavailable: "Position introuvable pour le moment."
            }
        }
    }

    static func current() async throws -> CLLocation {
        let session = CLServiceSession(authorization: .whenInUse)
        defer { session.invalidate() }
        return try await withThrowingTaskGroup(of: CLLocation.self) { group in
            group.addTask {
                for try await update in CLLocationUpdate.liveUpdates() {
                    if update.authorizationDenied || update.authorizationDeniedGlobally { throw Failure.denied }
                    if let location = update.location { return location }
                }
                throw Failure.unavailable
            }
            group.addTask {
                try await Task.sleep(for: .seconds(30))
                throw Failure.unavailable
            }
            defer { group.cancelAll() }
            return try await group.next()!
        }
    }
}
