import CoreLocation
import PDFKit
import SwiftData
import XCTest
@testable import Soupape

// Toutes les valeurs de ces tests sont inventées.
@MainActor
final class AppTests: XCTestCase {
    private var container: ModelContainer!
    private var context: ModelContext { container.mainContext }

    override func setUp() async throws {
        let schema = Schema([FillUp.self, OdometerReading.self, ServiceEntry.self, ServiceReminder.self, VehicleDocument.self, InsurancePayment.self, Attachment.self])
        container = try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true))
    }

    private var sample: Backup {
        var b = Backup()
        let day = Day.formatter.date(from: "2026-06-05")!
        b.fuel = [FuelRecord(id: "f", date: day, odometer: 0, liters: 42.5, pricePerLiter: 1.85, totalCost: 78.63, fullTank: true, fuelType: "SP95-E10", station: "Leclerc")]
        b.maintenance = [MaintenanceRecord(id: "m", date: day, category: "Vidange", title: "Vidange", cost: 90, photos: [
            DataURL.encode(Self.image("FACTURE").jpegData(compressionQuality: 0.8)!, isPDF: false), DataURL.encode(Self.pdf, isPDF: true)])]
        b.insurance = [InsuranceRecord(id: "i", date: day, amount: 54.30, insurer: "Assureur", periodMonths: 1)]
        b.documents = [DocumentRecord(id: "d", title: "Carte grise", type: "Carte grise")]
        return b
    }

    func testImportMergesWithoutDuplicatesAndRoundTrips() throws {
        let b = sample
        XCTAssertEqual(try BackupStore.importBackup(b, mode: .merge, into: context), 4)
        XCTAssertEqual(try BackupStore.importBackup(b, mode: .merge, into: context), 0)
        let out = try BackupStore.snapshot(context, withFiles: true)
        XCTAssertEqual(out.fuel, b.fuel)
        XCTAssertEqual(out.maintenance, b.maintenance)
        XCTAssertEqual(out.insurance, b.insurance)
    }

    func testReplaceErasesIncludingAttachments() throws {
        try BackupStore.importBackup(sample, mode: .merge, into: context)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<Attachment>()), 2)
        var b = Backup()
        b.mileage = [MileageRecord(id: "k", date: .now, odometer: 1000)]
        try BackupStore.importBackup(b, mode: .replace, into: context)
        XCTAssertEqual(try BackupStore.snapshot(context, withFiles: false).count, 1)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<Attachment>()), 0)
    }

    func testLogbookIncludesInvoices() throws {
        try BackupStore.importBackup(sample, mode: .merge, into: context)
        let pdf = PDFDocument(data: Exporter.logbookData(try context.fetch(FetchDescriptor<ServiceEntry>()), vehicle: "Voiture"))
        XCTAssertEqual(pdf?.pageCount, 3) // carnet + photo + PDF joint
        XCTAssertTrue(pdf?.string?.contains("Vidange") ?? false)
    }

    func testReadsReceiptImage() async throws {
        let text = "E.LECLERC\nSTATION SERVICE\n05/06/2026 14:32\nPOMPE 4 SP95-E10\nVOLUME      42,50 L\nPRIX/L      1,850 EUR\nTOTAL TTC   78,63 EUR"
        let r = try await ReceiptReader.read(Self.image(text))
        XCTAssertEqual(r.liters, 42.5)
        XCTAssertEqual(r.pricePerLiter, 1.85)
        XCTAssertEqual(r.total, 78.63)
        XCTAssertEqual(r.station, "Leclerc")
        XCTAssertEqual(r.fuelType, "SP95-E10")
    }

    func testParsesStations() throws {
        let json = #"{"results":[{"id":13013014,"adresse":"59 AVENUE DE SAINT-JUST","ville":"Marseille","geom":{"lon":5.404,"lat":43.317},"e10_prix":1.969,"e10_maj":"2026-12-29T06:00:00+00:00","sp95_prix":null}]}"#
        let s = try XCTUnwrap(StationService.parse(Data(json.utf8), from: CLLocation(latitude: 43.2965, longitude: 5.3698)).first)
        XCTAssertEqual(s.quotes[.e10]?.price, 1.969)
        XCTAssertNotNil(s.quotes[.e10]?.updated)
        XCTAssertNil(s.quotes[.sp95])
        XCTAssertEqual(s.distance, 3600, accuracy: 300)
    }

    private static func image(_ text: String) -> UIImage {
        UIGraphicsImageRenderer(size: CGSize(width: 700, height: 900)).image { ctx in
            UIColor.white.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 700, height: 900))
            (text as NSString).draw(in: CGRect(x: 50, y: 60, width: 640, height: 800), withAttributes: [.font: UIFont.monospacedSystemFont(ofSize: 34, weight: .regular)])
        }
    }

    private static var pdf: Data { UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 200, height: 200)).pdfData { $0.beginPage() } }
}
