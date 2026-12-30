import Foundation

struct Receipt: Equatable {
    var liters: Double?
    var pricePerLiter: Double?
    var total: Double?
    var date: Date?
    /// `date` contient aussi l'heure du ticket.
    var hasTime = false
    var station: String?
    var fuelType: String?
    /// Litres × prix = montant avec trois nombres réellement lus : une erreur de lecture est très improbable.
    var isVerified = false

    /// Ce qui a été lu, pour l'annoncer à l'utilisateur.
    var found: [String] { fields.filter(\.isRead).map(\.name) }
    var missing: [String] { fields.filter { !$0.isRead }.map(\.name) }
    var isComplete: Bool { isVerified && hasTime && station != nil && fuelType != nil }

    private var fields: [(name: String, isRead: Bool)] {
        [("litres", liters != nil), ("prix au litre", pricePerLiter != nil), ("montant", total != nil), ("date", date != nil),
         ("heure", hasTime), ("station", station != nil), ("carburant", fuelType != nil)]
    }
}

/// Morceau de texte reconnu ; `y` croît vers le bas, coordonnées normalisées.
struct TextFragment {
    var text: String
    var x: Double
    var y: Double
    var height: Double
}

/// Une lecture du ticket. Le même ticket est lu plusieurs fois (image nettoyée, seconds choix de l'OCR) :
/// les lectures votent, et le calcul litres × prix = montant départage.
struct ReceiptReading {
    var rows: [String]
    var weight = 1.0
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
        parse([ReceiptReading(rows: rows)], now: now, calendar: calendar)
    }

    static func parse(_ readings: [ReceiptReading], now: Date = .now, calendar: Calendar = .current) -> Receipt {
        var r = Receipt()
        r.station = vote(readings) { station(in: $0) }
        r.fuelType = vote(readings) { fuelType(in: $0.joined(separator: "\n")) }
        // Un ticket est presque toujours récent : une année mal lue (2020 pour 2026) pèse moins.
        let lastYear = calendar.date(byAdding: .year, value: -1, to: now) ?? now
        if let day = vote(readings, factor: { $0 < lastYear ? 0.3 : 1 }, { date(in: $0.joined(separator: "\n"), now: now, calendar: calendar) }) {
            r.date = day
            if let minutes = vote(readings, { time(in: $0) }),
               let full = calendar.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: day), full <= now {
                r.date = full
                r.hasTime = true
            }
        }

        let candidates = Candidates(readings)
        if let s = candidates.solution {
            (r.liters, r.pricePerLiter, r.total, r.isVerified) = (s.liters, s.price, s.total, true)
            return r
        }
        r.pricePerLiter = candidates.best(.price)
        r.liters = candidates.best(.liters)
        r.total = candidates.best(.total)
        // Trois valeurs qui se contredisent : on garde les deux plus sûres et on laisse le calcul faire le reste.
        if let l = r.liters, let p = r.pricePerLiter, let t = r.total, !agrees(l, p, t) { r.pricePerLiter = nil }
        if r.pricePerLiter == nil, let l = r.liters, let t = r.total, !(0.4...2.7 ~= t / l) { r.total = nil }
        switch (r.liters, r.pricePerLiter, r.total) {
        case let (l?, p?, nil): r.total = l * p
        case let (l?, nil, t?): r.pricePerLiter = t / l
        case let (nil, p?, t?) where p > 0: r.liters = t / p
        default: break
        }
        return r
    }

    /// Écart possible entre le montant imprimé et le produit de deux valeurs arrondies.
    private static func agrees(_ l: Double, _ p: Double, _ t: Double) -> Bool {
        abs(l * p - t) <= 0.006 + 0.005 * p + 0.0005 * l
    }

    // MARK: Nombres

    private enum Role { case liters, price, total }

    private struct Candidates {
        /// Poids de chaque valeur par rôle ; clé en millièmes pour comparer sans erreur d'arrondi.
        private var scores: [Role: [Int: Double]] = [:]
        private var labelled: [Role: [Int: Double]] = [:]
        /// Valeurs obtenues en rétablissant une virgule absente : admises seulement si le calcul les confirme.
        private var repaired: Set<Int> = []
        private var printed: Set<Int> = []

        init(_ readings: [ReceiptReading]) {
            for reading in readings {
                var previous = ""
                for raw in reading.rows {
                    let row = ReceiptParser.cleanNumbers(raw)
                    // Le libellé est parfois seul sur la ligne du dessus.
                    let label = ReceiptParser.matches(#"[a-z]{3}"#, in: row).isEmpty ? previous + " " + row : row
                    previous = row
                    read(row, label: label, weight: reading.weight)
                }
            }
        }

        private mutating func read(_ row: String, label: String, weight: Double) {
            func has(_ p: String, _ s: String) -> Bool { !ReceiptParser.matches(p, in: s).isEmpty }
            let isNoise = has(#"autoris|pr[ée]-?auto|tva|t\.v\.a|\bh\.?t\.?\b|remise|rendu|solde|points?|capital|siret|t[ée]l"#, label)
            let isPrice = has(#"(?:€|eur|e)\s?/\s?l|/\s?l(?:itre)?\b|prix|\bp\.?u\b|unitaire"#, label)
            let isTotal = !isNoise && has(#"montant|total|ttc|payer|pay[ée]|d[ée]bit|r[ée]el|€|\beur"#, label)
            let isVolume = !isPrice && has(#"volume|quantit|\bqt[ée]|litres?|\bvol\b|\d\s?l\b"#, label)

            for m in ReceiptParser.matches(#"(?<![\d.,<•#])(\d{1,3})\s?[.,]\s?(\d{2,3})(?![\d])(?!\s?%)\s*(litres?\b|l\b|€\s?/\s?l|eur\s?/\s?l|€|eur)?"#, in: row) {
                guard let v = Double("\(m[1]).\(m[2])") else { continue }
                let unit = m[3].lowercased()
                let threeDecimals = m[2].count == 3
                if 0.4...3.5 ~= v, threeDecimals || isPrice {
                    add(.price, v, weight * (threeDecimals ? 1 : 0.6), isLabelled: isPrice || threeDecimals)
                }
                if 1...150 ~= v, !(threeDecimals && v < 4) {
                    add(.liters, v, weight * (isNoise ? 0.3 : 1), isLabelled: unit.hasPrefix("l") || (isVolume && !unit.hasPrefix("€") && !unit.hasPrefix("eur")))
                }
                if 1...400 ~= v, !threeDecimals {
                    add(.total, v, weight * (isNoise ? 0.3 : 1), isLabelled: isTotal && !(isPrice && v <= 3.5) && !unit.hasPrefix("l") && !unit.contains("/"))
                }
            }
            for m in ReceiptParser.matches(#"(?<![\d.,])(\d{1,3}) ?(\d{2})(?![\d.,])"#, in: row) {
                guard let v = Double("\(m[1]).\(m[2])") else { continue }
                if 2...150 ~= v { addRepaired(.liters, v, weight) }
                if 2...400 ~= v { addRepaired(.total, v, weight) }
            }
            for m in ReceiptParser.matches(#"(?<![\d.,])([0-3]) ?(\d{3})(?![\d.,])"#, in: row) {
                if let v = Double("\(m[1]).\(m[2])"), 0.4...3.5 ~= v { addRepaired(.price, v, weight) }
            }
        }

        private func key(_ v: Double) -> Int { Int((v * 1000).rounded()) }

        private mutating func add(_ role: Role, _ v: Double, _ weight: Double, isLabelled: Bool) {
            scores[role, default: [:]][key(v), default: 0] += weight
            printed.insert(key(v))
            if isLabelled { labelled[role, default: [:]][key(v), default: 0] += weight }
        }

        private mutating func addRepaired(_ role: Role, _ v: Double, _ weight: Double) {
            scores[role, default: [:]][key(v), default: 0] += weight * 0.2
            repaired.insert(key(v))
        }

        /// Le plus fiable : trois nombres du ticket qui vérifient litres × prix = montant.
        var solution: (liters: Double, price: Double, total: Double)? {
            var best: (score: Double, l: Int, p: Int, t: Int)?
            for (p, ps) in scores[.price] ?? [:] {
                for (l, ls) in scores[.liters] ?? [:] {
                    for (t, ts) in scores[.total] ?? [:] {
                        guard agrees(Double(l) / 1000, Double(p) / 1000, Double(t) / 1000) else { continue }
                        // Une seule virgule rétablie à la fois : au-delà, la coïncidence devient possible.
                        guard [l, p, t].filter({ repaired.contains($0) && !printed.contains($0) }).count <= 1 else { continue }
                        let labels = (labelled[.price]?[p] ?? 0) + (labelled[.liters]?[l] ?? 0) + (labelled[.total]?[t] ?? 0)
                        let score = ps + ls + ts + 2 * labels
                        if best == nil || score > best!.score || (score == best!.score && (l, p, t) < (best!.l, best!.p, best!.t)) { best = (score, l, p, t) }
                    }
                }
            }
            return best.map { (Double($0.l) / 1000, Double($0.p) / 1000, Double($0.t) / 1000) }
        }

        /// Sans recoupement, on n'accepte qu'une valeur désignée par son libellé ou son unité.
        func best(_ role: Role) -> Double? {
            labelled[role]?.max { ($0.value, $0.key) < ($1.value, $1.key) }.map { Double($0.key) / 1000 }
        }
    }

    /// Retire dates et heures, qui ressemblent à des nombres décimaux, et corrige les lettres lues à la place de chiffres.
    fileprivate static func cleanNumbers(_ row: String) -> String {
        var s = replace(datePattern, in: row)
        s = replace(#"\b\d{1,2}\s?[:hH]\s?\d{2}(?:\s?:\s?\d{2})?\b"#, in: s)
        s = s.replacingOccurrences(of: #"(?<=\d)\s?[·;'’‚]\s?(?=\d)|(?<=\b[0-3])/(?=\d{3}\b)"#, with: ",", options: .regularExpression)
        return s.split(separator: " ").map { token -> String in
            let t = String(token)
            guard t.filter(\.isNumber).count >= 2, t.contains(where: { ".,".contains($0) }),
                  t.range(of: #"^[\dOoQDIl|SsBZz.,]+$"#, options: .regularExpression) != nil else { return t }
            // « 42,50l » : le L final est une unité, pas un 1.
            let unit = t.range(of: #"[.,]\d{2}[lL]$"#, options: .regularExpression) != nil
            let body = unit ? String(t.dropLast()) : t
            return String(body.map { digitLookalikes[$0] ?? $0 }) + (unit ? " L" : "")
        }.joined(separator: " ")
    }

    private static let digitLookalikes: [Character: Character] = [
        "O": "0", "o": "0", "Q": "0", "D": "0", "I": "1", "l": "1", "|": "1", "S": "5", "s": "5", "B": "8", "Z": "2", "z": "2",
    ]

    // MARK: Date et heure

    private static let datePattern = #"\b\d{1,2}\s?[/.\-]\s?\d{1,2}\s?[/.\-]\s?(?:\d{4}|\d{2})\b|\b20\d{2}-\d{2}-\d{2}\b"#
    private static let months = ["jan", "f[ée]v", "mar", "avr", "mai", "juin", "juil", "ao[uû]", "sep", "oct", "nov", "d[ée]c"]

    private static func date(in text: String, now: Date, calendar: Calendar) -> Date? {
        func valid(_ y: Int, _ mo: Int, _ d: Int) -> Date? {
            let year = y < 100 ? y + 2000 : y
            guard (1...12).contains(mo), (1...31).contains(d), year >= 2000,
                  let date = calendar.date(from: DateComponents(year: year, month: mo, day: d)),
                  calendar.component(.month, from: date) == mo, date <= now else { return nil }
            return date
        }
        for m in matches(#"\b(\d{1,2})\s?[/.\-]\s?(\d{1,2})\s?[/.\-]\s?(\d{4}|\d{2})\b"#, in: text) {
            if let d = Int(m[1]), let mo = Int(m[2]), let y = Int(m[3]), let date = valid(y, mo, d) { return date }
        }
        for m in matches(#"\b(20\d{2})-(\d{2})-(\d{2})\b"#, in: text) {
            if let y = Int(m[1]), let mo = Int(m[2]), let d = Int(m[3]), let date = valid(y, mo, d) { return date }
        }
        for (i, name) in months.enumerated() {
            for m in matches(#"\b(\d{1,2})\s?"# + name + #"[a-zûé]*\.?\s?(20\d{2}|\d{2})\b"#, in: text) {
                if let d = Int(m[1]), let y = Int(m[2]), let date = valid(y, i + 1, d) { return date }
            }
        }
        return nil
    }

    /// Minutes depuis minuit. L'heure imprimée sur la ligne de la date passe avant les autres (horaires d'ouverture…).
    private static func time(in rows: [String]) -> Int? {
        let dated = rows.filter { !matches(datePattern, in: $0).isEmpty }
        for row in dated + rows where matches(#"ouvert|horaire|\d\s?h?\s?-\s?\d{1,2}\s?h"#, in: replace(datePattern, in: row)).isEmpty {
            for m in matches(#"(?<![\d:])(\d{1,2})\s?[:hH]\s?(\d{2})(?!\d)"#, in: replace(datePattern, in: row)) {
                if let h = Int(m[1]), let min = Int(m[2]), h < 24, min < 60 { return h * 60 + min }
            }
        }
        return nil
    }

    // MARK: Station et carburant

    private static func station(in rows: [String]) -> String? {
        let brands: [(String, String)] = [
            (#"leclerc"#, "Leclerc"), (#"total\s?energies|total\s?access"#, "Total"), (#"intermarch|mousquetaires"#, "Intermarché"),
            (#"carrefour"#, "Carrefour"), (#"syst[eè]me\s?u|super\s?u\b|hyper\s?u\b|u\s?express|station\s?u\b"#, "Système U"),
            (#"auchan"#, "Auchan"), (#"\besso\b"#, "Esso"), (#"\bbp\b"#, "BP"), (#"\bavia\b"#, "Avia"), (#"\bshell\b"#, "Shell"),
            (#"\bcasino\b"#, "Casino"), (#"\bcora\b"#, "Cora"), (#"\bnetto\b"#, "Netto"), (#"\bcostco\b"#, "Costco"), (#"\bdyneff\b"#, "Dyneff"),
        ]
        for row in rows {
            for (pattern, name) in brands where !matches(pattern, in: row).isEmpty { return name }
        }
        // Une lettre mal lue (« LECIERC ») : seulement pour les noms longs, sans ressemblance avec un mot courant.
        let long = [("LECLERC", "Leclerc"), ("INTERMARCHE", "Intermarché"), ("CARREFOUR", "Carrefour"), ("TOTALENERGIES", "Total"), ("AUCHAN", "Auchan")]
        for word in rows.flatMap({ $0.uppercased().split { !$0.isLetter && !$0.isNumber } }) {
            let w = Array(word.folding(options: .diacriticInsensitive, locale: nil))
            if let hit = long.first(where: { $0.0.count == w.count && zip($0.0, w).filter { $0 != $1 }.count == 1 }) { return hit.1 }
        }
        // « TOTAL » seul sur sa ligne est l'enseigne ; suivi d'un montant, c'est le total du ticket.
        guard let i = rows.firstIndex(where: { $0.trimmingCharacters(in: .whitespaces).uppercased() == "TOTAL" }) else { return nil }
        let next = i + 1 < rows.count ? rows[i + 1] : ""
        return matches(#"^\D{0,4}\d{1,3}\s?[.,]\s?\d{2}\b"#, in: next).isEmpty ? "Total" : nil
    }

    private static func fuelType(in text: String) -> String? {
        let e10 = #"e\s?[1Il|]\s?[0OoQ]\b"#
        let kinds: [(String, String)] = [
            (#"\be\s?[8B][5S]\b|(?:super|bio)\s?-?[ée]thanol"#, "E85"), (#"\b\#(e10)|9[5S]\s?-?\s?\#(e10)|9[5S]\s?-\s?[EC5]\s?[1Il]\S"#, "SP95-E10"),
            (#"\bs?sp\s?-?98|(?:super|plomb|excellium|ultimate|v-?power)\s?98|\b98\b(?=\s*(?:sans|oct))"#, "SP98"),
            (#"\bs?sp\s?-?9[5S]|(?:super|plomb)\s?95"#, "SP95"),
            (#"ga[zs]\s?-?[o0][il1]?[l1]e?\b|diesel|\bb\s?7\b"#, "Diesel"), (#"\bgpl"#, "GPL"),
        ]
        return kinds.first { !matches($0.0, in: text).isEmpty }?.1
    }

    // MARK: Outils

    /// La valeur la plus souvent lue ; à égalité, la première rencontrée.
    private static func vote<T: Hashable>(_ readings: [ReceiptReading], factor: (T) -> Double = { _ in 1 }, _ read: ([String]) -> T?) -> T? {
        var scores: [T: Double] = [:], order: [T] = []
        for r in readings {
            guard let v = read(r.rows) else { continue }
            if scores[v] == nil { order.append(v) }
            scores[v, default: 0] += r.weight * factor(v)
        }
        guard let top = scores.values.max() else { return nil }
        return order.first { scores[$0] == top }
    }

    fileprivate static func matches(_ pattern: String, in text: String) -> [[String]] {
        guard let re = expression(pattern) else { return [] }
        let ns = text as NSString
        return re.matches(in: text, range: NSRange(location: 0, length: ns.length)).map { m in
            (0..<m.numberOfRanges).map { m.range(at: $0).location == NSNotFound ? "" : ns.substring(with: m.range(at: $0)) }
        }
    }

    private static let cache = NSCache<NSString, NSRegularExpression>()
    private static func expression(_ pattern: String) -> NSRegularExpression? {
        if let re = cache.object(forKey: pattern as NSString) { return re }
        guard let re = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
            assertionFailure("Motif invalide : \(pattern)")
            return nil
        }
        cache.setObject(re, forKey: pattern as NSString)
        return re
    }

    private static func replace(_ pattern: String, in text: String) -> String {
        text.replacingOccurrences(of: pattern, with: " ", options: .regularExpression)
    }
}
