import PDFKit
import SwiftData
import UIKit

@MainActor
enum Exporter {
    static func backup(_ context: ModelContext) throws -> URL {
        try write(BackupStore.snapshot(context, withFiles: true).encoded(), "soupape", "json")
    }

    static func csv(_ context: ModelContext) throws -> URL {
        try write(Data(CSVExport.make(BackupStore.snapshot(context, withFiles: false)).utf8), "soupape", "csv")
    }

    static func logbook(_ context: ModelContext, vehicle: String) throws -> URL {
        let entries = try context.fetch(FetchDescriptor<ServiceEntry>(sortBy: [SortDescriptor(\.date, order: .reverse)]))
        return try write(logbookData(entries, vehicle: vehicle), "carnet-entretien", "pdf")
    }

    private static func write(_ data: Data, _ name: String, _ ext: String) throws -> URL {
        let url = URL.temporaryDirectory.appending(path: "\(name)-\(Day.formatter.string(from: .now)).\(ext)")
        try data.write(to: url, options: .atomic)
        return url
    }

    // MARK: Carnet d'entretien (A4)

    static func logbookData(_ entries: [ServiceEntry], vehicle: String) -> Data {
        let page = CGRect(x: 0, y: 0, width: 595, height: 842)
        let margin: CGFloat = 48
        let ink = UIColor(red: 0.125, green: 0.114, blue: 0.098, alpha: 1), grey = UIColor(white: 0.42, alpha: 1)
        func style(_ size: CGFloat, _ weight: UIFont.Weight = .regular, _ color: UIColor? = nil) -> [NSAttributedString.Key: Any] {
            [.font: UIFont.systemFont(ofSize: size, weight: weight), .foregroundColor: color ?? ink]
        }

        let base = UIGraphicsPDFRenderer(bounds: page).pdfData { ctx in
            var y: CGFloat = 0
            func newPage() { ctx.beginPage(); y = margin }
            func room(_ h: CGFloat) { if y + h > page.height - margin { newPage() } }

            newPage()
            ("Carnet d'entretien" as NSString).draw(at: CGPoint(x: margin, y: y), withAttributes: style(24, .bold))
            y += 32
            let total = entries.reduce(0) { $0 + $1.cost }
            ("\(vehicle)  ·  \(entries.count) intervention\(entries.count > 1 ? "s" : "")  ·  \(Fmt.euros(total))  ·  édité le \(Fmt.date(.now))" as NSString)
                .draw(at: CGPoint(x: margin, y: y), withAttributes: style(11, .regular, grey))
            y += 30

            for e in entries {
                let info = [e.category, e.odometer.map(Fmt.km), e.garage.nilIfEmpty].compactMap { $0 }.joined(separator: "  ·  ")
                let width = page.width - 2 * margin - 180
                let note = e.note as NSString
                let noteHeight = e.note.isEmpty ? 0 : ceil(note.boundingRect(with: CGSize(width: width, height: 400), options: .usesLineFragmentOrigin,
                                                                            attributes: style(10), context: nil).height) + 4
                room(46 + noteHeight)
                ctx.cgContext.setFillColor(UIColor(white: 0.86, alpha: 1).cgColor)
                ctx.fill(CGRect(x: margin, y: y, width: page.width - 2 * margin, height: 0.5))
                y += 9
                (Fmt.date(e.date) as NSString).draw(at: CGPoint(x: margin, y: y + 1), withAttributes: style(10.5, .regular, grey))
                (e.title as NSString).draw(in: CGRect(x: margin + 90, y: y, width: width, height: 16), withAttributes: style(12, .semibold))
                let cost = NSAttributedString(string: Fmt.euros(e.cost), attributes: style(12, .semibold))
                cost.draw(at: CGPoint(x: page.width - margin - cost.size().width, y: y))
                y += 16
                (info as NSString).draw(in: CGRect(x: margin + 90, y: y, width: width + 80, height: 14), withAttributes: style(10, .regular, grey))
                y += 16
                if noteHeight > 0 {
                    note.draw(in: CGRect(x: margin + 90, y: y, width: width, height: noteHeight), withAttributes: style(10))
                    y += noteHeight
                }
                y += 5
            }

            // Une facture photographiée par page, en annexe.
            for e in entries {
                for file in e.attachments.ordered where !file.isPDF {
                    guard let image = UIImage(data: file.data), image.size.width > 0 else { continue }
                    newPage()
                    ("\(e.title)  ·  \(Fmt.date(e.date))" as NSString).draw(at: CGPoint(x: margin, y: y), withAttributes: style(11, .semibold))
                    let box = CGRect(x: margin, y: y + 24, width: page.width - 2 * margin, height: page.height - 2 * margin - 24)
                    let k = min(box.width / image.size.width, box.height / image.size.height)
                    let size = CGSize(width: image.size.width * k, height: image.size.height * k)
                    image.draw(in: CGRect(origin: CGPoint(x: box.midX - size.width / 2, y: box.minY), size: size))
                }
            }
        }

        // Les factures PDF sont ajoutées telles quelles à la fin.
        guard let document = PDFDocument(data: base) else { return base }
        for file in entries.flatMap(\.attachments.ordered) where file.isPDF {
            guard let annex = PDFDocument(data: file.data) else { continue }
            for i in 0..<annex.pageCount {
                if let p = annex.page(at: i) { document.insert(p, at: document.pageCount) }
            }
        }
        return document.dataRepresentation() ?? base
    }
}
