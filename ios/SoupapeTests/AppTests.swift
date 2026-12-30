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
        let schema = AppSchema.current
        container = try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none))
    }

    private var sample: Backup {
        var b = Backup()
        let day = Day.formatter.date(from: "2026-06-05")!
        b.fuel = [FuelRecord(id: "f", date: day, odometer: 0, liters: 42.5, pricePerLiter: 1.85, totalCost: 78.63, fullTank: true, fuelType: "SP95-E10", station: "Leclerc", time: "14:32")]
        b.maintenance = [MaintenanceRecord(id: "m", date: day, category: "Vidange", title: "Vidange", cost: 90, photos: [
            DataURL.encode(Self.image("FACTURE").jpegData(compressionQuality: 0.8)!, isPDF: false), DataURL.encode(Self.pdf, isPDF: true)])]
        b.insurance = [InsuranceRecord(id: "i", date: day, amount: 54.30, insurer: "Assureur", periodMonths: 1)]
        b.documents = [DocumentRecord(id: "d", title: "Carte grise", type: "Carte grise")]
        b.expenses = [ExpenseRecord(id: "e", date: day, category: "Péage", amount: 12.4, isWork: true)]
        b.trips = [TripRecord(id: "t", date: day, purpose: "Client", km: 32.5, isRoundTrip: true)]
        return b
    }

    func testImportMergesWithoutDuplicatesAndRoundTrips() throws {
        let b = sample
        XCTAssertEqual(try BackupStore.importBackup(b, mode: .merge, into: context), 6)
        XCTAssertEqual(try BackupStore.importBackup(b, mode: .merge, into: context), 0)
        let out = try BackupStore.snapshot(context, withFiles: true)
        XCTAssertEqual(out.fuel.map(\.time), ["14:32"])
        XCTAssertEqual(try Backup.decode(out.encoded()).fuel, b.fuel)
        XCTAssertEqual(out.maintenance, b.maintenance)
        XCTAssertEqual(out.insurance, b.insurance)
        XCTAssertEqual(try Backup.decode(out.encoded()).expenses, b.expenses)
        XCTAssertEqual(try Backup.decode(out.encoded()).trips, b.trips)
        XCTAssertTrue(CSVExport.make(out).contains("2026-06-05;Client;;32,5;oui;65,0;"))
    }

    // MARK: Cotisation automatique

    private func day(_ s: String) -> Date { Day.formatter.date(from: s)! }
    private func payments() throws -> [InsurancePayment] { try context.fetch(FetchDescriptor<InsurancePayment>(sortBy: [SortDescriptor(\.date)])) }
    private var schedule: InsuranceSchedule {
        InsuranceSchedule(day: 5, prices: [PriceStep(from: day("2026-05-01"), amount: 80), PriceStep(from: day("2026-07-01"), amount: 70)], insurer: "Assureur")
    }

    func testAutoInsuranceCatchesUpOnceWithPriceChange() throws {
        try AutoInsurance.save(schedule, in: context, now: day("2026-08-04"))
        XCTAssertEqual(try payments().map(\.amount), [80, 80, 70])
        try AutoInsurance.catchUp(context, now: day("2026-08-05"))
        try AutoInsurance.catchUp(context, now: day("2026-08-20"))
        XCTAssertEqual(try payments().map(\.date), ["2026-05-05", "2026-06-05", "2026-07-05", "2026-08-05"].map(day))
    }

    func testAutoInsuranceKeepsManualChangesAndDeletions() throws {
        let now = day("2026-08-20")
        let manual = InsurancePayment()
        manual.date = day("2026-06-12"); manual.amount = 99
        context.insert(manual)
        try AutoInsurance.save(schedule, in: context, now: now)
        XCTAssertEqual(try payments().map(\.amount), [80, 99, 70, 70])
        try payments()[2].amount = 71
        AutoInsurance.delete(try payments()[0], in: context)
        var new = try AutoInsurance.plan(context)!.schedule
        new.prices[1].amount = 60
        try AutoInsurance.save(new, in: context, now: now)
        XCTAssertEqual(try payments().map(\.amount), [99, 71, 60])
    }

    func testAutoInsuranceSurvivesBackupAndYieldsToImports() throws {
        try AutoInsurance.save(schedule, in: context, now: day("2026-06-20"))
        let saved = try Backup.decode(BackupStore.snapshot(context, withFiles: true).encoded())
        XCTAssertEqual(saved.insuranceSchedule, schedule)
        try BackupStore.importBackup(sample, mode: .merge, into: context)
        XCTAssertEqual(try payments().filter { InsuranceSchedule.key($0.date) == "2026-06" }.map(\.amount), [54.30])
        try BackupStore.eraseAll(context)
        try AutoInsurance.catchUp(context)
        XCTAssertTrue(try payments().isEmpty)
    }

    func testSiriEntries() throws {
        XCTAssertNil(try QuickEntry.addFill(amount: 60, in: context))
        let known = FillUp()
        known.date = .now.addingTimeInterval(-86_400); known.pricePerLiter = 1.8; known.station = "Leclerc"; known.fuelType = "SP98"
        context.insert(known)
        let f = try XCTUnwrap(QuickEntry.addFill(amount: 60, in: context))
        XCTAssertEqual([f.totalCost, f.liters, f.pricePerLiter], [60, 33.33, 1.8])
        XCTAssertEqual([f.station, f.fuelType], ["Leclerc", "SP98"])
        XCTAssertEqual(try QuickEntry.addFill(amount: 60, liters: 40, in: context)?.pricePerLiter, 1.5)
        try QuickEntry.addExpense(amount: 4.5, category: .parking, in: context)
        try QuickEntry.addTrip(km: 65, purpose: nil, in: context)
        XCTAssertEqual(try context.fetch(FetchDescriptor<Expense>()).map(\.category), ["Parking"])
        XCTAssertEqual(try context.fetch(FetchDescriptor<WorkTrip>()).map(\.distance), [65])
    }

    func testDuplicatesKeepTheMostComplete() throws {
        for note in ["", "gardée", ""] {
            let p = InsurancePayment()
            p.uid = "auto-2026-07"; p.note = note
            context.insert(p)
        }
        context.insert(FillUp()); context.insert(FillUp())
        try Duplicates.remove(context)
        XCTAssertEqual(try payments().map(\.note), ["gardée"])
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<FillUp>()), 2)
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
        let r = try await ReceiptReader.read([Self.image(text)])
        XCTAssertEqual(r.liters, 42.5)
        XCTAssertEqual(r.pricePerLiter, 1.85)
        XCTAssertEqual(r.total, 78.63)
        XCTAssertEqual(r.station, "Leclerc")
        XCTAssertEqual(r.fuelType, "SP95-E10")
        XCTAssertTrue(r.isComplete)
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
