import XCTest
@testable import AuraKit

/// The keyless XML parser against REAL files captured from www.aemet.es on 2027-01-01 (Madrid, INE 28079),
/// stored byte for byte in their ISO-8859-15 encoding.
final class AEMETWebDecodeTests: XCTestCase {

    private func fixture(_ name: String) throws -> Data {
        let url = try XCTUnwrap(
            Bundle.module.url(forResource: name, withExtension: "xml", subdirectory: "Fixtures"),
            "missing fixture \(name).xml")
        return try Data(contentsOf: url)
    }

    private var utc: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }

    func testDailyFile() throws {
        let daily = try AEMETWebClient.parseDaily(fixture("web_diaria_28079"))
        XCTAssertEqual(daily.forecast.nombre, "Madrid")
        XCTAssertEqual(utc.dateComponents([.hour, .minute], from: daily.elaborado),
                       DateComponents(hour: 14, minute: 23))

        let days = daily.forecast.prediccion.dia
        XCTAssertEqual(days.count, 7)
        XCTAssertEqual(days[0].fecha, "2027-01-01")
        XCTAssertEqual(days[0].temperatura?.maxima, 10)
        XCTAssertEqual(days[0].temperatura?.minima, 4)
        XCTAssertEqual(days[0].humedadRelativa?.maxima, 95)
        XCTAssertEqual(daily.uvMax["2027-01-01"], 1)

        // Empty elements are missing data, not zero.
        XCTAssertNil(days[0].viento?.first?.velocidad)
        XCTAssertNil(days[0].probPrecipitacion?.first?.value)
        XCTAssertEqual(days[0].estadoCielo?.first?.value, "")

        let afternoon = try XCTUnwrap(days[0].viento?.first { $0.periodo == "12-24" })
        XCTAssertEqual(afternoon.velocidad, 15)
        XCTAssertEqual(afternoon.direccion, "O")

        // Later days carry one block with no `periodo`, as in the OpenData JSON.
        XCTAssertNil(days[4].estadoCielo?.first?.periodo)
        XCTAssertEqual(days[4].estadoCielo?.first?.value, "12")
        XCTAssertEqual(days[4].estadoCielo?.first?.descripcion, "Poco nuboso")
    }

    func testHourlyFile() throws {
        let hourly = try AEMETWebClient.parseHourly(fixture("web_horaria_28079"))
        let days = hourly.forecast.prediccion.dia
        XCTAssertEqual(days.count, 3)
        let day = days[0]
        XCTAssertEqual(day.orto, "08:37")
        XCTAssertEqual(day.ocaso, "17:59")

        XCTAssertEqual(day.temperatura.first { $0.periodo == "08" }?.value, "4")
        XCTAssertEqual(day.sensTermica?.first { $0.periodo == "08" }?.value, "0")
        XCTAssertEqual(day.humedadRelativa.first { $0.periodo == "08" }?.value, "74")
        XCTAssertEqual(day.estadoCielo.first?.value, "12n")
        XCTAssertEqual(day.estadoCielo.first?.descripcion, "Poco nuboso")
        XCTAssertEqual(day.probPrecipitacion.map(\.periodo), ["0713", "1319", "1901"])

        let wind = try XCTUnwrap(day.vientoAndRachaMax?.first { $0.periodo == "08" && $0.velocidad != nil })
        XCTAssertEqual(wind.direccion, ["O"])
        XCTAssertEqual(wind.velocidad, ["17"])
        XCTAssertEqual(day.vientoAndRachaMax?.first { $0.periodo == "08" && $0.value != nil }?.value, "27")
    }

    func testSnapshotBuiltFromWebFiles() throws {
        let daily = try AEMETWebClient.parseDaily(fixture("web_diaria_28079"))
        let hourly = try AEMETWebClient.parseHourly(fixture("web_horaria_28079"))
        let madrid = Location(ine: "28079", nombre: "Madrid", provincia: "Madrid",
                              latitude: 40.4, longitude: -3.7)
        // 14:30 UTC on the capture day, 15:30 in Madrid.
        let now = try XCTUnwrap(utc.date(from: DateComponents(year: 2027, month: 1, day: 1,
                                                              hour: 14, minute: 30)))
        let s = WeatherSnapshot.make(location: madrid, daily: daily.forecast, hourly: hourly.forecast,
                                     issued: daily.elaborado, now: now)

        // AEMET's production time must reach the snapshot: the footer and its reuse terms depend on it.
        XCTAssertEqual(s.issued, daily.elaborado)
        XCTAssertEqual(s.resolved(at: now).issued, daily.elaborado)

        XCTAssertEqual(s.tempMax, 10)
        XCTAssertEqual(s.tempMin, 4)
        XCTAssertEqual(s.days.count, 7)
        XCTAssertEqual(s.hours.first?.hour, 15)
        XCTAssertNotNil(s.currentTemp)
        XCTAssertNotNil(s.currentSky)
        XCTAssertNotNil(s.currentSkyText)
        XCTAssertNotNil(s.currentHumidity)
        XCTAssertNotNil(s.currentFeelsLike)
        XCTAssertNotNil(s.currentPrecipProb)
        XCTAssertNotNil(s.currentStormProb)
        XCTAssertNotNil(s.currentPrecipMm)
        XCTAssertNotNil(s.currentSnowMm)
        XCTAssertNotNil(s.windSpeed)
        XCTAssertNotNil(s.windDirection)
        XCTAssertNotNil(s.windGust)
    }

    /// Two CAP files from the Madrid archive of 2027-01-01, repacked: one amber for the Sierra (722801) and one
    /// green covering all three zones.
    func testWarningsArchive() throws {
        let url = try XCTUnwrap(Bundle.module.url(forResource: "web_avisos_72.tar", withExtension: "gz",
                                                  subdirectory: "Fixtures"))
        let alerts = try AEMETWebClient.parseAvisos(Data(contentsOf: url))
        XCTAssertEqual(Set(alerts.map(\.zona)), ["722801", "722802", "722803"])

        let now = try XCTUnwrap(utc.date(from: DateComponents(year: 2027, month: 1, day: 1, hour: 15)))
        // The city of Madrid must not be shown the Sierra's warning, which the province filter did.
        XCTAssertEqual(alerts.topActive(forProvince: "28", at: now)?.zona, "722801")
        XCTAssertNil(alerts.topActive(forZones: WarningZones.zones(forINE: "28079"), at: now))
        XCTAssertEqual(alerts.topActive(forZones: ["722801"], at: now)?.level, .amarillo)
    }

    func testTextForecasts() throws {
        let national = try AEMETWebClient.parseBulletin(fixture("web_boletin_nacional"), rootID: "esp1")
        XCTAssertTrue(national.texto.hasPrefix("El día de Año Nuevo"), national.texto)
        XCTAssertTrue(national.texto.contains("\n\n"), "paragraphs are kept apart")
        XCTAssertNotNil(national.fenomenoSignificativo)
        var madrid = Calendar(identifier: .gregorian)
        madrid.timeZone = try XCTUnwrap(TimeZone(identifier: "Europe/Madrid"))
        let day = try XCTUnwrap(national.validezInicio)
        XCTAssertEqual(madrid.dateComponents([.year, .month, .day], from: day),
                       DateComponents(year: 2027, month: 1, day: 1))

        let region = try AEMETWebClient.parseBulletin(fixture("web_boletin_madrid"), rootID: "mad")
        XCTAssertTrue(region.texto.hasPrefix("En la Sierra"), region.texto)
        XCTAssertEqual(region.fenomenoSignificativo?.hasPrefix("Heladas débiles"), true)

        let later = try AEMETWebClient.parseBulletin(fixture("web_boletin_nacional_d3"), rootID: "esp1")
        XCTAssertNil(later.fenomenoSignificativo)
        XCTAssertFalse(later.texto.isEmpty)
    }

    func testRejectsAnotherRegionsText() throws {
        XCTAssertThrowsError(try AEMETWebClient.parseBulletin(fixture("web_boletin_madrid"), rootID: "gal"))
        XCTAssertThrowsError(try AEMETWebClient.parseBulletin(Data("<html></html>".utf8), rootID: "mad"))
    }

    func testEveryCommunityHasATextPage() {
        for province in 1...52 {
            let comunidad = Comunidad.forProvincia(String(format: "%02d", province))
            XCTAssertNotNil(comunidad.flatMap { AEMETWebClient.regionPages[$0.code] }, "province \(province)")
        }
    }

    func testWarningZones() {
        XCTAssertEqual(WarningZones.zones(forINE: "28079"), ["722802"])
        XCTAssertEqual(WarningZones.zones(forINE: "08019"), ["690804", "690804C"])   // Barcelona, by the sea
        XCTAssertTrue(MunicipioDatabase.all.allSatisfy { !WarningZones.zones(forINE: $0.ine).isEmpty })
    }

    func testRejectsWhatIsNotAnArchive() {
        XCTAssertThrowsError(try AEMETWebClient.parseAvisos(Data("<html></html>".utf8)))
        XCTAssertThrowsError(try AEMETWebClient.parseAvisos(Data()))
    }

    func testRejectsWhatIsNotAForecastFile() {
        for body in ["<html><body>Error</body></html>", "<root><elaborado>2027-01-01T14:23:09</elaborado></root>", ""] {
            XCTAssertThrowsError(try AEMETWebClient.parseDaily(Data(body.utf8)), body)
            XCTAssertThrowsError(try AEMETWebClient.parseHourly(Data(body.utf8)), body)
        }
    }
}
