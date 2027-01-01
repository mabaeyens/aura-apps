import Foundation

/// Keyless client for the municipal forecast files, warnings and text forecasts AEMET publishes on `www.aemet.es`.
///
/// These carry the same run as the OpenData `municipio/diaria` and `municipio/horaria` products, as XML with
/// different element names. They are parsed into the same `MunicipioForecast` and `MunicipioHourly` models, so
/// `WeatherSnapshot.make` does not care which source a forecast came from. No API key is involved, and one must
/// never be added to these requests.
///
/// An empty element means no data and reads as nil. OpenData sends `0` for an empty daily wind speed instead.
public struct AEMETWebClient: Sendable {

    public enum ClientError: Error, Sendable, Equatable {
        case invalidParameter(String)
        case http(Int)
        case decoding(String)
    }

    public struct Daily: Sendable {
        /// When AEMET produced the file. The XML carries no zone; it is UTC.
        public let elaborado: Date
        public let forecast: MunicipioForecast
        /// Forecast daily-max UV index by `fecha` ("yyyy-MM-dd"). AEMET fills only the first days.
        public let uvMax: [String: Int]
    }

    public struct Hourly: Sendable {
        public let elaborado: Date
        public let forecast: MunicipioHourly
    }

    private let session: URLSession
    static let host = "https://www.aemet.es"

    private static let defaultSession: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 15
        return URLSession(configuration: config)
    }()

    public init(session: URLSession? = nil) {
        self.session = session ?? Self.defaultSession
    }

    public func municipioDiaria(_ ine: String) async throws -> Daily {
        guard AEMETClient.validCode(ine, length: 5) else { throw ClientError.invalidParameter("ine=\(ine)") }
        return try Self.parseDaily(try await data("\(Self.host)/xml/municipios/localidad_\(ine).xml"))
    }

    public func municipioHoraria(_ ine: String) async throws -> Hourly {
        guard AEMETClient.validCode(ine, length: 5) else { throw ClientError.invalidParameter("ine=\(ine)") }
        return try Self.parseHourly(try await data("\(Self.host)/xml/municipios_h/localidad_h_\(ine).xml"))
    }

    /// Active warnings for an avisos area (the first two digits of a zone code), from the same CAP files OpenData
    /// serves: the area's RSS feed links a gzipped tar of them.
    public func avisos(area: String) async throws -> [WeatherAlert] {
        guard AEMETClient.validCode(area, length: 2) else { throw ClientError.invalidParameter("area=\(area)") }
        let feed = String(decoding: try await data(
            "\(Self.host)/documentos_d/eltiempo/prediccion/avisos/rss/CAP_AFAC\(area)_RSS.xml"), as: UTF8.self)
        // A feed without an archive is treated as a failure, not as "no warnings": the caller then keeps the
        // warning it already has instead of silently clearing it.
        guard let link = feed.range(of: #"https://www\.aemet\.es/[^<"\s]+\.tar\.gz"#, options: .regularExpression)
        else { throw ClientError.decoding("no CAP archive in the warnings feed") }
        return try Self.parseAvisos(try await data(String(feed[link])))
    }

    // MARK: Text forecasts

    /// Where the website serves each community's text, and the root id the answer must carry.
    static let regionPages: [String: (path: String, rootID: String)] = [
        "and": ("7/61", "and"), "arn": ("7/62", "arn"), "ast": ("7/6333", "ast"), "bal": ("7/64", "bal"),
        "coo": ("7/65", "coo"), "can": ("7/6639", "can"), "cle": ("7/67", "cle"), "clm": ("7/68", "clm"),
        "cat": ("7/69", "cat"), "ext": ("7/70", "ext"), "gal": ("7/71", "gal"), "mad": ("7/7228", "mad"),
        "mur": ("7/7330", "mur"), "nav": ("7/7431", "nav"), "pva": ("7/75", "pva"), "rio": ("7/7626", "rio"),
        "val": ("7/77", "val"), "ceu": ("10/7851", "51"), "mel": ("10/7952", "52"),
    ]

    /// AEMET's national text forecast for the day `date` falls on, from today up to four days ahead.
    public func nacionalBulletin(on date: Date) async throws -> ForecastBulletin {
        try await bulletin("6", rootID: "esp1", on: date)
    }

    /// The community's text forecast for the day `date` falls on.
    public func comunidadBulletin(_ comunidad: Comunidad, on date: Date = Date()) async throws -> ForecastBulletin {
        guard let page = Self.regionPages[comunidad.code] else {
            throw ClientError.invalidParameter("ccaa=\(comunidad.code)")
        }
        return try await bulletin(page.path, rootID: page.rootID, on: date)
    }

    /// The national medium range: one block per day from three days ahead, for as long as AEMET publishes them.
    public func nacionalMedioplazo(from today: Date = Date()) async throws -> MedioplazoForecast {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = AEMETBulletinParser.madrid
        let weekday = DateFormatter()
        weekday.locale = Locale(identifier: "es_ES")
        weekday.timeZone = AEMETBulletinParser.madrid
        weekday.dateFormat = "EEEE"

        var days: [MedioplazoForecast.Day] = []
        var issued: Date?
        for offset in 3...6 {
            guard let date = calendar.date(byAdding: .day, value: offset, to: today) else { break }
            do {
                let bulletin = try await nacionalBulletin(on: date)
                issued = issued ?? bulletin.elaborado
                days.append(.init(day: calendar.component(.day, from: date),
                                  weekday: weekday.string(from: date).capitalized, texto: bulletin.texto))
            } catch {
                if days.isEmpty { throw error }
                break   // past the last day published
            }
        }
        return MedioplazoForecast(elaborado: issued, validez: nil, days: days)
    }

    private func bulletin(_ path: String, rootID: String, on date: Date) async throws -> ForecastBulletin {
        let day = DateFormatter()
        day.locale = Locale(identifier: "en_US_POSIX")
        day.timeZone = AEMETBulletinParser.madrid
        day.dateFormat = "yyyy-MM-dd"
        let address = "\(Self.host)/es/api-eltiempo/prediccion/\(day.string(from: date))/PB/\(path)"
        return try Self.parseBulletin(try await data(address), rootID: rootID)
    }

    func data(_ address: String) async throws -> Data {
        guard let url = URL(string: address) else { throw ClientError.invalidParameter(address) }
        let (data, response) = try await session.data(from: url)
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard code == 200 else { throw ClientError.http(code) }
        return data
    }
}

