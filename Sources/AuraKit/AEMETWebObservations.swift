import Foundation

// Station readings, radar frames and surface charts from www.aemet.es, none of which need an API key.
// These are the website's own files and endpoints: undocumented, so every reader here fails softly.

// MARK: - Weather stations

/// One station of AEMET's network, from the table bundled by `scripts/build_stations.py`.
public struct WeatherStation: Sendable, Hashable {
    public let idema: String
    public let name: String
    public let latitude: Double
    public let longitude: Double

    public static let all: [WeatherStation] = {
        struct Row: Decodable {
            let station: WeatherStation
            init(from decoder: Decoder) throws {
                var values = try decoder.unkeyedContainer()
                let idema = try values.decode(String.self)
                let name = try values.decode(String.self)
                station = WeatherStation(idema: idema, name: name,
                                         latitude: try values.decode(Double.self),
                                         longitude: try values.decode(Double.self))
            }
        }
        guard let url = Bundle.module.url(forResource: "stations", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let rows = try? JSONDecoder().decode([Row].self, from: data)
        else { return [] }
        return rows.map(\.station)
    }()

    /// The closest stations within the radius a reading is representative for, closest first. More than one
    /// because a station can stop reporting while staying in the table.
    public static func nearest(toLatitude latitude: Double, longitude: Double, limit: Int = 3,
                               maxDistanceKm: Double = StationObservation.nearestStationKm) -> [WeatherStation] {
        all.map { ($0, greatCircleKm(latitude, longitude, $0.latitude, $0.longitude)) }
            .filter { $0.1 <= maxDistanceKm }
            .sorted { $0.1 < $1.1 }
            .prefix(limit)
            .map(\.0)
    }
}

// MARK: - Radar

/// A radar as the website names it. Each frame covers about 240 km around the site.
public struct WebRadar: Sendable, Hashable {
    public let code: String
    public let name: String
    public let latitude: Double
    public let longitude: Double

    public static let rangeKm = 240.0

    public static let all: [WebRadar] = [
        WebRadar(code: "CCD", name: "A Coruña", latitude: 43.17, longitude: -8.53),
        WebRadar(code: "NJR", name: "Almería", latitude: 36.83, longitude: -2.08),
        WebRadar(code: "SLS", name: "Asturias", latitude: 43.46, longitude: -6.30),
        WebRadar(code: "GLD", name: "Barcelona", latitude: 41.41, longitude: 1.88),
        WebRadar(code: "SSE", name: "Bizkaia", latitude: 43.39, longitude: -2.84),
        WebRadar(code: "SFT", name: "Cáceres", latitude: 39.43, longitude: -6.29),
        WebRadar(code: "CAN", name: "Canarias", latitude: 28.15, longitude: -16.19),
        WebRadar(code: "AMG", name: "Ciudad Real", latitude: 38.95, longitude: -3.75),
        WebRadar(code: "LLM", name: "Illes Balears", latitude: 39.38, longitude: 2.79),
        WebRadar(code: "TJV", name: "Madrid", latitude: 40.18, longitude: -3.71),
        WebRadar(code: "AHR", name: "Málaga", latitude: 36.61, longitude: -4.66),
        WebRadar(code: "FTN", name: "Murcia", latitude: 38.26, longitude: -1.19),
        WebRadar(code: "ATP", name: "Palencia", latitude: 42.00, longitude: -4.60),
        WebRadar(code: "GRM", name: "Salamanca", latitude: 41.01, longitude: -6.48),
        WebRadar(code: "CLG", name: "Sevilla", latitude: 37.69, longitude: -6.33),
        WebRadar(code: "CLL", name: "València", latitude: 39.18, longitude: -0.25),
        WebRadar(code: "PDG", name: "Zaragoza", latitude: 41.73, longitude: -0.55),
    ]

