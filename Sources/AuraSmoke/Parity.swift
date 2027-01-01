import AuraKit
import Foundation

// Compares the keyless www.aemet.es forecast files with the OpenData products they would replace, both field by
// field and as the snapshot the app would draw.
//   AEMET_API_KEY=... swift run aura-smoke parity [ine ...]

/// An error description that can never carry a request URL, and with it a key sent as a query parameter.
func safeDescription(_ error: Error) -> String {
    switch error {
    case let e as AEMETClient.ClientError: return "OpenData \(e)"
    case let e as AEMETWebClient.ClientError: return "web \(e)"
    case let e as URLError: return "network error \(e.code.rawValue)"
    default: return String(describing: type(of: error))
    }
}

/// An OpenData payload with its `elaborado`, which the app's models do not decode.
private struct Stamped<Value: Decodable & Sendable>: Decodable, Sendable {
    let elaborado: String?
    let value: Value

    private enum Key: String, CodingKey { case elaborado }

    init(from decoder: Decoder) throws {
        elaborado = try decoder.container(keyedBy: Key.self).decodeIfPresent(String.self, forKey: .elaborado)
        value = try Value(from: decoder)
    }
}

/// Differences found, split into values that disagree and the known case of OpenData writing 0 where the XML
/// leaves the element empty.
private struct Report {
    var compared = 0
    var differences: [String] = []
    var zeroForEmpty: [String] = []

    mutating func check<T: Equatable>(_ label: String, _ openData: T?, _ web: T?) {
        compared += 1
        guard openData != web else { return }
        differences.append("\(label): OpenData \(openData.map { "\($0)" } ?? "nil"), web \(web.map { "\($0)" } ?? "nil")")
    }

    mutating func checkNumber(_ label: String, _ openData: Int?, _ web: Int?) {
        if openData == 0, web == nil {
            compared += 1
            zeroForEmpty.append(label)
        } else {
            check(label, openData, web)
        }
    }

    mutating func checkKeyed(_ label: String, _ openData: [String: String], _ web: [String: String]) {
        for key in Set(openData.keys).union(web.keys).sorted() {
            check("\(label)[\(key)]", openData[key], web[key])
        }
    }
}

private func keyed<T>(_ items: [T], _ pair: (T) -> (String, String)?) -> [String: String] {
    Dictionary(items.compactMap(pair), uniquingKeysWith: { a, _ in a })
}

private func compareDaily(_ a: MunicipioForecast, _ b: MunicipioForecast, into r: inout Report) {
    let web = Dictionary(b.prediccion.dia.map { (String($0.fecha.prefix(10)), $0) }, uniquingKeysWith: { x, _ in x })
    r.check("daily day count", a.prediccion.dia.count, b.prediccion.dia.count)
    for day in a.prediccion.dia {
        let date = String(day.fecha.prefix(10))
        guard let other = web[date] else { r.differences.append("daily \(date): missing on the web"); continue }
        r.check("\(date) tempMax", day.temperatura?.maxima, other.temperatura?.maxima)
        r.check("\(date) tempMin", day.temperatura?.minima, other.temperatura?.minima)
        r.check("\(date) humidityMax", day.humedadRelativa?.maxima, other.humedadRelativa?.maxima)
        r.check("\(date) humidityMin", day.humedadRelativa?.minima, other.humedadRelativa?.minima)
        r.checkKeyed("\(date) sky",
                     keyed(day.estadoCielo ?? []) { ($0.periodo ?? "-", "\($0.value) \($0.descripcion ?? "")") },
                     keyed(other.estadoCielo ?? []) { ($0.periodo ?? "-", "\($0.value) \($0.descripcion ?? "")") })
        r.checkKeyed("\(date) windDirection",
                     keyed(day.viento ?? []) { ($0.periodo ?? "-", $0.direccion ?? "") },
                     keyed(other.viento ?? []) { ($0.periodo ?? "-", $0.direccion ?? "") })
        for block in day.viento ?? [] {
            r.checkNumber("\(date) windSpeed[\(block.periodo ?? "-")]", block.velocidad,
                          other.viento?.first { $0.periodo == block.periodo }?.velocidad)
        }
        for block in day.probPrecipitacion ?? [] {
            r.checkNumber("\(date) rainProbability[\(block.periodo ?? "-")]", block.value,
                          other.probPrecipitacion?.first { $0.periodo == block.periodo }?.value)
        }
    }
}

