import XCTest
@testable import AuraKit

/// The mountain forecast reader, on files captured from www.aemet.es on 2027-01-01.
final class MountainForecastTests: XCTestCase {
    private func forecast(_ name: String) throws -> MountainForecast {
        let url = try XCTUnwrap(Bundle.module.url(forResource: name, withExtension: "xml", subdirectory: "Fixtures"))
        return try MountainForecast.parse(try Data(contentsOf: url))
    }

    func testAForecastHasItsThreeParts() throws {
        let pyrenees = try forecast("web_montana_arn1")
        XCTAssertEqual(pyrenees.weather.map(\.title),
                       ["Estado del cielo", "Precipitaciones", "Tormentas", "Temperaturas", "Viento"])
        XCTAssertTrue(pyrenees.weather[1].text.contains("Cota de nieve"))
        XCTAssertEqual(pyrenees.altitude.first?.text, "1800 m")
        XCTAssertEqual(pyrenees.altitude.count, 4)
        let summit = try XCTUnwrap(pyrenees.places.first { $0.name == "Pico Aneto" })
        XCTAssertEqual(summit.altitude, "3404 m")
        XCTAssertEqual(summit.minimum, -13)
        XCTAssertEqual(summit.feelsMinimum, -28)
        XCTAssertNotNil(pyrenees.issued)
    }

    func testALaterDayWithFewerSectionsStillReads() throws {
        XCTAssertFalse(try forecast("web_montana_mad2_d4").weather.isEmpty)
    }

    func testAreasAreFoundByResortWithoutAccents() {
        XCTAssertEqual(MountainArea.all.filter { $0.matches("boi taull") }.map(\.id), ["cat1"])
        XCTAssertEqual(MountainArea.all.filter { $0.matches("navacerrada") }.map(\.id), ["mad2"])
        XCTAssertEqual(Set(MountainArea.all.map(\.id)).count, MountainArea.all.count)
    }

    func testTheFileNameCarriesTheDayInMadrid() throws {
        let late = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-12-31T23:30:00Z"))
        XCTAssertEqual(AEMETWebClient.mountainStamp(late), "20270101")
    }
}