    /// The radars that reach a location, closest first, so one that is off the air can be passed over. A
    /// location out of every radar's reach gets the closest one.
    public static func covering(latitude: Double, longitude: Double) -> [WebRadar] {
        let byDistance = all.map { ($0, greatCircleKm(latitude, longitude, $0.latitude, $0.longitude)) }
            .sorted { $0.1 < $1.1 }
        let covering = byDistance.filter { $0.1 <= rangeKm }
        return (covering.isEmpty ? Array(byDistance.prefix(1)) : covering).map(\.0)
    }
}

/// One published radar image: which radar, when it was measured and the file to ask for.
public struct RadarFrameRef: Sendable, Hashable {
    public let radar: String
    public let time: Date
    public let file: String
}

/// The area a radar image covers, in degrees. The image itself is in Web Mercator.
public struct RadarBounds: Sendable, Hashable {
    public let west: Double
    public let south: Double
    public let east: Double
    public let north: Double

    public init(west: Double, south: Double, east: Double, north: Double) {
        self.west = west; self.south = south; self.east = east; self.north = north
    }
}

// MARK: - Satellite

/// The satellite pictures AEMET publishes. The raw value is the product code in the file name.
public enum SatelliteChannel: String, Sendable, CaseIterable, Identifiable {
    case infrared = "s93g"
    case visible = "s92g"
    case airMasses = "s91g"

    /// Where the reader's choice is kept.
    public static let storageKey = "satelliteChannel"

    public var id: String { rawValue }

    public var title: String { auraString("satellite.channel.\(key)") }

    /// One line on what the colours or shades mean.
    public var note: String { auraString("satellite.channel.\(key).note") }

    private var key: String {
        switch self {
        case .infrared: return "infrared"
        case .visible: return "visible"
        case .airMasses: return "airMasses"
        }
    }
}

/// One hourly satellite picture (EUMETSAT, published by AEMET).
public struct SatelliteSlot: Sendable, Hashable {
    public let time: Date
    public let file: String

    /// The picture of the current hour and the three before it, newest first: the latest hours take a while
    /// to be published.
    public static func candidates(at date: Date = Date(),
                                  channel: SatelliteChannel = .infrared) -> [SatelliteSlot] {
        slots(back: 0...3, from: date, channel: channel)
    }

    /// Every hour of the last day, oldest first. The visible channel has no night pictures, so some of these
    /// are not published.
    public static func history(at date: Date = Date(),
                               channel: SatelliteChannel = .infrared) -> [SatelliteSlot] {
        slots(back: 0...23, from: date, channel: channel).reversed()
    }

    private static func slots(back hours: ClosedRange<Int>, from date: Date,
                              channel: SatelliteChannel) -> [SatelliteSlot] {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .current
        let hour = Date(timeIntervalSince1970: (date.timeIntervalSince1970 / 3600).rounded(.down) * 3600)
        return hours.map { back in
            let time = hour.addingTimeInterval(Double(-back) * 3600)
            let parts = calendar.dateComponents([.year, .month, .day, .hour], from: time)
            let stamp = String(format: "%04d%02d%02d%02d00", parts.year ?? 0, parts.month ?? 0,
                               parts.day ?? 0, parts.hour ?? 0)
            return SatelliteSlot(time: time, file: "\(stamp)_\(channel.rawValue).jpg")
        }
    }
}

// MARK: - Surface charts

/// One chart of AEMET's 12 UTC run: the analysis itself (valid 12 UTC) or a forecast from it, 12 to 48 hours
/// ahead. There is no 00 UTC analysis on the website.
public struct SurfaceChart: Sendable, Hashable {
    public let validTime: Date
    public let isForecast: Bool
    public let file: String

    /// Hours after the run, with the end of the file name the website gives each.
    private static let leads: [(hours: Int, suffix: String)] = [
        (0, "ww_gpx0a200"), (12, "ww_g1x0a212"), (24, "ww_g1x0a2d1"), (36, "ww_g1x0a2c1"), (48, "ww_g1x0a2d2"),
    ]

    private static var utc: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .current
        return calendar
    }