// MARK: - Parsing

extension AEMETWebClient {

    static func parseDaily(_ data: Data) throws -> Daily {
        let file = try ForecastFile(data)
        var uvMax: [String: Int] = [:]
        let days = file.days.map { day -> MunicipioForecast.Dia in
            let fecha = day.attributes["fecha"] ?? ""
            if let uv = day.child("uv_max")?.int { uvMax[fecha] = uv }
            return MunicipioForecast.Dia(
                fecha: fecha,
                temperatura: minMax(day.child("temperatura")),
                humedadRelativa: minMax(day.child("humedad_relativa")),
                estadoCielo: day.children("estado_cielo").map {
                    .init(value: $0.text, periodo: $0.attributes["periodo"],
                          descripcion: $0.attributes["descripcion"])
                },
                viento: day.children("viento").map {
                    .init(direccion: $0.child("direccion")?.text, velocidad: $0.child("velocidad")?.int,
                          periodo: $0.attributes["periodo"])
                },
                probPrecipitacion: day.children("prob_precipitacion").map {
                    .init(value: $0.int, periodo: $0.attributes["periodo"])
                })
        }
        return Daily(elaborado: file.elaborado,
                     forecast: MunicipioForecast(nombre: file.nombre, provincia: file.provincia,
                                                 prediccion: .init(dia: days)),
                     uvMax: uvMax)
    }

