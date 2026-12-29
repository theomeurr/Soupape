import PhotosUI
import QuickLook
import SwiftData
import SwiftUI

/// Pièce jointe en cours d'édition ; `source` pointe vers celle déjà enregistrée.
struct DraftFile: Identifiable {
    let id = UUID()
    var data: Data
    var isPDF: Bool
    var source: Attachment?

    init(_ a: Attachment) { (data, isPDF, source) = (a.data, a.isPDF, a) }
    init(data: Data, isPDF: Bool) { (self.data, self.isPDF) = (data, isPDF) }

    init?(image: UIImage?) {
        guard let image, image.size.width > 0 else { return nil }
        let k = min(1, 1800 / max(image.size.width, image.size.height))
        let size = CGSize(width: image.size.width * k, height: image.size.height * k)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let data = UIGraphicsImageRenderer(size: size, format: format).jpegData(withCompressionQuality: 0.75) { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
        self.init(data: data, isPDF: false)
    }
}

extension [DraftFile] {
    @MainActor
    func commit(replacing old: [Attachment]?, in context: ModelContext) -> [Attachment] {
        let kept = Set(compactMap { $0.source?.persistentModelID })
        for a in old ?? [] where !kept.contains(a.persistentModelID) { context.delete(a) }
        return enumerated().map { i, f in
            guard let a = f.source else { return Attachment(data: f.data, isPDF: f.isPDF, order: i) }
            a.order = i
            return a
        }
    }
}

struct AttachmentsSection: View {
    var title = "Pièces jointes"
    @Binding var files: [DraftFile]
    @State private var photos: [PhotosPickerItem] = []
    @State private var picksPhotos = false
    @State private var picksFiles = false
    @State private var scans = false
    @State private var preview: URL?
    @State private var error: String?

    var body: some View {
        Section {
            if !files.isEmpty {
                ScrollView(.horizontal) {
                    HStack(spacing: 10) { ForEach(files) { tile($0) } }.padding(.vertical, 4)
                }
                .scrollIndicators(.hidden)
            }
            Menu {
                if DocumentCamera.isAvailable { Button("Scanner", systemImage: "doc.viewfinder") { scans = true } }
                Button("Photothèque", systemImage: "photo.on.rectangle") { picksPhotos = true }
                Button("Fichiers (PDF, image)", systemImage: "folder") { picksFiles = true }
            } label: {
                Label("Ajouter une pièce jointe", systemImage: "paperclip")
            }
        } header: {
            Text(title)
        } footer: {
            if let error { Text(error) }
        }
        .photosPicker(isPresented: $picksPhotos, selection: $photos, matching: .images)
        .onChange(of: photos) { load() }
        .fileImporter(isPresented: $picksFiles, allowedContentTypes: [.pdf, .image], allowsMultipleSelection: true, onCompletion: importFiles)
        .fullScreenCover(isPresented: $scans) {
            DocumentCamera { pages in
                files += pages.compactMap(DraftFile.init(image:))
                scans = false
            }
            .ignoresSafeArea()
        }
        .quickLookPreview($preview)
    }

    private func tile(_ file: DraftFile) -> some View {
        Button { open(file) } label: {
            Group {
                if file.isPDF {
                    VStack(spacing: 4) { Image(systemName: "doc.text.fill").font(.title2); Text("PDF").font(.caption2.weight(.semibold)) }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(Theme.ink.opacity(0.07))
                } else if let image = UIImage(data: file.data) {
                    Image(uiImage: image).resizable().scaledToFill()
                }
            }
            .frame(width: 84, height: 84)
            .clipShape(.rect(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.plain)
        .overlay(alignment: .topTrailing) {
            Button("Retirer", systemImage: "xmark.circle.fill") { files.removeAll { $0.id == file.id } }
                .labelStyle(.iconOnly)
                .symbolRenderingMode(.palette)
                .foregroundStyle(.white, .black.opacity(0.6))
                .font(.title3)
                .buttonStyle(.plain)
                .padding(5)
        }
        .accessibilityLabel(file.isPDF ? "Document PDF" : "Photo")
    }

    private func open(_ file: DraftFile) {
        let url = URL.temporaryDirectory.appending(path: "\(file.id.uuidString).\(file.isPDF ? "pdf" : "jpg")")
        do {
            try file.data.write(to: url)
            preview = url
        } catch { self.error = "Impossible d'ouvrir cette pièce jointe." }
    }

    private func load() {
        let items = photos
        guard !items.isEmpty else { return }
        photos = []
        Task {
            for item in items {
                if let data = try? await item.loadTransferable(type: Data.self), let f = DraftFile(image: UIImage(data: data)) { files.append(f) }
            }
        }
    }

    private func importFiles(_ result: Result<[URL], Error>) {
        error = nil
        for url in (try? result.get()) ?? [] {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            guard let data = try? Data(contentsOf: url) else { error = "\(url.lastPathComponent) est illisible."; continue }
            if url.pathExtension.lowercased() == "pdf" { files.append(DraftFile(data: data, isPDF: true)) }
            else if let f = DraftFile(image: UIImage(data: data)) { files.append(f) }
        }
    }
}