    private static func chart(run: Date, lead: Int, suffix: String) -> SurfaceChart {
        let parts = utc.dateComponents([.year, .month, .day, .hour], from: run)
        let stamp = String(format: "%04d%02d%02d%02d", parts.year ?? 0, parts.month ?? 0,
                           parts.day ?? 0, parts.hour ?? 0)
        return SurfaceChart(validTime: run.addingTimeInterval(Double(lead) * 3600), isForecast: lead > 0,
                            file: "\(stamp)+\(String(format: "%03d", lead))_\(suffix).gif")
    }

    /// The 12 UTC runs that may be on the website at `date`, newest first. Today's is published a couple of
    /// hours after 12 UTC, so the previous one covers the gap.
    public static func runs(at date: Date = Date()) -> [Date] {
        let noon = utc.startOfDay(for: date).addingTimeInterval(12 * 3600)
        let yesterdayNoon = noon.addingTimeInterval(-24 * 3600)
        return date >= noon ? [noon, yesterdayNoon] : [yesterdayNoon]
    }

    /// The analysis of a run and its four forecasts, in time order.
    public static func sequence(run: Date) -> [SurfaceChart] {
        leads.map { chart(run: run, lead: $0.hours, suffix: $0.suffix) }
    }

    /// Charts worth showing at `date`, best first: the newest valid time that is not in the future.
    public static func candidates(at date: Date = Date()) -> [SurfaceChart] {
        let runs = runs(at: date)
        let previous = sequence(run: runs[runs.count - 1])
        var result = [previous[1], previous[0]]   // the 00 UTC forecast, then yesterday's analysis
        if runs.count > 1 { result.insert(sequence(run: runs[0])[0], at: 0) }
        return result
    }
}

// MARK: - Requests