    static func parseHourly(_ data: Data) throws -> Hourly {
        let file = try ForecastFile(data)
        let days = file.days.map { day -> MunicipioHourly.Dia in
            func values(_ name: String) -> [MunicipioHourly.HourValue] {
                day.children(name).compactMap { node in
                    guard let periodo = node.attributes["periodo"], !node.text.isEmpty else { return nil }
                    return .init(value: node.text, periodo: periodo)
                }
            }
            // OpenData mixes wind and gust entries in one array; the XML splits them into two elements.
            let wind = day.children("viento").compactMap { node -> MunicipioHourly.WindValue? in
                guard let periodo = node.attributes["periodo"],
                      let speed = node.child("velocidad")?.text, !speed.isEmpty else { return nil }
                return .init(periodo: periodo, direccion: [node.child("direccion")?.text ?? ""],
                             velocidad: [speed], value: nil)
            }
            let gusts = values("racha_max").map {
                MunicipioHourly.WindValue(periodo: $0.periodo, direccion: nil, velocidad: nil, value: $0.value)
            }
            return MunicipioHourly.Dia(
                fecha: day.attributes["fecha"] ?? "",
                orto: day.attributes["orto"],
                ocaso: day.attributes["ocaso"],
                temperatura: values("temperatura"),
                estadoCielo: day.children("estado_cielo").compactMap { node in
                    guard let periodo = node.attributes["periodo"] else { return nil }
                    return .init(value: node.text, periodo: periodo,
                                 descripcion: node.attributes["descripcion"])
                },
                humedadRelativa: values("humedad_relativa"),
                probPrecipitacion: values("prob_precipitacion"),
                sensTermica: values("sens_termica"),
                precipitacion: values("precipitacion"),
                nieve: values("nieve"),
                probTormenta: values("prob_tormenta"),
                probNieve: values("prob_nieve"),
                vientoAndRachaMax: wind + gusts)
        }
        return Hourly(elaborado: file.elaborado,
                      forecast: MunicipioHourly(nombre: file.nombre, provincia: file.provincia,
                                                prediccion: .init(dia: days)))
    }

    static func parseAvisos(_ archive: Data) throws -> [WeatherAlert] {
        let files = TarReader.files(from: try gunzipped(archive)).filter { $0.name.hasSuffix(".xml") }
        guard !files.isEmpty else { throw ClientError.decoding("empty CAP archive") }
        return files.flatMap { CAPParser.parse($0.body) }
    }

    /// Strips the gzip header and trailer and inflates what is left.
    static func gunzipped(_ data: Data) throws -> Data {
        let bytes = [UInt8](data)
        guard bytes.count > 18, bytes[0] == 0x1f, bytes[1] == 0x8b, bytes[2] == 8 else {
            throw ClientError.decoding("not gzip")
        }
        let flags = bytes[3]
        var start = 10
        if flags & 0x04 != 0 { start += 2 + (Int(bytes[10]) | (Int(bytes[11]) << 8)) }
        for field: UInt8 in [0x08, 0x10] where flags & field != 0 {   // file name, comment: zero-terminated
            while start < bytes.count, bytes[start] != 0 { start += 1 }
            start += 1
        }
        if flags & 0x02 != 0 { start += 2 }
        guard start < bytes.count - 8 else { throw ClientError.decoding("truncated gzip") }
        let deflate = Data(bytes[start..<(bytes.count - 8)]) as NSData
        return try deflate.decompressed(using: .zlib) as Data
    }

