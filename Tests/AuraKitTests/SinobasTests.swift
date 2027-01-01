import XCTest
@testable import AuraKit

final class SinobasTests: XCTestCase {
    private func reports() throws -> [SingularReport] {
        let url = try XCTUnwrap(Bundle.module.url(forResource: "sinobas_marks", withExtension: "json",
                                                  subdirectory: "Fixtures"))
        return try SinobasClient.parse(try Data(contentsOf: url))
    }

    func testReportsAreNewestFirstAndAnUnreadableOneIsSkipped() throws {
        XCTAssertEqual(try reports().map(\.id), [2, 1])
    }

    func testAReportKeepsItsFactsAndACoarsePosition() throws {
        let avalanche = try XCTUnwrap(try reports().last)
        XCTAssertEqual(avalanche.phenomenon, .avalanche)
        XCTAssertEqual(avalanche.town, "Cerler")
        XCTAssertEqual(avalanche.latitude, 42.57)
        XCTAssertEqual(avalanche.longitude, 0.54)
        XCTAssertEqual(avalanche.text, "Alud fuera de pistas.")
    }

    func testNothingAboutTheReporterIsKept() throws {
        let stored = String(decoding: try JSONEncoder().encode(try reports()), as: UTF8.self)
        XCTAssertFalse(stored.contains("someone"))
        XCTAssertFalse(stored.contains("thumbs"))
    }

    func testAnUnknownPhenomenonAndNoPositionStillList() throws {
        let odd = try XCTUnwrap(try reports().first)
        XCTAssertNil(odd.phenomenon)
        XCTAssertNil(odd.latitude)
        XCTAssertEqual(odd.province, "C\u{f3}rdoba")
    }

    func testNoReportsIsAnEmptyListAndAnyOtherShapeIsAFailure() throws {
        let none = #"{"info1":"","info2":"","error":"ninguno","cod":"ninguno", "marcas":""}"#
        XCTAssertEqual(try SinobasClient.parse(Data(none.utf8)), [])
        XCTAssertThrowsError(try SinobasClient.parse(Data("<html></html>".utf8)))
        XCTAssertThrowsError(try SinobasClient.parse(Data(#"{"error":"otro"}"#.utf8)))
        XCTAssertThrowsError(try SinobasClient.parse(Data(#"{"marcas":[{"id":"x"}]}"#.utf8)))
    }

    func testTheRequestAsksForAYearAndEveryPhenomenon() throws {
        let now = try XCTUnwrap(ISO8601DateFormatter().date(from: "2027-01-01T12:00:00Z"))
        let form = SinobasClient.form(until: now)
        XCTAssertTrue(form.contains("fecha_ini=01-01-2026&fecha_fin=01-01-2027"))
        XCTAssertTrue(form.contains("type_event_12=4096"))
        XCTAssertTrue(form.contains("fiabilidad_4=16"))
    }
}
