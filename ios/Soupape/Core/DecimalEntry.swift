import Foundation

/// Virgule posée toute seule pendant la frappe.
enum DecimalEntry {
    /// Deux décimales, remplies par la droite : 4250 donne 42,50.
    case hundredths
    /// Prix au litre, un chiffre avant la virgule : 1850 donne 1,850.
    case pricePerLiter

    /// `old` : texte affiché avant la frappe ; `new` : texte brut après.
    func format(old: String, new raw: String) -> String {
        let new = raw.replacingOccurrences(of: ".", with: ",")
        let digits = new.filter(\.isWholeNumber)
        switch self {
        case .pricePerLiter:
            // Effacer la virgule efface aussi le chiffre qui la précède.
            if old.hasSuffix(","), new == String(old.dropLast()) { return String(digits.dropLast()) }
            guard let first = digits.first else { return "" }
            return "\(first)," + digits.dropFirst().prefix(3)

        case .hundredths:
            guard !new.isEmpty else { return "" }
            let commas = new.filter { $0 == "," }.count, oldCommas = old.filter { $0 == "," }.count
            let isAutomatic = old.isEmpty || (oldCommas == 1 && old.split(separator: ",", omittingEmptySubsequences: false).last?.count == 2)
            // Collage d'un nombre déjà écrit avec sa virgule.
            if commas == 1, new.count - old.count > 1 { return limited(new) }
            if commas > oldCommas {
                // Virgule tapée à la main : les chiffres déjà saisis deviennent la partie entière.
                guard isAutomatic else { return oldCommas > 0 ? old : limited(new) }
                return whole(old.filter(\.isWholeNumber)) + ","
            }
            // Tout sélectionner puis taper un chiffre : on repart de zéro.
            let restarts = new.count == 1 && old.count > 1 && !(old.count == 2 && old.hasPrefix(new))
            guard isAutomatic || restarts else { return limited(new) }
            let significant = String(digits.drop { $0 == "0" }.prefix(7))
            if significant.isEmpty { return new.count > old.count ? "0,00" : "" }
            let padded = String(repeating: "0", count: max(0, 3 - significant.count)) + significant
            return "\(padded.dropLast(2)),\(padded.suffix(2))"
        }
    }

    private func whole(_ digits: String) -> String {
        let s = String(digits.drop { $0 == "0" })
        return s.isEmpty ? "0" : s
    }

    private func limited(_ s: String) -> String {
        let parts = s.split(separator: ",", maxSplits: 1, omittingEmptySubsequences: false)
        guard parts.count == 2 else { return s }
        return "\(parts[0].isEmpty ? "0" : String(parts[0])),\(parts[1].filter(\.isWholeNumber).prefix(2))"
    }
}