    static func parseBulletin(_ data: Data, rootID: String) throws -> ForecastBulletin {
        guard let root = XMLNode.parse(data), root.attributes["id"] == rootID else {
            throw ClientError.decoding("not the expected text forecast")
        }
        let prediction = root.child("prediccion")
        let text = prediction?.child("txt_prediccion")?.paragraphs ?? ""
        guard !text.isEmpty else { throw ClientError.decoding("empty text forecast") }
        let phenomena = prediction?.child("fenom_sign")?.paragraphs ?? ""

        // The stamps carry no zone. They are read as Madrid time, the "hora oficial" AEMET writes its texts in.
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = AEMETBulletinParser.madrid
        formatter.dateFormat = "yyyy-MM-dd'T'HH:mm:ss"
        func date(_ name: String) -> Date? { root.child(name).flatMap { formatter.date(from: $0.text) } }

        return ForecastBulletin(elaborado: date("elaborado"), validezInicio: date("validez_ini"),
                                validezFin: date("validez_fin"),
                                fenomenoSignificativo: AEMETBulletinParser.isNoPhenomena(phenomena) ? nil : phenomena,
                                texto: text)
    }

    private static func minMax(_ node: XMLNode?) -> MunicipioForecast.MinMax? {
        node.map { .init(maxima: $0.child("maxima")?.int, minima: $0.child("minima")?.int) }
    }
}

/// The parts the daily and hourly files share. Anything that is not a forecast file (an HTML error page, a
/// redesigned schema) fails here rather than yielding an empty forecast.
private struct ForecastFile {
    let elaborado: Date
    let nombre: String
    let provincia: String
    let days: [XMLNode]

    init(_ data: Data) throws {
        guard let root = XMLNode.parse(data) else {
            throw AEMETWebClient.ClientError.decoding("not well-formed XML")
        }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.dateFormat = "yyyy-MM-dd'T'HH:mm:ss"
        guard let stamp = root.child("elaborado")?.text, let elaborado = formatter.date(from: stamp) else {
            throw AEMETWebClient.ClientError.decoding("missing elaborado")
        }
        let days = root.child("prediccion")?.children("dia") ?? []
        guard !days.isEmpty else { throw AEMETWebClient.ClientError.decoding("no forecast days") }
        self.elaborado = elaborado
        self.nombre = root.child("nombre")?.text ?? ""
        self.provincia = root.child("provincia")?.text ?? ""
        self.days = days
    }
}

/// A minimal element tree over `XMLParser`, which honours the files' ISO-8859-15 declaration.
final class XMLNode {
    let name: String
    let attributes: [String: String]
    private(set) var text = ""
    private var nodes: [XMLNode] = []

    private init(name: String, attributes: [String: String]) {
        self.name = name
        self.attributes = attributes
    }

    func child(_ name: String) -> XMLNode? { nodes.first { $0.name == name } }
    func children(_ name: String) -> [XMLNode] { nodes.filter { $0.name == name } }
    var int: Int? { Int(text) }

    /// The `<p>` children as paragraphs, skipping the empty ones.
    var paragraphs: String {
        children("p").map { BulletinText.flattened($0.allText) }.filter { !$0.isEmpty }.joined(separator: "\n\n")
    }

    private var allText: String { ([text] + nodes.map(\.allText)).joined(separator: " ") }

    static func parse(_ data: Data) -> XMLNode? {
        let builder = Builder()
        let parser = XMLParser(data: data)
        parser.delegate = builder
        return parser.parse() ? builder.root : nil
    }

    private final class Builder: NSObject, XMLParserDelegate {
        var root: XMLNode?
        private var stack: [XMLNode] = []

        func parser(_ parser: XMLParser, didStartElement element: String, namespaceURI: String?,
                    qualifiedName: String?, attributes: [String: String]) {
            // AEMET's files are a handful of levels deep; a far deeper one is not one of them.
            guard stack.count < 64 else { return parser.abortParsing() }
            let node = XMLNode(name: element, attributes: attributes)
            if let parent = stack.last { parent.nodes.append(node) } else { root = node }
            stack.append(node)
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) { stack.last?.text += string }

        func parser(_ parser: XMLParser, didEndElement element: String, namespaceURI: String?,
                    qualifiedName: String?) {
            let node = stack.removeLast()
            node.text = node.text.trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }
}
