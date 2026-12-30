import SwiftData
import SwiftUI

/// Le véhicule, ses papiers, les sauvegardes et les réglages.
struct GarageScreen: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query private var documents: [VehicleDocument]
    @AppStorage(SettingsKey.vehicleName) private var name = ""
    @AppStorage(SettingsKey.fiscalPower) private var power = 5
    @AppStorage(SettingsKey.isElectric) private var isElectric = false
    @AppStorage(SettingsKey.appearance) private var appearance = Appearance.light
    @AppStorage(SettingsKey.alerts) private var alerts = false

    @State private var shared: SharedFile?
    @State private var picksBackup = false
    @State private var pending: Backup?
    @State private var confirmsErase = false
    @State private var message: String?

    private var expiring: Int { documents.filter { ($0.expiryDate.map { $0 < .now.addingTimeInterval(30 * 86_400) }) ?? false }.count }

    var body: some View {
        NavigationStack {
            Form {
                Section("Véhicule") {
                    TextRow(title: "Nom", prompt: "Ma voiture", text: $name)
                    Picker("Puissance fiscale", selection: $power) {
                        ForEach(MileageAllowance.powers, id: \.self) { Text(MileageAllowance.label($0)).tag($0) }
                    }
                    Toggle("Électrique", isOn: $isElectric)
                }
                Section {
                    NavigationLink { DocumentsScreen() } label: {
                        Label("Documents", systemImage: "folder.fill").badge(expiring > 0 ? Text("\(expiring) à renouveler") : Text("\(documents.count)"))
                    }
                    .accessibilityIdentifier("documents")
                } footer: { Text("Carte grise, assurance, contrôle technique, garanties.") }

                Section {
                    Toggle("Alertes d'échéance", isOn: Binding(get: { alerts }, set: setAlerts))
                    Picker("Apparence", selection: $appearance) { ForEach(Appearance.allCases) { Text($0.rawValue).tag($0) } }
                } header: { Text("Réglages") } footer: { Text("Une notification avant les rappels datés, le renouvellement de l'assurance et l'expiration des documents.") }

                Section {
                    LabeledContent { Text(cloud.value) } label: { Label("Sauvegarde iCloud", systemImage: cloud.symbol) }
                        .accessibilityIdentifier("icloud")
                } footer: { Text(cloud.detail) }

                Section {
                    Button("Carnet d'entretien (PDF)", systemImage: "book.closed") { share { try Exporter.logbook(context, vehicle: name.nilIfEmpty ?? "Ma voiture") } }
                    Button("Tableur (CSV)", systemImage: "tablecells") { share { try Exporter.csv(context) } }
                    Button("Sauvegarde complète", systemImage: "square.and.arrow.up") { share { try Exporter.backup(context) } }
                    Button("Importer une sauvegarde", systemImage: "square.and.arrow.down") { picksBackup = true }
                        .accessibilityIdentifier("import")
                } header: { Text("Exporter et importer") } footer: {
                    Text(message ?? "L'import accepte aussi le fichier JSON de la version web.")
                }

                Section { Button("Effacer toutes les données", role: .destructive) { confirmsErase = true } }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.canvas)
            .navigationTitle("Garage")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Fermer", systemImage: "xmark") { dismiss() } } }
            .task { await CloudSync.shared.checkAccount() }
            .sheet(item: $shared) { ShareSheet(url: $0.url).presentationDetents([.medium, .large]) }
            .fileImporter(isPresented: $picksBackup, allowedContentTypes: [.json], onCompletion: open)
            .confirmationDialog("Importer \(pending?.count ?? 0) éléments ?", isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } }),
                                titleVisibility: .visible, presenting: pending) { b in
                Button("Ajouter à mes données") { run(b, .merge) }
                Button("Remplacer toutes mes données", role: .destructive) { run(b, .replace) }
            } message: { _ in Text("En ajoutant, ce qui est déjà présent n'est pas dupliqué. Remplacer efface aussi la copie iCloud des données actuelles.") }
            .confirmationDialog("Effacer toutes les données ?", isPresented: $confirmsErase, titleVisibility: .visible) {
                Button("Tout effacer", role: .destructive) {
                    do { try BackupStore.eraseAll(context); message = "Tout a été effacé." } catch { message = error.localizedDescription }
                }
            } message: { Text("Pleins, relevés, trajets, entretiens, cotisations, dépenses, documents et pièces jointes, y compris dans iCloud. Pense à exporter une sauvegarde avant.") }
        }
    }

    private var cloud: (value: String, symbol: String, detail: String) {
        switch CloudSync.shared.state {
        case .off: ("Indisponible", "icloud.slash", "Pense à exporter une sauvegarde complète de temps en temps.")
        case .waiting: ("En attente", "icloud", "Le premier envoi part tout seul, de préférence en Wi-Fi.")
        case .syncing: ("Envoi…", "arrow.clockwise.icloud", "Tes données sont copiées dans ton espace iCloud privé.")
        case .done(let date): (Calendar.current.isDateInToday(date) ? "Aujourd'hui, \(Day.time(date) ?? "00:00")" : Fmt.date(date), "checkmark.icloud",
                               "Date du dernier envoi. Chaque modification est copiée dans ton espace iCloud privé, suppressions comprises.")
        case .noAccount: ("Non connecté", "icloud.slash", "Connecte-toi à iCloud dans Réglages et vérifie que Soupape y est autorisée.")
        case .full: ("Espace plein", "exclamationmark.icloud", "Ton espace iCloud est plein : les nouvelles données restent sur cet iPhone.")
        case .retrying: ("Nouvel essai", "exclamationmark.icloud", "L'envoi n'a pas abouti. Il reprendra automatiquement ; tes données sont bien sur cet iPhone.")
        }
    }

    private func setAlerts(_ on: Bool) {
        Task {
            alerts = on ? await Alerts.requestPermission() : false
            if on, !alerts { message = "Autorise les notifications dans Réglages › Soupape." }
            Alerts.refresh(context)
        }
    }

    private func share(_ make: () throws -> URL) {
        do { shared = SharedFile(url: try make()) } catch { message = "L'export a échoué : \(error.localizedDescription)" }
    }

    private func open(_ result: Result<URL, Error>) {
        do {
            let url = try result.get()
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            pending = try Backup.decode(Data(contentsOf: url))
        } catch let e as Backup.Failure { message = e.localizedDescription } catch { message = "Ce fichier n'a pas pu être lu." }
    }

    private func run(_ b: Backup, _ mode: BackupStore.ImportMode) {
        do {
            let n = try BackupStore.importBackup(b, mode: mode, into: context)
            message = n == 0 ? "Tout était déjà là, rien à ajouter." : "\(n) élément\(n > 1 ? "s" : "") importé\(n > 1 ? "s" : "")."
        } catch { message = "L'import a échoué : \(error.localizedDescription)" }
    }
}

