import Foundation
import SwiftData

@Model final class InsurancePlan {
    var day = 1
    var prices: [PriceStep] = []
    var insurer = ""
    var formula: String?
    var skipped: [String] = []
    init() {}

    var schedule: InsuranceSchedule {
        get { InsuranceSchedule(day: day, prices: prices, insurer: insurer.nilIfEmpty, formula: formula, skipped: skipped) }
        set { day = newValue.day; prices = newValue.prices; insurer = newValue.insurer ?? ""; formula = newValue.formula; skipped = newValue.skipped }
    }
}

/// Ajoute les cotisations mensuelles échues. iOS ne garantit aucun réveil à date fixe :
/// on rattrape donc à chaque ouverture, avec la vraie date de prélèvement.
@MainActor
enum AutoInsurance {
    static func plan(_ context: ModelContext) throws -> InsurancePlan? {
        try context.fetch(FetchDescriptor<InsurancePlan>()).first
    }

    /// Un mois déjà couvert par une cotisation, saisie ou importée, n'est pas ajouté une seconde fois.
    static func catchUp(_ context: ModelContext, now: Date = .now) throws {
        guard let schedule = try plan(context)?.schedule else { return }
        let payments = try context.fetch(FetchDescriptor<InsurancePayment>())
        let ids = Set(payments.map(\.uid))
        let covered = Set(payments.flatMap { InsuranceSchedule.months(from: $0.date, count: $0.periodMonths) }).union(schedule.skipped)
        for due in schedule.dues(through: now) where !ids.contains(due.id) && !covered.contains(due.month) {
            let p = InsurancePayment()
            p.uid = due.id
            p.date = due.date
            p.amount = due.amount
            p.insurer = schedule.insurer ?? ""
            p.formula = schedule.formula
            context.insert(p)
        }
        try context.save()
    }

    /// Enregistre les réglages et met à jour les cotisations automatiques, sauf celles corrigées à la main.
    static func save(_ new: InsuranceSchedule, in context: ModelContext, now: Date = .now) throws {
        let plan = try plan(context)
        if let old = plan?.schedule {
            let updated = Dictionary(uniqueKeysWithValues: new.dues(through: now).map { ($0.id, $0) })
            for (due, p) in try untouched(old, in: context, now: now) {
                guard let u = updated[due.id] else { context.delete(p); continue }
                p.date = u.date
                p.amount = u.amount
                p.insurer = new.insurer ?? ""
                p.formula = new.formula
            }
        }
        let target = plan ?? InsurancePlan()
        target.schedule = new
        if plan == nil { context.insert(target) }
        try catchUp(context, now: now)
    }

    /// Arrête l'ajout automatique ; les cotisations déjà notées restent.
    static func stop(_ context: ModelContext) throws {
        try context.fetch(FetchDescriptor<InsurancePlan>()).forEach(context.delete)
        try context.save()
    }

    static func delete(_ payment: InsurancePayment, in context: ModelContext) {
        if payment.uid.hasPrefix(InsuranceSchedule.idPrefix), let plan = try? plan(context) {
            plan.skipped.append(String(payment.uid.dropFirst(InsuranceSchedule.idPrefix.count)))
        }
        context.delete(payment)
    }

    /// Après un import : une cotisation importée remplace celle ajoutée automatiquement pour le même mois.
    static func dropDuplicates(_ context: ModelContext, now: Date = .now) throws {
        guard let schedule = try plan(context)?.schedule else { return }
        let others = try context.fetch(FetchDescriptor<InsurancePayment>()).filter { !$0.uid.hasPrefix(InsuranceSchedule.idPrefix) }
        let covered = Set(others.flatMap { InsuranceSchedule.months(from: $0.date, count: $0.periodMonths) })
        for (due, p) in try untouched(schedule, in: context, now: now) where covered.contains(due.month) { context.delete(p) }
    }

    private static func untouched(_ schedule: InsuranceSchedule, in context: ModelContext, now: Date) throws -> [(InsuranceSchedule.Due, InsurancePayment)] {
        let dues = Dictionary(uniqueKeysWithValues: schedule.dues(through: now).map { ($0.id, $0) })
        return try context.fetch(FetchDescriptor<InsurancePayment>()).compactMap { p in
            guard let due = dues[p.uid], p.amount == due.amount, Calendar.current.isDate(p.date, inSameDayAs: due.date), p.periodMonths == 1,
                  p.insurer == schedule.insurer ?? "", p.formula == schedule.formula,
                  p.renewalDate == nil, p.note.isEmpty, p.attachments?.isEmpty ?? true else { return nil }
            return (due, p)
        }
    }
}
