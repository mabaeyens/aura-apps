import XCTest
@testable import AuraKit

final class WarningTimingTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func warning(_ level: WeatherAlert.Level, _ event: String,
                         from: TimeInterval, to: TimeInterval) -> WeatherAlert {
        WeatherAlert(level: level, event: event, phenomenon: "Lluvias", zona: "722802", areaDesc: nil,
                     onset: now.addingTimeInterval(from * 3600), expires: now.addingTimeInterval(to * 3600))
    }

    func testTheWarningInForceWinsOverAWorseLaterOne() {
        let amber = warning(.amarillo, "a", from: -1, to: 5)
        let orange = warning(.naranja, "b", from: 20, to: 30)
        XCTAssertEqual([orange, amber].current(at: now), amber)
        XCTAssertEqual([orange, amber].worseLater(at: now), orange)
        XCTAssertEqual([orange, amber].mostSevere(at: now), orange)
    }

    func testAFutureWarningSaysWhenItStarts() {
        let later = warning(.naranja, "b", from: 48, to: 60)
        XCTAssertEqual([later].current(at: now), later)
        XCTAssertFalse(later.isInForce(at: now))
        XCTAssertNotNil(later.startLabel(at: now))
        XCTAssertEqual(later.symbol(at: now), "exclamationmark.triangle")
        XCTAssertNil(later.startLabel(at: now.addingTimeInterval(49 * 3600)))
    }

    func testExpiredWarningsAreDropped() {
        XCTAssertNil([warning(.rojo, "c", from: -5, to: -1)].current(at: now))
    }

    func testACacheFromBeforeTheListStillShowsItsWarning() throws {
        let alert = warning(.naranja, "b", from: -1, to: 5)
        let encoded = try JSONEncoder().encode(alert)
        let snapshot = WeatherSnapshot(ine: "28079", localidad: "Madrid", provincia: "Madrid", tempMin: nil,
                                       tempMax: nil, humedadMax: nil, sunrise: nil, sunset: nil, updated: now)
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(snapshot)) as? [String: Any])
        json["alert"] = try JSONSerialization.jsonObject(with: encoded)
        json["alerts"] = nil
        let old = try JSONDecoder().decode(WeatherSnapshot.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertEqual(old.activeAlert(at: now), alert)
    }
}
