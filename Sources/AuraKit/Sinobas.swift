import Foundation

// AEMET's Sinobas: reports of singular weather (tornadoes, downbursts, large hail and the like) sent in by the
// public. Read from the same request the public map at sinobas.aemet.es makes. No key, and nothing about the
// reader goes with it. The reporter's name, group and photos are in the reply and are deliberately not read.

public struct SingularReport: Codable, Sendable, Identifiable, Equatable {
    /// AEMET's thirteen phenomena, numbered as the reply numbers them.
    public enum Phenomenon: Int, Codable, Sendable, CaseIterable {
        case tornado, gustnado, dustDevil, funnelCloud, downburst, heatBurst, downslopeWind, hail,
             torrentialRain, snowfall, avalanche, freezingRain, sea

        public var symbol: String {
            switch self {
            case .tornado, .gustnado, .funnelCloud: "tornado"
            case .dustDevil:      "sun.dust.fill"
            case .downburst:      "wind"
            case .heatBurst:      "thermometer.sun.fill"
            case .downslopeWind:  "mountain.2.fill"
            case .hail:           "cloud.hail.fill"
            case .torrentialRain: "cloud.heavyrain.fill"
            case .snowfall:       "cloud.snow.fill"
            case .avalanche:      "snowflake"
            case .freezingRain:   "cloud.sleet.fill"
            case .sea:            "water.waves"
            }
        }
    }

    public let id: Int
    /// Noon in Madrid on the day it happened.
    public let day: Date
    /// The time of day as sent, without a time zone. Empty when not given.
    public let time: String
    public let town: String
    public let province: String
    /// The reply's number; see `phenomenon`.
    public let kind: Int
    /// AEMET's grade of how likely the report is, as sent ("Alta", "No Validado" ...).
    public let reliability: String
    /// Rounded to about a kilometre. Nil when the report has no position.
    public let latitude: Double?
    public let longitude: Double?
    /// What the reporter wrote, as sent.
    public let text: String

    public var phenomenon: Phenomenon? { Phenomenon(rawValue: kind) }

    /// The report on AEMET's own site.
    public var page: URL { URL(string: "\(SinobasClient.host)/index.php?pag=detal&rep=\(id)")! }
}

public struct SinobasClient: Sendable {
    public static let host = "https://sinobas.aemet.es"

    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 15
        // A cap on the whole exchange, so a server that answers in dribbles cannot keep the screen waiting.
        config.timeoutIntervalForResource = 40
        return URLSession(configuration: config)
    }()

    public init() {}

    /// Every report of the twelve months up to `now`, newest first.
    public func reports(until now: Date = Date()) async throws -> [SingularReport] {
        var request = URLRequest(url: URL(string: "\(Self.host)/coge_marcas.php")!)
        request.httpMethod = "POST"
        request.timeoutInterval = 15
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = Data(Self.form(until: now).utf8)
        let (data, response) = try await Self.session.data(for: request)
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard code == 200 else { throw AEMETWebClient.ClientError.http(code) }
        return try Self.parse(data)
    }

    /// The public map's filter form with everything ticked.
    static func form(until now: Date) -> String {
        let formatter = madridFormatter("dd-MM-yyyy")
        let start = Calendar(identifier: .gregorian).date(byAdding: .year, value: -1, to: now) ?? now
        var fields = ["tipo_form=basico", "busca_fen=", "busca_efe=", "buscar="]
        fields += SingularReport.Phenomenon.allCases.map { "type_event_\($0.rawValue)=\(1 << $0.rawValue)" }
        fields += (0..<5).map { "fiabilidad_\($0)=\(1 << $0)" }
        fields += ["fecha_ini=\(formatter.string(from: start))", "fecha_fin=\(formatter.string(from: now))"]
        return fields.joined(separator: "&")
    }

    static func parse(_ data: Data) throws -> [SingularReport] {
        guard let reply = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            throw AEMETWebClient.ClientError.decoding("Sinobas reply is not JSON")
        }
        guard let marks = reply["marcas"] as? [[String: Any]] else {
            // How the site says there is nothing to show.
            if reply["error"] as? String == "ninguno" { return [] }
            throw AEMETWebClient.ClientError.decoding("Sinobas reply without reports")
        }
        let formatter = madridFormatter("dd-MM-yyyy HH:mm")
        let reports = marks.compactMap { mark -> SingularReport? in
            func string(_ key: String) -> String {
                let value = mark[key] as? String ?? (mark[key] as? NSNumber)?.stringValue ?? ""
                return value.trimmingCharacters(in: .whitespacesAndNewlines)
            }
            guard let id = Int(string("id")), let kind = Int(string("evento")),
                  let day = formatter.date(from: "\(string("fecha")) 12:00") else { return nil }
            let latitude = Double(string("lat")), longitude = Double(string("lng"))
            let placed = latitude.map { abs($0) > 0.01 && abs($0) <= 90 } == true && longitude != nil
            return SingularReport(
                id: id, day: day, time: string("hora"), town: string("localidad"), province: string("provincia"),
                kind: kind, reliability: string("fiabilidad"),
                latitude: placed ? latitude.map(rounded) : nil, longitude: placed ? longitude.map(rounded) : nil,
                text: string("comentario"))
        }
        // Reports that all fail to read mean the shape changed, not that the year was quiet.
        guard !reports.isEmpty || marks.isEmpty else {
            throw AEMETWebClient.ClientError.decoding("no Sinobas report could be read")
        }
        return reports.sorted { ($0.day, $0.time, $0.id) > ($1.day, $1.time, $1.id) }
    }

    private static func rounded(_ degrees: Double) -> Double { (degrees * 100).rounded() / 100 }

    private static func madridFormatter(_ format: String) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "Europe/Madrid")
        formatter.dateFormat = format
        return formatter
    }
}