private func compareHourly(_ a: MunicipioHourly, _ b: MunicipioHourly, into r: inout Report) {
    let web = Dictionary(b.prediccion.dia.map { (String($0.fecha.prefix(10)), $0) }, uniquingKeysWith: { x, _ in x })
    r.check("hourly day count", a.prediccion.dia.count, b.prediccion.dia.count)
    func values(_ list: [MunicipioHourly.HourValue]?) -> [String: String] {
        keyed(list ?? []) { $0.value.isEmpty ? nil : ($0.periodo, $0.value) }
    }
    for day in a.prediccion.dia {
        let date = String(day.fecha.prefix(10))
        guard let other = web[date] else { r.differences.append("hourly \(date): missing on the web"); continue }
        r.checkKeyed("\(date) temperature", values(day.temperatura), values(other.temperatura))
        r.checkKeyed("\(date) feelsLike", values(day.sensTermica), values(other.sensTermica))
        r.checkKeyed("\(date) humidity", values(day.humedadRelativa), values(other.humedadRelativa))
        r.checkKeyed("\(date) rainMm", values(day.precipitacion), values(other.precipitacion))
        r.checkKeyed("\(date) snowMm", values(day.nieve), values(other.nieve))
        r.checkKeyed("\(date) rainProbability", values(day.probPrecipitacion), values(other.probPrecipitacion))
        r.checkKeyed("\(date) stormProbability", values(day.probTormenta), values(other.probTormenta))
        r.checkKeyed("\(date) snowProbability", values(day.probNieve), values(other.probNieve))
        r.checkKeyed("\(date) sky",
                     keyed(day.estadoCielo) { ($0.periodo, "\($0.value) \($0.descripcion ?? "")") },
                     keyed(other.estadoCielo) { ($0.periodo, "\($0.value) \($0.descripcion ?? "")") })
        func wind(_ list: [MunicipioHourly.WindValue]?) -> [String: String] {
            keyed(list ?? []) { w in
                w.velocidad?.first.map { (w.periodo, "\(w.direccion?.first ?? "") \($0)") }
            }
        }
        func gust(_ list: [MunicipioHourly.WindValue]?) -> [String: String] {
            keyed(list ?? []) { w in
                guard w.velocidad == nil, let v = w.value, !v.isEmpty else { return nil }
                return (w.periodo, v)
            }
        }
        r.checkKeyed("\(date) wind", wind(day.vientoAndRachaMax), wind(other.vientoAndRachaMax))
        r.checkKeyed("\(date) gust", gust(day.vientoAndRachaMax), gust(other.vientoAndRachaMax))
    }
}

private func compareSnapshots(_ a: WeatherSnapshot, _ b: WeatherSnapshot, into r: inout Report) {
    r.check("shown tempMax", a.tempMax, b.tempMax)
    r.check("shown tempMin", a.tempMin, b.tempMin)
    r.check("shown humidityMax", a.humedadMax, b.humedadMax)
    r.check("shown currentTemp", a.currentTemp, b.currentTemp)
    r.check("shown currentSky", a.currentSky, b.currentSky)
    r.check("shown currentSkyText", a.currentSkyText, b.currentSkyText)
    r.check("shown currentHumidity", a.currentHumidity, b.currentHumidity)
    r.check("shown currentRainProbability", a.currentPrecipProb, b.currentPrecipProb)
    r.check("shown currentRainMm", a.currentPrecipMm, b.currentPrecipMm)
    r.check("shown currentSnowMm", a.currentSnowMm, b.currentSnowMm)
    r.check("shown currentFeelsLike", a.currentFeelsLike, b.currentFeelsLike)
    r.check("shown currentStormProbability", a.currentStormProb, b.currentStormProb)
    r.check("shown windSpeed", a.windSpeed, b.windSpeed)
    r.check("shown windDirection", a.windDirection, b.windDirection)
    r.check("shown windGust", a.windGust, b.windGust)
    r.check("shown hour count", a.hours.count, b.hours.count)
    for (x, y) in zip(a.hours, b.hours) { r.check("shown hour \(x.hour)h", x, y) }
    r.check("shown day count", a.days.count, b.days.count)
    for (x, y) in zip(a.days, b.days) {
        let day = x.date.formatted(.iso8601.year().month().day())
        r.check("shown day \(day) min", x.min, y.min)
        r.check("shown day \(day) max", x.max, y.max)
        r.check("shown day \(day) sky", x.sky, y.sky)
        r.checkNumber("shown day \(day) windSpeed", x.windSpeed, y.windSpeed)
        r.check("shown day \(day) rainProbability", x.probPrecip, y.probPrecip)
    }
}

