import Foundation

/// Litres × prix au litre = montant. On remplit deux champs, le troisième se calcule :
/// c'est toujours celui touché le moins récemment qui est recalculé.
struct FuelAmounts: Equatable {
    enum Field { case liters, price, total }

    private(set) var liters = ""
    private(set) var price = ""
    private(set) var total = ""
    private(set) var computed: Field?
    private var order: [Field] = [.price, .liters, .total]

    init() {}

    init(liters: Double?, price: Double?, total: Double?) {
        var l = liters, p = price, t = total
        if t == nil, let l, let p { t = l * p }
        if p == nil, let l, let t, l > 0 { p = t / l }
        if l == nil, let p, let t, p > 0 { l = t / p }
        self.liters = Fmt.input(l, 2)
        self.price = Fmt.input(p, 3)
        self.total = Fmt.input(t, 2)
    }

    mutating func set(_ field: Field, _ text: String) {
        guard text != self[field] else { return }
        write(field, text)
        order = [field] + order.filter { $0 != field }
        let target = order[2]
        guard let value = value(for: target) else {
            if computed == field { computed = nil }
            return
        }
        write(target, Fmt.input(value, target == .price ? 3 : 2))
        computed = target
    }

    subscript(field: Field) -> String {
        switch field {
        case .liters: liters
        case .price: price
        case .total: total
        }
    }

    /// Les trois valeurs, si elles sont exploitables.
    var values: (liters: Double, price: Double, total: Double)? {
        let l = positive(liters) ?? value(for: .liters)
        let p = positive(price) ?? value(for: .price)
        let t = positive(total) ?? value(for: .total)
        guard let l, let p, let t else { return nil }
        return (l, p, t)
    }

    private func value(for field: Field) -> Double? {
        let l = positive(liters), p = positive(price), t = positive(total)
        switch field {
        case .liters: if let p, let t { return t / p }
        case .price: if let l, let t { return t / l }
        case .total: if let l, let p { return l * p }
        }
        return nil
    }

    private func positive(_ s: String) -> Double? {
        guard let v = Fmt.parse(s), v > 0 else { return nil }
        return v
    }

    private mutating func write(_ field: Field, _ text: String) {
        switch field {
        case .liters: liters = text
        case .price: price = text
        case .total: total = text
        }
    }
}
