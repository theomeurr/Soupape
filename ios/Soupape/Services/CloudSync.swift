import CloudKit
import CoreData
import Observation
import SwiftData

/// Copie automatique des données dans l'espace iCloud privé de l'utilisateur.
/// SwiftData fait les envois ; ici on choisit la base, on suit l'état et on nettoie les doublons.
@MainActor @Observable
final class CloudSync {
    static let shared = CloudSync()
    private static let containerID = "iCloud.com.theomeurr.soupape"
    private static let lastExportKey = "iCloudLastExport"

    /// Le simulateur n'a ni compte iCloud ni signature : les tests restent locaux.
    private static var isSupported: Bool {
        #if NO_ICLOUD
        false
        #elseif targetEnvironment(simulator)
        ProcessInfo.processInfo.arguments.contains("-icloud")
        #else
        true
        #endif
    }

    enum State: Equatable {
        case off, waiting, syncing, done(Date), noAccount, full, retrying
    }

    private(set) var state = State.off
    @ObservationIgnored private var observers: [NSObjectProtocol] = []

    /// Base iCloud, ou base locale (même fichier) si iCloud est refusé : l'app s'ouvre dans tous les cas.
    static func makeContainer(_ schema: Schema, inMemory: Bool) throws -> ModelContainer {
        if isSupported, !inMemory,
           let c = try? ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, cloudKitDatabase: .private(containerID))) {
            shared.start(c)
            return c
        }
        return try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: inMemory, cloudKitDatabase: .none))
    }

    private func start(_ container: ModelContainer) {
        state = (UserDefaults.standard.object(forKey: Self.lastExportKey) as? Date).map(State.done) ?? .waiting
        observers.append(NotificationCenter.default.addObserver(forName: NSPersistentCloudKitContainer.eventChangedNotification, object: nil, queue: .main) { [weak self] note in
            guard let event = note.userInfo?[NSPersistentCloudKitContainer.eventNotificationUserInfoKey] as? NSPersistentCloudKitContainer.Event else { return }
            MainActor.assumeIsolated { self?.handle(event, container) }
        })
        CloudSettings.start()
        Task { await checkAccount() }
    }

    func checkAccount() async {
        guard state != .off else { return }
        let status = try? await CKContainer(identifier: Self.containerID).accountStatus()
        if status == .noAccount || status == .restricted { state = .noAccount } else if state == .noAccount { state = .waiting }
    }

    private func handle(_ event: NSPersistentCloudKitContainer.Event, _ container: ModelContainer) {
        if let error = event.error {
            state = Self.state(for: error)
        } else if event.type == .export {
            if let end = event.endDate {
                UserDefaults.standard.set(end, forKey: Self.lastExportKey)
                state = .done(end)
            } else {
                state = .syncing
            }
        } else if event.type == .import, event.endDate != nil {
            try? Duplicates.remove(container.mainContext)
        }
    }

    private static func state(for error: Error) -> State {
        let e = error as NSError
        let partial = (e.userInfo[CKPartialErrorsByItemIDKey] as? [AnyHashable: Error])?.values.map { ($0 as NSError).code } ?? []
        let codes = e.domain == CKErrorDomain ? [e.code] + partial : []
        if codes.contains(CKError.quotaExceeded.rawValue) { return .full }
        if codes.contains(CKError.notAuthenticated.rawValue) { return .noAccount }
        return .retrying
    }
}

/// CloudKit ne connaît pas l'unicité : une réinstallation suivie d'un import peut créer deux fois le même élément.
@MainActor
enum Duplicates {
    static func remove(_ context: ModelContext) throws {
        try remove(FillUp.self, \.uid, context) { _ in 0 }
        try remove(OdometerReading.self, \.uid, context) { _ in 0 }
        try remove(Expense.self, \.uid, context) { _ in 0 }
        try remove(WorkTrip.self, \.uid, context) { _ in 0 }
        try remove(ServiceReminder.self, \.uid, context) { _ in 0 }
        try remove(ServiceEntry.self, \.uid, context) { $0.attachments?.count ?? 0 }
        try remove(VehicleDocument.self, \.uid, context) { $0.attachments?.count ?? 0 }
        try remove(InsurancePayment.self, \.uid, context) { ($0.attachments?.count ?? 0) + ($0.renewalDate == nil ? 0 : 1) + ($0.note.isEmpty ? 0 : 1) }
        if context.hasChanges { try context.save() }
    }

    /// Garde l'exemplaire le plus complet.
    private static func remove<T: PersistentModel>(_ type: T.Type, _ id: KeyPath<T, String>, _ context: ModelContext, richness: (T) -> Int) throws {
        for copies in Dictionary(grouping: try context.fetch(FetchDescriptor<T>()), by: { $0[keyPath: id] }).values where copies.count > 1 {
            copies.sorted { richness($0) > richness($1) }.dropFirst().forEach(context.delete)
        }
    }
}

/// Les réglages du véhicule suivent aussi, pour les retrouver après une réinstallation.
@MainActor
enum CloudSettings {
    private static let keys = [SettingsKey.vehicleName, SettingsKey.fiscalPower, SettingsKey.isElectric]
    private static var observers: [NSObjectProtocol] = []

    static func start() {
        let center = NotificationCenter.default, cloud = NSUbiquitousKeyValueStore.default
        observers = [
            center.addObserver(forName: NSUbiquitousKeyValueStore.didChangeExternallyNotification, object: cloud, queue: .main) { _ in
                MainActor.assumeIsolated { pull(overwrite: true) }
            },
            center.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { push() }
            },
        ]
        cloud.synchronize()
        pull(overwrite: false)
        push()
    }

    private static func pull(overwrite: Bool) {
        for key in keys {
            guard let value = NSUbiquitousKeyValueStore.default.object(forKey: key) as? NSObject else { continue }
            let local = UserDefaults.standard.object(forKey: key) as? NSObject
            if local == nil || (overwrite && local != value) { UserDefaults.standard.set(value, forKey: key) }
        }
    }

    private static func push() {
        let cloud = NSUbiquitousKeyValueStore.default
        for key in keys {
            guard let value = UserDefaults.standard.object(forKey: key) as? NSObject, cloud.object(forKey: key) as? NSObject != value else { continue }
            cloud.set(value, forKey: key)
        }
    }
}