extension AEMETWebClient {
    /// The station's newest reading that carries a temperature and is still recent, or nil.
    public func latestReading(at station: WeatherStation, now: Date = Date()) async throws -> StationObservation? {
        guard station.idema.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) }) else {
            throw ClientError.invalidParameter(station.idema)
        }
        let body = try await data("\(Self.host)/es/api-eltiempo/udat/tablas-graficas/horario/9/\(station.idema)")
        return try Self.parseStation(body, station: station)
            .filter { $0.ta != nil && $0.timestamp.map { now.timeIntervalSince($0) <= StationObservation.observationMaxAge } == true }
            .max { ($0.timestamp ?? .distantPast) < ($1.timestamp ?? .distantPast) }
    }

    /// The newest reading of the closest station that has one, or nil when none is near enough. Throws only
    /// when the website itself fails; a station it does not serve is passed over.
    public func nearestReading(latitude: Double, longitude: Double,
                               now: Date = Date()) async throws -> StationObservation? {
        for station in WeatherStation.nearest(toLatitude: latitude, longitude: longitude) {
            do {
                if let reading = try await latestReading(at: station, now: now) { return reading }
            } catch ClientError.http(404) { continue }
        }
        return nil
    }

    static func parseStation(_ data: Data, station: WeatherStation) throws -> [StationObservation] {
        guard let node = XMLNode.parse(data)?.child("estacion") else {
            throw ClientError.decoding("station file without <estacion>")
        }
        return node.children("periodo").compactMap { period in
            guard let utc = period.attributes["utc"] else { return nil }
            func value(_ name: String) -> Double? { period.child(name).flatMap { Double($0.text) } }
            return StationObservation(
                idema: station.idema, ubi: station.name,
                lat: station.latitude, lon: station.longitude,
                ta: value("temperatura"), hr: value("humedad"), fint: utc + "+0000",
                // The website gives km/h; the shared reading expects AEMET's m/s.
                vv: value("vel_viento").map { $0 / 3.6 },
                dv: period.child("dir_viento").flatMap { degrees(forCompass: $0.text) },
                pres: value("presion"), prec: value("precipitacion"))
        }
    }

    /// Compass letters to degrees. The files use both English and Spanish west ("W" and "O").
    static func degrees(forCompass text: String) -> Double? {
        let points = ["N", "NE", "E", "SE", "S", "SW", "W", "NW"]
        let normalized = text.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
            .replacingOccurrences(of: "O", with: "W")
        return points.firstIndex(of: normalized).map { Double($0) * 45 }
    }

    /// The newest frame of every radar that is currently publishing.
    public func radarFrames() async throws -> [String: RadarFrameRef] {
        try await radarTimeline().compactMapValues(\.last)
    }

    /// The recent frames of every radar (about four hours, one every ten minutes), oldest first.
    public func radarTimeline() async throws -> [String: [RadarFrameRef]] {
        // The radar named in the path does not narrow the answer: it lists all of them.
        try Self.parseRadarTimeline(await data("\(Self.host)/es/api-eltiempo/radar/timeline/PPI/TJV"))
    }

    public func radarBounds(_ frame: RadarFrameRef) async throws -> RadarBounds {
        try Self.parseRadarBounds(await data("\(Self.host)/es/api-eltiempo/radar/bounds-radar/PPI/\(Self.checked(frame.file))"))
    }

    public func radarImage(_ frame: RadarFrameRef) async throws -> Data {
        let body = try await data("\(Self.host)/es/api-eltiempo/radar/imagen-radar/PPI/\(Self.checked(frame.file))")
        guard body.starts(with: [0x89, 0x50, 0x4E, 0x47]) else { throw ClientError.decoding("radar frame is not a PNG") }
        return body
    }

    /// File names come from the server's own listing, so only plain ones are put back into an address.
    private static func checked(_ file: String) throws -> String {
        guard !file.contains(".."),
              file.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "." || $0 == "_") })
        else { throw ClientError.invalidParameter(file) }
        return file
    }

    static func parseRadarTimeline(_ data: Data) throws -> [String: [RadarFrameRef]] {
        struct Product: Decodable {
            struct Element: Decodable {
                let radar: String
                let time: String
                let file: String
                enum CodingKeys: String, CodingKey {
                    case radar = "Nombre radar", time = "Fecha", file = "Nombre fichero"
                }
            }
            let elements: [Element]
            enum CodingKeys: String, CodingKey { case elements = "Elementos" }
        }
        let formatter = ISO8601DateFormatter()
        var frames: [String: [Date: RadarFrameRef]] = [:]
        for element in try JSONDecoder().decode([Product].self, from: data).flatMap(\.elements) {
            guard let time = formatter.date(from: element.time) else { continue }
            frames[element.radar, default: [:]][time] =
                RadarFrameRef(radar: element.radar, time: time, file: element.file)
        }
        return frames.mapValues { $0.values.sorted { $0.time < $1.time } }
    }

    static func parseRadarBounds(_ data: Data) throws -> RadarBounds {
        let corners = try JSONDecoder().decode([[Double]].self, from: data).filter { $0.count == 2 }
        let longitudes = corners.map { $0[0] }, latitudes = corners.map { $0[1] }
        guard let west = longitudes.min(), let east = longitudes.max(),
              let south = latitudes.min(), let north = latitudes.max(), west < east, south < north
        else { throw ClientError.decoding("radar bounds") }
        return RadarBounds(west: west, south: south, east: east, north: north)
    }

    public func satelliteImage(_ slot: SatelliteSlot) async throws -> Data {
        let body = try await data("\(Self.host)/imagenes_d/eltiempo/observacion/satelite/\(slot.file)")
        guard body.starts(with: [0xFF, 0xD8, 0xFF]) else { throw ClientError.decoding("satellite frame is not a JPEG") }
        return body
    }

    public func surfaceChart(_ chart: SurfaceChart) async throws -> Data {
        let name = chart.file.replacingOccurrences(of: "+", with: "%2B")
        let body = try await data("\(Self.host)/imagenes_d/eltiempo/prediccion/mapa_frentes/\(name)")
        guard body.starts(with: Array("GIF8".utf8)) else { throw ClientError.decoding("surface chart is not a GIF") }
        return body
    }
}
