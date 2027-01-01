import XCTest
@testable import AuraKit

/// Station readings, radar and surface charts read from the website. The fixtures were captured on 2027-01-01.
final class AEMETWebObservationTests: XCTestCase {

    private func fixture(_ name: String, _ ext: String) throws -> Data {
        let url = try XCTUnwrap(Bundle.module.url(forResource: name, withExtension: ext, subdirectory: "Fixtures"),
                                "missing fixture \(name).\(ext)")
        return try Data(contentsOf: url)
    }

    private func date(_ text: String) throws -> Date {
        try XCTUnwrap(ISO8601DateFormatter().date(from: text))
    }

    // MARK: - Stations

    func testStationTableFindsTheStationsAroundMadrid() {
        XCTAssertGreaterThan(WeatherStation.all.count, 700)
        // Puerta del Sol: Retiro is the closest station, and everything returned is within the radius.
        let near = WeatherStation.nearest(toLatitude: 40.4168, longitude: -3.7038)
        XCTAssertEqual(near.first?.idema, "3195")
        XCTAssertEqual(near.count, 3)
        // Mid-Atlantic: nothing is representative.
        XCTAssertTrue(WeatherStation.nearest(toLatitude: 40, longitude: -20).isEmpty)
    }

    func testStationFileBecomesObservationsInTheSharedUnits() throws {
        let retiro = try XCTUnwrap(WeatherStation.all.first { $0.idema == "3195" })
        let observations = try AEMETWebClient.parseStation(try fixture("web_estacion_3195", "xml"), station: retiro)
        let latest = try XCTUnwrap(observations.last)
        XCTAssertEqual(latest.timestamp, try date("2027-01-01T16:00:00Z"))
        XCTAssertEqual(latest.ta, 8.6)
        // 16 km/h in the file comes back as 16 km/h after the m/s round trip.
        XCTAssertEqual(latest.reading.windKmh, 16)
        XCTAssertEqual(latest.reading.windDirection, WindDirection(degrees: 225))
        XCTAssertEqual(latest.reading.humidity, 66)
        XCTAssertEqual(latest.reading.pressure, 942)
        XCTAssertEqual(latest.lat, retiro.latitude)
    }

    func testCompassLettersInBothLanguages() {
        XCTAssertEqual(AEMETWebClient.degrees(forCompass: "N"), 0)
        XCTAssertEqual(AEMETWebClient.degrees(forCompass: "SW"), 225)
        XCTAssertEqual(AEMETWebClient.degrees(forCompass: "SO"), 225)
        XCTAssertEqual(AEMETWebClient.degrees(forCompass: "O"), 270)
        XCTAssertNil(AEMETWebClient.degrees(forCompass: "Calma"))
        XCTAssertNil(AEMETWebClient.degrees(forCompass: ""))
    }

    // MARK: - Radar

    func testTimelineListsEachRadarOldestFirst() throws {
        let frames = try AEMETWebClient.parseRadarTimeline(try fixture("web_radar_timeline", "json"))
        let series = try XCTUnwrap(frames["TJV"])
        XCTAssertEqual(series.last?.file, "TJV270101160000.PPI.Z_005_240.png")
        XCTAssertEqual(series.last?.time, try date("2027-01-01T16:00:00Z"))
        XCTAssertEqual(series.map(\.time), series.map(\.time).sorted())
        XCTAssertNotNil(frames["CAN"])
    }

    func testBoundsComeFromTheCorners() throws {
        let body = Data("[[5.19,31.98],[5.19,48.33],[-12.62,48.33],[-12.62,31.98]]".utf8)
        XCTAssertEqual(try AEMETWebClient.parseRadarBounds(body),
                       RadarBounds(west: -12.62, south: 31.98, east: 5.19, north: 48.33))
        XCTAssertThrowsError(try AEMETWebClient.parseRadarBounds(Data("[]".utf8)))
    }

    func testRadarsCoveringAPlace() {
        XCTAssertEqual(WebRadar.covering(latitude: 40.42, longitude: -3.70).first?.code, "TJV")
        XCTAssertEqual(WebRadar.covering(latitude: 28.46, longitude: -16.25).map(\.code), ["CAN"])
        // Out of every radar's reach: still the closest one.
        XCTAssertEqual(WebRadar.covering(latitude: 35.0, longitude: -20.0).count, 1)
    }

    // MARK: - Satellite

    func testSatelliteAsksForTheCurrentHourFirstThenStepsBack() throws {
        let slots = SatelliteSlot.candidates(at: try date("2027-01-01T01:40:00Z"))
        XCTAssertEqual(slots.map(\.file), ["202701010100_s93g.jpg", "202701010000_s93g.jpg",
                                           "202612312300_s93g.jpg", "202612312200_s93g.jpg"])
        XCTAssertEqual(slots.first?.time, try date("2027-01-01T01:00:00Z"))
    }

    // MARK: - Surface charts

    func testAfternoonPrefersTodaysAnalysisThenTheMidnightForecast() throws {
        let charts = SurfaceChart.candidates(at: try date("2027-01-01T15:00:00Z"))
        XCTAssertEqual(charts.map(\.file), ["2027010112+000_ww_gpx0a200.gif",
                                            "2026123112+012_ww_g1x0a212.gif",
                                            "2026123112+000_ww_gpx0a200.gif"])
        XCTAssertEqual(charts.map(\.isForecast), [false, true, false])
        XCTAssertEqual(charts[1].validTime, try date("2027-01-01T00:00:00Z"))
    }

    func testMorningShowsTheForecastForMidnight() throws {
        let charts = SurfaceChart.candidates(at: try date("2027-01-02T07:00:00Z"))
        XCTAssertEqual(charts.map(\.file), ["2027010112+012_ww_g1x0a212.gif",
                                            "2027010112+000_ww_gpx0a200.gif"])
        XCTAssertEqual(charts.first?.validTime, try date("2027-01-02T00:00:00Z"))
    }

    func testSurfaceSequenceCoversTwoDaysFromOneRun() throws {
        let run = try XCTUnwrap(SurfaceChart.runs(at: try date("2027-01-01T15:00:00Z")).first)
        let charts = SurfaceChart.sequence(run: run)
        XCTAssertEqual(charts.map(\.file), ["2027010112+000_ww_gpx0a200.gif",
                                            "2027010112+012_ww_g1x0a212.gif",
                                            "2027010112+024_ww_g1x0a2d1.gif",
                                            "2027010112+036_ww_g1x0a2c1.gif",
                                            "2027010112+048_ww_g1x0a2d2.gif"])
        XCTAssertEqual(charts.last?.validTime, try date("2027-01-03T12:00:00Z"))
        XCTAssertEqual(SurfaceChart.runs(at: try date("2027-01-01T07:00:00Z")),
                       [try date("2026-12-31T12:00:00Z")])
    }

    func testSatelliteHistoryIsTheLastDayOfOneChannel() throws {
        let slots = SatelliteSlot.history(at: try date("2027-01-01T01:40:00Z"), channel: .visible)
        XCTAssertEqual(slots.count, 24)
        XCTAssertEqual(slots.last?.file, "202701010100_s92g.jpg")
        XCTAssertEqual(slots.first?.file, "202612310200_s92g.jpg")
    }
}
