import Foundation

// Beach forecasts and coastal marine bulletins from www.aemet.es. Neither needs an API key. Both are the
// website's own files, so every reader here fails softly.

// MARK: - Beaches

/// One of the beaches AEMET forecasts, from the table bundled by `scripts/build_beaches.py`.
public struct Beach: Sendable, Hashable, Identifiable {
    public let id: String
    public let name: String
    /// The INE code of its municipality.
    public let ine: String

    public static let all: [Beach] = {
        guard let url = Bundle.module.url(forResource: "playas", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let rows = try? JSONDecoder().decode([Row].self, from: data)
        else { return [] }
        return rows.map(\.beach)
    }()

    /// A row of the table: id, name, INE code and the position, which only the warning zones script reads.
    private struct Row: Decodable {
        let beach: Beach
        init(from decoder: Decoder) throws {
            var values = try decoder.unkeyedContainer()
            let id = try values.decode(String.self)
            let name = try values.decode(String.self)
            beach = Beach(id: id, name: name, ine: try values.decode(String.self))
        }
    }

    /// The beaches of a town. None for an inland one: there is no "nearest beach" guess.
    public static func of(ine: String) -> [Beach] {
        all.filter { $0.ine == ine }
    }
}

/// AEMET's forecast for a beach: today and the next two days, each by morning and afternoon. The words are
/// the ones AEMET publishes, in Spanish.
public struct BeachForecast: Codable, Sendable, Equatable {
    public struct Half: Codable, Sendable, Equatable {
        public let sky: String?
        public let wind: String?
        public let waves: String?
    }

    public struct Day: Codable, Sendable, Equatable, Identifiable {
        public let date: Date
        public let morning: Half
        public let afternoon: Half
        public let maxTemp: Int?
        /// How warm it feels, as a word.
        public let sensation: String?
        public let waterTemp: Int?
        public let uvMax: Int?

        public var id: Date { date }
    }

    public let days: [Day]

    /// The days from today on: a forecast kept from yesterday loses its first one.
    public func upcoming(from now: Date = Date()) -> [Day] {
        let today = Self.calendar.startOfDay(for: now)
        return days.filter { $0.date >= today }
    }

    static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Madrid") ?? .current
        return calendar
    }

    static func parse(_ data: Data) throws -> BeachForecast {
        guard let forecast = XMLNode.parse(data)?.child("prediccion") else {
            throw AEMETWebClient.ClientError.decoding("beach file without <prediccion>")
        }
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd"

        let days = forecast.children("dia").compactMap { day -> Day? in
            guard let date = day.attributes["fecha"].flatMap({ formatter.date(from: $0) }) else { return nil }
            func word(_ element: String, _ attribute: String) -> String? {
                let text = day.child(element)?.attributes[attribute]?.trimmingCharacters(in: .whitespaces)
                return text?.isEmpty == false ? text : nil
            }
            func number(_ element: String) -> Int? { word(element, "valor1").flatMap(Int.init) }
            func half(_ suffix: String) -> Half {
                Half(sky: word("estado_cielo", "descripcion\(suffix)"),
                     wind: word("viento", "descripcion\(suffix)"),
                     waves: word("oleaje", "descripcion\(suffix)"))
            }
            return Day(date: date, morning: half("1"), afternoon: half("2"), maxTemp: number("t_maxima"),
                       sensation: word("s_termica", "descripcion1"), waterTemp: number("t_agua"),
                       uvMax: number("uv_max"))
        }
        guard !days.isEmpty else { throw AEMETWebClient.ClientError.decoding("beach file without days") }
        return BeachForecast(days: days)
    }
}

// MARK: - Coastal bulletin

/// One of the eight coasts AEMET writes a marine bulletin for. The raw value is the number in the file name.
public enum Coast: Int, Sendable, CaseIterable {
    case galicia = 40, cantabrico, atlanticoSur, canarias, balears, cataluna, levante, mediterraneoSur

    /// The coast a town is on, or nil for an inland one: a town is coastal when it has a coastal warning zone.
    public static func of(ine: String) -> Coast? {
        guard WarningZones.zones(forINE: ine).contains(where: { $0.hasSuffix("C") }) else { return nil }
        switch ine.prefix(2) {
        case "15", "27", "36": return .galicia
        case "33", "39", "48", "20": return .cantabrico
        case "21", "11", "51": return .atlanticoSur
        case "35", "38": return .canarias
        case "07": return .balears
        case "08", "17", "43": return .cataluna
        case "46", "12", "03", "30": return .levante
        case "29", "18", "04", "52": return .mediterraneoSur
        default: return nil
        }
    }
}

/// The marine bulletin of a coast, in Spanish as AEMET writes it.
public struct CoastalBulletin: Codable, Sendable, Equatable {
    public struct Zone: Codable, Sendable, Equatable, Identifiable {
        public let name: String
        public let text: String

        public var id: String { name }
    }

    public let title: String
    public let validUntil: Date?
    public let warning: String?
    /// The general weather situation.
    public let situation: String?
    public let zones: [Zone]
    /// What is expected the day after.
    public let trend: String?

    /// Whether the period it forecasts is over.
    public func hasEnded(at now: Date = Date()) -> Bool {
        validUntil.map { $0 < now } ?? false
    }

    static func parse(_ data: Data) throws -> CoastalBulletin {
        guard let root = XMLNode.parse(data), let forecast = root.child("prediccion") else {
            throw AEMETWebClient.ClientError.decoding("coastal bulletin without <prediccion>")
        }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.dateFormat = "yyyy-MM-dd'T'HH:mm:ss"

        func clean(_ node: XMLNode?) -> String? {
            let lines = (node?.text ?? "").components(separatedBy: .newlines)
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
            return lines.isEmpty ? nil : lines.joined(separator: "\n")
        }
        let zones = forecast.children("zona").flatMap { zone -> [Zone] in
            zone.children("subzona").compactMap { part in
                guard let name = part.attributes["nombre"], let text = clean(part.child("texto")) else { return nil }
                return Zone(name: name, text: text)
            }
        }
        guard !zones.isEmpty else { throw AEMETWebClient.ClientError.decoding("coastal bulletin without zones") }
        return CoastalBulletin(
            title: root.attributes["nombre"] ?? "",
            validUntil: forecast.child("fin").flatMap { formatter.date(from: $0.text) },
            warning: clean(root.child("aviso")?.child("texto")),
            situation: clean(root.child("situacion")?.child("texto")),
            zones: zones,
            trend: clean(root.child("tendencia")?.child("texto")))
    }
}

// MARK: - Requests

extension AEMETWebClient {
    public func beachForecast(_ beach: Beach) async throws -> BeachForecast {
        guard beach.id.allSatisfy({ $0.isASCII && $0.isNumber }) else { throw ClientError.invalidParameter(beach.id) }
        return try BeachForecast.parse(await data("\(Self.host)/xml/playas/play_v2_\(beach.id).xml"))
    }

    public func coastalBulletin(_ coast: Coast) async throws -> CoastalBulletin {
        try CoastalBulletin.parse(await data("\(Self.host)/xml/maritima/FQXX\(coast.rawValue)MM.xml"))
    }
}