/// Returns false when any place could not be compared or any value disagreed.
func runParity(client: AEMETClient, ines: [String]) async -> Bool {
    let web = AEMETWebClient()
    let places = ines.isEmpty ? ["28079", "08019", "35016", "51001", "44001", "48020"] : ines
    let uvi: [UVIForecast.City]
    do { uvi = try await client.uviCities(dia: 0) }
    catch { print("UV product unavailable: \(safeDescription(error))"); uvi = [] }

    var clean = true
    for ine in places {
        guard let location = MunicipioDatabase.all.first(where: { $0.ine == ine }) else {
            print("\(ine): not in the municipality catalogue"); clean = false; continue
        }
        do {
            // The web files first, so the parser is still exercised while OpenData is failing.
            let webDaily = try await web.municipioDiaria(ine)
            let webHourly = try await web.municipioHoraria(ine)
            let shown = WeatherSnapshot.make(location: location, daily: webDaily.forecast, hourly: webHourly.forecast,
                                             timeZone: location.timeZone)
            print("\(ine) \(location.nombre): web ok, \(shown.days.count) days, \(shown.hours.count) hours, "
                  + "now \(shown.currentTemp.map { "\($0)°" } ?? "—") \(shown.currentSkyText ?? "?")")
            let openDaily = try await client.fetch("/prediccion/especifica/municipio/diaria/\(ine)",
                                                   as: [Stamped<MunicipioForecast>].self)
            let openHourly = try await client.fetch("/prediccion/especifica/municipio/horaria/\(ine)",
                                                    as: [Stamped<MunicipioHourly>].self)
            guard let daily = openDaily.first, let hourly = openHourly.first else {
                print("\(ine) \(location.nombre): OpenData returned an empty array"); clean = false; continue
            }

            var report = Report()
            compareDaily(daily.value, webDaily.forecast, into: &report)
            compareHourly(hourly.value, webHourly.forecast, into: &report)
            let now = Date()
            compareSnapshots(
                WeatherSnapshot.make(location: location, daily: daily.value, hourly: hourly.value,
                                     timeZone: location.timeZone, now: now),
                WeatherSnapshot.make(location: location, daily: webDaily.forecast, hourly: webHourly.forecast,
                                     timeZone: location.timeZone, now: now),
                into: &report)
            if let city = uvi.first(where: { $0.id == ine }) {
                let today = String(webDaily.forecast.prediccion.dia.first?.fecha.prefix(10) ?? "")
                report.check("UV \(today)", Int(city.uv), webDaily.uvMax[today])
            }

            let stamp = webDaily.elaborado.formatted(.iso8601)
            print("  elaborado OpenData \(daily.elaborado ?? "?"), web \(stamp)")
            print("  \(report.compared) compared, \(report.differences.count) differ, \(report.zeroForEmpty.count) are OpenData 0 for an empty element")
            for line in report.differences.prefix(15) { print("    \(line)") }
            if report.differences.count > 15 { print("    … \(report.differences.count - 15) more") }
            if !report.zeroForEmpty.isEmpty { print("    empty elements: \(report.zeroForEmpty.prefix(4).joined(separator: ", "))") }
            if !report.differences.isEmpty { clean = false }
        } catch {
            print("\(ine) \(location.nombre): \(safeDescription(error))"); clean = false
        }
        // The web host asks automated clients to go slowly.
        try? await Task.sleep(for: .seconds(2))
    }
    return clean
}
