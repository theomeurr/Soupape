import Foundation

struct Receipt: Equatable {
    var liters: Double?
    var pricePerLiter: Double?
    var total: Double?
    var date: Date?
    var station: String?
    var fuelType: String?

    /// Ce qui a été lu, pour l'annoncer à l'utilisateur.
    var found: [String] {
        [liters.map { _ in "litres" }, pricePerLiter.map { _ in "prix au litre" }, total.map { _ in "montant" },
         date.map { _ in "date" }, station.map { _ in "station" }, fuelType.map { _ in "carburant" }].compactMap { $0 }
    }
}

/// Morceau de texte reconnu ; `y` croît vers le bas, coordonnées normalisées.
struct TextFragment {
    var text: String
    var x: Double
    var y: Double
    var height: Double
}

enum ReceiptParser {
    /// Recolle les morceaux d'une même ligne (libellé à gauche, valeur à droite).
    static func rows(_ fragments: [TextFragment]) -> [String] {
        var rows: [[TextFragment]] = []
        for f in fragments.sorted(by: { $0.y < $1.y }) {
            if let last = rows.last?.last, abs(last.y - f.y) < max(last.height, f.height) * 0.5 {
                rows[rows.count - 1].append(f)
            } else {
                rows.append([f])
            }
        }
        return rows.map { $0.sorted { $0.x < $1.x }.map(\.text).joined(separator: " ") }
    }

    static func parse(_ rows: [String], now: Date = .now, calendar: Calendar = .current) -> Receipt {
        var r = Receipt()
        let text = rows.joined(separator: "\n")
        r.date = date(in: text, now: now, calendar: calendar)
        r.station = station(in: rows)
        r.fuelType = fuelType(in: text)

        // Les dates (05.06.2026) ressemblent à des nombres décimaux : on les retire.
        let clean = replace(#"\b\d{1,2}[/.\-]\d{1,2}[/.\-]\d{2,4}\b"#, in: text)
        let prices = numbers(#"(?<![\d.,])(\d)\s?[.,]\s?(\d{3})(?!\d)"#, in: clean).filter { 0.4...3.5 ~= $0 }
        let amounts = numbers(#"(?<![\d.,])(\d{1,3})\s?[.,]\s?(\d{2})(?!\d)"#, in: clean).filter { 1...400 ~= $0 }

        // Le plus fiable : trois nombres du ticket qui vérifient litres × prix = montant.
        search: for p in prices {
            for l in amounts where l <= 150 {
                for t in amounts where abs(l * p - t) <= 0.02 {
                    (r.liters, r.pricePerLiter, r.total) = (l, p, t)
                    break search
                }
            }
        }
        if r.total == nil {
            r.pricePerLiter = prices.first
            r.liters = numbers(#"(\d{1,3})\s?[.,]\s?(\d{2})\s*(?:L|litres?)\b"#, in: clean).first
                ?? numbers(#"(?:volume|quantit[ée]|qt[ée]|litres?)\D{0,12}(\d{1,3})\s?[.,]\s?(\d{2})(?!\d)"#, in: clean).first
            r.total = numbers(#"(?:montant|total|ttc|payer|eur|€)\D{0,12}(\d{1,3})\s?[.,]\s?(\d{2})(?!\d)"#, in: clean).max()
                ?? numbers(#"(\d{1,3})\s?[.,]\s?(\d{2})\s*(?:€|eur)"#, in: clean).max()
            // Un seul manque : on le déduit des deux autres.
            switch (r.liters, r.pricePerLiter, r.total) {
            case let (l?, p?, nil): r.total = l * p
            case let (l?, nil, t?) where l > 0: r.pricePerLiter = t / l
            case let (nil, p?, t?) where p > 0: r.liters = t / p
            default: break
            }
        }
        return r
    }

    private static func date(in text: String, now: Date, calendar: Calendar) -> Date? {
        for m in matches(#"\b(\d{1,2})[/.\-](\d{1,2})[/.\-](\d{4}|\d{2})\b"#, in: text) {
            guard let d = Int(m[1]), let mo = Int(m[2]), var y = Int(m[3]) else { continue }
            if y < 100 { y += 2000 }
            let c = DateComponents(year: y, month: mo, day: d)
            guard (1...12).contains(mo), (1...31).contains(d), y >= 2000,
                  let date = calendar.date(from: c), date <= now else { continue }
            return date
        }
        return nil
    }

    private static func station(in rows: [String]) -> String? {
        let brands: [(String, String)] = [
            (#"leclerc"#, "Leclerc"), (#"total\s?energies|total\s?access"#, "Total"), (#"intermarch|station\s?u\s?mousq"#, "Intermarché"),
            (#"carrefour"#, "Carrefour"), (#"syst[eè]me\s?u|super\s?u\b|hyper\s?u\b|u\s?express"#, "Système U"),
            (#"auchan"#, "Auchan"), (#"\besso\b"#, "Esso"), (#"\bbp\b"#, "BP"), (#"\bavia\b"#, "Avia"), (#"\bshell\b"#, "Shell"),
        ]
        for row in rows {
            for (pattern, name) in brands where !matches(pattern, in: row).isEmpty { return name }
        }
        // « TOTAL » seul sur sa ligne est l'enseigne ; suivi d'un montant, c'est le total du ticket.
        return rows.contains { $0.trimmingCharacters(in: .whitespaces).uppercased() == "TOTAL" } ? "Total" : nil
    }

    private static func fuelType(in text: String) -> String? {
        let kinds: [(String, String)] = [
            (#"\be\s?85\b|[ée]thanol"#, "E85"), (#"\be\s?10\b|95\s?-?\s?e\s?10"#, "SP95-E10"),
            (#"\bsp\s?98|(?:super|plomb)\s?98"#, "SP98"), (#"\bsp\s?95|(?:super|plomb)\s?95"#, "SP95"),
            (#"gaz?[o0]le|gas-?oil|diesel|\bb\s?7\b"#, "Diesel"), (#"\bgpl"#, "GPL"),
        ]
        return kinds.first { !matches($0.0, in: text).isEmpty }?.1
    }

    private static func numbers(_ pattern: String, in text: String) -> [Double] {
        matches(pattern, in: text).compactMap { Double("\($0[1]).\($0[2])") }
    }

    private static func matches(_ pattern: String, in text: String) -> [[String]] {
        let re = try! NSRegularExpression(pattern: pattern, options: [.caseInsensitive])
        let ns = text as NSString
        return re.matches(in: text, range: NSRange(location: 0, length: ns.length)).map { m in
            (0..<m.numberOfRanges).map { m.range(at: $0).location == NSNotFound ? "" : ns.substring(with: m.range(at: $0)) }
        }
    }

    private static func replace(_ pattern: String, in text: String) -> String {
        text.replacingOccurrences(of: pattern, with: " ", options: .regularExpression)
    }
}
