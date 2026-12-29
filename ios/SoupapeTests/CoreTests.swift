import XCTest
#if canImport(Soupape)
@testable import Soupape
#else
@testable import SoupapeCore
#endif

final class CoreTests: XCTestCase {
    private func day(_ s: String) -> Date { Day.formatter.date(from: s)! }
    private func fill(_ date: String, km: Double, l: Double, full: Bool = true, price: Double = 1.8, station: String? = nil) -> FuelRecord {
        FuelRecord(id: date, date: day(date), odometer: km, liters: l, pricePerLiter: price, totalCost: l * price, fullTank: full, station: station)
    }

    // MARK: Sauvegarde web

    func testDecodesWebBackup() throws {
        let json = """
        {"version":1,"settings":{"carName":"Clio","currency":"EUR","fiscalCv":"4","driveClientId":"x","lastBackupAt":"2026-06-19T06:31:00.000Z"},
        "fuel":[{"id":"a","date":"2026-06-19","odometer":0,"liters":42.5,"totalCost":78.63,"pricePerLiter":1.8501176,"fullTank":true,"fuelType":"SP95-E10","station":"Leclerc"}],
        "mileage":[],"maintenance":[{"id":"m","date":"2026-01-02","category":"Vidange","title":"Vidange","cost":0,"photos":["data:application/pdf;base64,JVBERg=="]}],
        "reminders":[{"id":"r","title":"CT","category":"Contrôle technique","intervalMonths":24,"anchorDate":"2025-01-31"}],
        "documents":[],"insurance":[{"id":"prime-2026-06","date":"2026-06-05","amount":54.30,"insurer":"Assureur","periodMonths":1}]}
        """
        let b = try Backup.decode(Data(json.utf8))
        XCTAssertEqual(b.count, 4)
        XCTAssertEqual(b.settings?.carName, "Clio")
        XCTAssertEqual(b.fuel[0].date, day("2026-06-19"))
        XCTAssertEqual(DataURL.decode(b.maintenance[0].photos![0])?.isPDF, true)
        XCTAssertEqual(try Backup.decode(b.encoded()), b)
    }