struct SharedFile: Identifiable {
    var url: URL
    var id: URL { url }
}

struct ShareSheet: UIViewControllerRepresentable {
    var url: URL
    func makeUIViewController(context: Context) -> UIActivityViewController { UIActivityViewController(activityItems: [url], applicationActivities: nil) }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

struct DocumentsScreen: View {
    @Query(sort: \VehicleDocument.title) private var documents: [VehicleDocument]
    @Environment(\.modelContext) private var context
    @State private var isAdding = false
    @State private var edited: VehicleDocument?

    var body: some View {
        List {
            if documents.isEmpty {
                EmptyRow(symbol: "folder", title: "Aucun document", message: "Range ici carte grise, attestation d'assurance et contrôle technique : toujours sur toi.")
            }
            ForEach(documents) { d in
                HStack(spacing: 12) {
                    Image(systemName: DocumentKind.symbol(d.type)).font(.callout).frame(width: 36, height: 36).background(Theme.ink.opacity(0.07), in: .circle)
                    TitleWithStatus(title: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(d.title).font(.body.weight(.medium)).lineLimit(1)
                            Text([d.title == d.type ? nil : d.type, d.reference.nilIfEmpty].compactMap { $0 }.joined(separator: " · ").nilIfEmpty ?? "Document")
                                .font(.footnote).foregroundStyle(.secondary).lineLimit(1)
                        }
                    }, status: d.expiryDate.map(status))
                }
                .foregroundStyle(Theme.ink)
                .contentShape(.rect)
                .entryActions { edited = d } delete: { context.delete(d) }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.canvas)
        .navigationTitle("Documents")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Nouveau document", systemImage: "plus") { isAdding = true }.buttonStyle(.glassProminent)
            }
        }
        .sheet(isPresented: $isAdding) { DocumentEditor(document: nil) }
        .sheet(item: $edited) { DocumentEditor(document: $0) }
    }

    private func status(_ expiry: Date) -> StatusTag {
        let s: DueStatus = expiry < Calendar.current.startOfDay(for: .now) ? .overdue : expiry < .now.addingTimeInterval(30 * 86_400) ? .soon : .ok
        return StatusTag(text: s == .overdue ? "Expiré" : Fmt.date(expiry), status: s, color: s.color)
    }
}

private struct DocumentEditor: View {
    var document: VehicleDocument?
    @Environment(\.modelContext) private var context
    @State private var title: String
    @State private var type: String
    @State private var expiry: Date?
    @State private var reference: String
    @State private var note: String
    @State private var files: [DraftFile]

    init(document: VehicleDocument?) {
        self.document = document
        _title = State(initialValue: document?.title ?? "")
        _type = State(initialValue: document?.type ?? DocumentKind.registration.rawValue)
        _expiry = State(initialValue: document?.expiryDate)
        _reference = State(initialValue: document?.reference ?? "")
        _note = State(initialValue: document?.note ?? "")
        _files = State(initialValue: (document?.attachments).ordered.map(DraftFile.init))
    }

    var body: some View {
        EditorSheet(title: document == nil ? "Nouveau document" : "Document", canSave: true, save: save,
                    delete: document.map { d in { context.delete(d) } }) {
            Section {
                Picker("Type", selection: $type) { ForEach(DocumentKind.allCases) { Text($0.rawValue).tag($0.rawValue) } }
                TextRow(title: "Intitulé", prompt: type, text: $title)
                TextRow(title: "Référence", prompt: "N° de contrat, plaque…", text: $reference)
                OptionalDateRow(title: "Date d'expiration", date: $expiry)
            }
            AttachmentsSection(files: $files)
            Section { TextRow(title: "Note", text: $note) }
        }
    }

    private func save() {
        let d = document ?? VehicleDocument()
        d.title = title.trimmed.nilIfEmpty ?? type
        d.type = type
        d.expiryDate = expiry
        d.reference = reference.trimmed
        d.note = note.trimmed
        if document == nil { context.insert(d) }
        d.attachments = files.commit(replacing: d.attachments, in: context)
    }
}
