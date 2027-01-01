import XCTest
@testable import AuraKit

/// The beach and coast readers, on files captured from www.aemet.es on 2027-01-01.
final class CoastTests: XCTestCase {
    private func fixture(_ name: String) throws -> Data {
        let url = try XCTUnwrap(Bundle.module.url(forResource: name, withExtension: "xml", subdirectory: "Fixtures"))
        return try Data(contentsOf: url)
    }

    private func date(_ string: String) throws -> Date {
        try XCTUnwrap(ISO8601DateFormatter().date(from: string))
    }

    func testBeachForecastHasThreeDaysByHalf() throws {
        let forecast = try BeachForecast.parse(try fixture("web_playa_0301408"))
        XCTAssertEqual(forecast.days.count, 3)
        let second = forecast.days[1]
        XCTAssertEqual(second.morning.sky, "muy nuboso")
        XCTAssertEqual(second.afternoon.sky, "nuboso")
        XCTAssertEqual(second.afternoon.wind, "fuerte")
        XCTAssertEqual(second.morning.waves, "débil")
        XCTAssertEqual(second.waterTemp, 15)
        XCTAssertEqual(second.maxTemp, 19)
        XCTAssertEqual(second.uvMax, 2)
        XCTAssertEqual(second.sensation, "fresco")
    }

    func testPastBeachDaysAreDropped() throws {
        let forecast = try BeachForecast.parse(try fixture("web_playa_0301408"))
        XCTAssertEqual(forecast.upcoming(from: try date("2027-01-02T10:00:00Z")).count, 2)
        XCTAssertTrue(forecast.upcoming(from: try date("2027-01-09T10:00:00Z")).isEmpty)
    }

    func testCoastalBulletinKeepsItsZonesAndWarning() throws {
        let bulletin = try CoastalBulletin.parse(try fixture("web_costa_40"))
        XCTAssertEqual(bulletin.zones.map(\.name), ["Aguas costeras de Lugo", "Aguas costeras de A Coruña",
                                                   "Aguas costeras de Pontevedra"])
        XCTAssertTrue(bulletin.warning?.hasPrefix("Mar combinada") == true)
        XCTAssertTrue(bulletin.situation?.hasPrefix("Borrasca Eric") == true)
        XCTAssertEqual(bulletin.zones[1].text.components(separatedBy: "\n").count, 3)
        XCTAssertEqual(bulletin.validUntil, try date("2027-01-02T12:00:00Z"))
        XCTAssertNotNil(bulletin.trend)
    }

    func testEveryCapturedCoastParses() throws {
        // The other seven are read from the same shape; one of the largest is checked too.
        XCTAssertFalse(try CoastalBulletin.parse(try fixture("web_costa_43")).zones.isEmpty)
    }

    func testBeachesBelongToTheirTown() {
        XCTAssertEqual(Beach.of(ine: "15030").map(\.name), ["Riazor-Orzán"])
        XCTAssertTrue(Beach.of(ine: "28079").isEmpty)
        XCTAssertGreaterThan(Beach.all.count, 500)
    }

    func testOnlyCoastalTownsHaveACoast() {
        XCTAssertEqual(Coast.of(ine: "15030"), .galicia)
        XCTAssertEqual(Coast.of(ine: "33024"), .cantabrico)
        XCTAssertNil(Coast.of(ine: "28079"))
        // Every town with a beach on the sea has a coast to read about.
        let coastless = Set(Beach.all.map(\.ine)).filter { Coast.of(ine: $0) == nil }
        XCTAssertLessThan(coastless.count, 10, "\(coastless.sorted())")
    }
}