    func testDecodesOldAndRejectsForeignFiles() throws {
        XCTAssertEqual(try Backup.decode(Data(#"{"fuel":[]}"#.utf8)).count, 0)
        XCTAssertThrowsError(try Backup.decode(Data(#"{"hello":1}"#.utf8)))
    }

    // MARK: Statistiques

    func testConsumptionFullToFull() {
        let s = FuelStats([fill("2026-01-01", km: 10_000, l: 40), fill("2026-01-10", km: 10_300, l: 10, full: false),
                           fill("2026-01-20", km: 10_700, l: 32)])
        XCTAssertEqual(s.averageConsumption!, 6, accuracy: 0.001)
        XCTAssertEqual(s.consumption.count, 1)
    }

    func testConsumptionCountsFillsWithoutOdometer() {
        let s = FuelStats([fill("2026-01-01", km: 10_000, l: 40), fill("2026-01-10", km: 0, l: 30), fill("2026-01-20", km: 11_000, l: 30)])
        XCTAssertEqual(s.averageConsumption!, 6, accuracy: 0.001)
    }

    func testDistanceIsSpreadBetweenReadings() {
        let s = MileageStats(fuel: [], mileage: [MileageRecord(id: "1", date: day("2026-01-01"), odometer: 1000),
                                                MileageRecord(id: "2", date: day("2026-03-02"), odometer: 1600)], maintenance: [])
        XCTAssertEqual(s.distance(in: .month, of: day("2026-01-15")), 310, accuracy: 0.5)
        XCTAssertEqual(s.distance(in: .month, of: day("2026-02-15")), 280, accuracy: 0.5)
        XCTAssertEqual(s.total, 600, accuracy: 0.001)
        XCTAssertEqual(s.current?.value, 1600)
        XCTAssertEqual(s.buckets(.month, now: day("2026-03-15")).map(\.value).reduce(0, +), 600, accuracy: 0.5)
    }

    func testLastPriceAtStation() {
        let s = FuelStats([fill("2026-01-01", km: 1, l: 1, price: 1.7, station: "Leclerc"), fill("2026-02-01", km: 2, l: 1, price: 1.9, station: " leclerc ")])
        XCTAssertEqual(s.last(at: "Leclerc")?.pricePerLiter, 1.9)
        XCTAssertEqual(s.last(at: "Leclerc", excluding: "2026-02-01")?.pricePerLiter, 1.7)
        XCTAssertNil(s.last(at: ""))
    }

    func testReminders() {
        let r = ReminderRecord(id: "r", title: "Vidange", category: "Vidange", intervalKm: 10_000, intervalMonths: 12,
                               anchorDate: day("2026-01-01"), anchorOdometer: 50_000)
        let ok = ReminderDue(r, odometer: 52_000, now: day("2026-02-01"))
        XCTAssertEqual(ok.status, .ok)
        XCTAssertEqual(ok.remainingKm, 8000)
        let soon = ReminderDue(r, odometer: 58_500, now: day("2026-02-01"))
        XCTAssertEqual(soon.status, .soon)
        XCTAssertEqual(soon.headline?.unit, "km")
        let late = ReminderDue(r, odometer: 52_000, now: day("2027-01-03"))
        XCTAssertEqual(late.status, .overdue)
        XCTAssertEqual(late.summary, "en retard de 2 jours")
        XCTAssertEqual(late.nextDate, day("2027-01-01"))
    }

    func testAllowance() {
        XCTAssertEqual(MileageAllowance.amount(power: 5, km: 4000, electric: false), 2544, accuracy: 0.01) // exemple service-public.fr
        XCTAssertEqual(MileageAllowance.amount(power: 5, km: 10_000, electric: false), 4965, accuracy: 0.01)
        XCTAssertEqual(MileageAllowance.amount(power: 5, km: 4000, electric: true), 3052.8, accuracy: 0.01)
    }

    // MARK: Calcul croisé

    func testCrossCalculation() {
        var a = FuelAmounts()
        a.set(.liters, "40"); a.set(.price, "1,9")
        XCTAssertEqual(a.total, "76"); XCTAssertEqual(a.computed, .total)
        a.set(.price, "2")
        XCTAssertEqual(a.total, "80")

        var b = FuelAmounts()
        b.set(.total, "78,63"); b.set(.liters, "42,5")
        XCTAssertEqual(b.price, "1,85")

        var c = FuelAmounts()
        c.set(.price, "1,85"); c.set(.total, "50")
        XCTAssertEqual(c.liters, "27,03")
        XCTAssertEqual(c.values!.total, 50)
        XCTAssertNil(FuelAmounts().values)
    }

    // MARK: Ticket

    func testParsesReceipt() {
        let r = ReceiptParser.parse(["E.LECLERC", "STATION SERVICE", "05.06.2026 14:32", "POMPE 4  SP95-E10", "VOLUME 42,50 L",
                                     "PRIX/L 1,850 EUR", "TOTAL TTC 78,63 EUR", "TVA 20,00% 11,93"], now: day("2026-06-19"))
        XCTAssertEqual(r, Receipt(liters: 42.50, pricePerLiter: 1.850, total: 78.63, date: day("2026-06-05"), station: "Leclerc", fuelType: "SP95-E10"))
    }

    func testReceiptFallbacksAndTraps() {
        let r = ReceiptParser.parse(["Carrefour", "Gazole", "Quantité 30,00", "MONTANT 54,00 €"], now: day("2026-06-19"))
        XCTAssertEqual(r.pricePerLiter!, 1.8, accuracy: 0.001)
        XCTAssertEqual(r.fuelType, "Diesel")
        let t = ReceiptParser.parse(["TOTAL 78,63 EUR"], now: day("2026-06-19"))
        XCTAssertNil(t.station)
        XCTAssertEqual(ReceiptParser.parse(["TOTAL", "SP98"]).station, "Total")
        XCTAssertEqual(ReceiptParser.parse(["bonjour"]).found, [])
    }

    func testRowsAreRebuilt() {
        let rows = ReceiptParser.rows([TextFragment(text: "78,63", x: 0.8, y: 0.501, height: 0.03), TextFragment(text: "TOTAL", x: 0.1, y: 0.5, height: 0.03),
                                       TextFragment(text: "Merci", x: 0.1, y: 0.7, height: 0.03)])
        XCTAssertEqual(rows, ["TOTAL 78,63", "Merci"])
    }

    func testCSV() {
        var b = Backup()
        b.insurance = [InsuranceRecord(id: "1", date: day("2026-06-05"), amount: 54.30, insurer: "Assureur; SA", periodMonths: 1)]
        XCTAssertTrue(CSVExport.make(b).contains("2026-06-05;\"Assureur; SA\";;54,30;1;;"))
    }
}
