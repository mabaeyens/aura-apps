import Foundation

// AEMET's mountain forecast and the documents around it, from www.aemet.es. None needs an API key.

/// A mountain area as AEMET divides them, with what is published about it. Names are proper names, so they
/// are the same in both languages.
public struct MountainArea: Sendable, Hashable, Identifiable {
    /// A published document: an avalanche bulletin or a forecast that only exists as a PDF.
    public struct Document: Sendable, Hashable {
        public let url: URL
        /// The area the document names, where it is not the one it is listed under.
        public let subject: String?
    }

    public let id: String
    public let name: String
    /// The daily forecast exists as data, not only as a PDF.
    public let hasForecast: Bool
    /// Ski resorts in the area, to find it by.
    public let resorts: [String]
    public let forecastDocument: Document?
    public let avalancheDocuments: [Document]
    /// An avalanche bulletin another body publishes as a web page.
    public let avalanchePage: URL?

    private static let documents = "https://www.aemet.es/documentos/es/eltiempo/prediccion/montana/"

    private static func avalanche(_ file: String, subject: String? = nil) -> Document {
        Document(url: URL(string: "\(documents)boletin_peligro_aludes/BPA_\(file).pdf")!, subject: subject)
    }

    private static func area(_ id: String, _ name: String, resorts: [String] = [],
                             avalanches: [Document] = [], page: String? = nil) -> MountainArea {
        MountainArea(id: id, name: name, hasForecast: true, resorts: resorts, forecastDocument: nil,
                     avalancheDocuments: avalanches, avalanchePage: page.flatMap { URL(string: $0) })
    }

    private static func pdfArea(_ id: String, _ name: String, file: String,
                                resorts: [String] = []) -> MountainArea {
        MountainArea(id: id, name: name, hasForecast: false, resorts: resorts,
                     forecastDocument: Document(url: URL(string: "\(documents)boletin_montana/BM_\(file).pdf")!,
                                                subject: nil),
                     avalancheDocuments: [], avalanchePage: nil)
    }

    /// North to south, then the ones with only a document. Resorts are listed where AEMET's own forecast names
    /// them or where there is no doubt which range they are in.
    public static let all: [MountainArea] = [
        area("nav1", "Pirineo Navarro", avalanches: [avalanche("Pirineo_Nav")]),
        area("arn1", "Pirineo Aragonés", resorts: ["Candanchú", "Astún", "Formigal", "Panticosa", "Cerler"],
             avalanches: [avalanche("PirineoAragones")]),
        area("cat1", "Pirineo Catalán",
             resorts: ["Baqueira Beret", "Boí Taüll", "Espot", "Port Ainé", "Port del Comte", "La Molina", "Masella"],
             page: "https://www.icgc.cat/es/Ambitos-tematicos/Riesgos-y-emergencias/Aludes/Boletin-de-Peligro-de-Aludes-BPA"),
        area("peu1", "Picos de Europa", avalanches: [avalanche("PN_Picos_Europa"),
                                                     avalanche("sierra_Cordel_PLabra", subject: "Cordel y Peña Labra")]),
        area("rio1", "Ibérica Riojana", resorts: ["Valdezcaray"]),
        area("arn2", "Ibérica Aragonesa", resorts: ["Valdelinares", "Javalambre"]),
        area("mad2", "Guadarrama y Somosierra", resorts: ["Navacerrada", "Valdesquí", "La Pinilla"],
             avalanches: [avalanche("PN_Guadarrama")]),
        area("gre1", "Sierra de Gredos", resorts: ["La Covatilla"]),
        area("nev1", "Sierra Nevada", resorts: ["Sierra Nevada (Pradollano)"]),
        pdfArea("galaico", "Macizo Galaico-Leonés", file: "Macizo_Galaico_Leones"),
        pdfArea("teide", "Teide", file: "Teide"),
        pdfArea("taburiente", "Caldera de Taburiente", file: "Caldera_Taburiente"),
    ]

    /// Whether the area or one of its resorts matches a search.
    public func matches(_ search: String) -> Bool {
        ([name] + resorts + avalancheDocuments.compactMap(\.subject))
            .contains { $0.range(of: search, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
    }
}

/// The forecast for an area and a day, in Spanish as AEMET writes it.
public struct MountainForecast: Codable, Sendable, Equatable {
    public struct Item: Codable, Sendable, Equatable, Identifiable {
        public let title: String
        public let text: String

        public var id: String { title }
    }

    /// A named summit, refuge or village. Temperatures and how cold they feel, in °C.
    public struct Place: Codable, Sendable, Equatable, Identifiable {
        public let name: String
        public let altitude: String
        public let minimum: Int?
        public let feelsMinimum: Int?
        public let maximum: Int?
        public let feelsMaximum: Int?

        public var id: String { name }
    }

    /// When AEMET wrote it.
    public let issued: Date?
    /// Sky, precipitation with the snow line, storms, temperature and wind. Later days have fewer.
    public let weather: [Item]
    /// Freezing level and wind aloft.
    public let altitude: [Item]
    public let places: [Place]

    static func parse(_ data: Data) throws -> MountainForecast {
        guard let root = XMLNode.parse(data), !root.children("seccion").isEmpty else {
            throw AEMETWebClient.ClientError.decoding("mountain file without sections")
        }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "Europe/Madrid")
        formatter.dateFormat = "yyyy-MM-dd'T'HH:mm:ss"

        let sections = root.children("seccion")
        func items(_ name: String) -> [Item] {
            guard let section = sections.first(where: { $0.attributes["nombre"] == name }) else { return [] }
            return section.children("apartado").compactMap { part in
                guard let title = part.child("cabecera")?.text, let text = part.child("texto")?.text,
                      !title.isEmpty, !text.isEmpty else { return nil }
                return Item(title: title, text: text)
            }
        }
        let places = sections.first { $0.attributes["nombre"] == "sensacion_termica" }?
            .children("lugar").compactMap { place -> Place? in
                guard let name = place.attributes["nombre"] else { return nil }
                func value(_ element: String) -> Int? { place.child(element).flatMap { Int($0.text) } }
                return Place(name: name, altitude: place.attributes["altitud"] ?? "",
                             minimum: value("minima"), feelsMinimum: value("stminima"),
                             maximum: value("maxima"), feelsMaximum: value("stmaxima"))
            } ?? []
        return MountainForecast(issued: root.child("elaborado").flatMap { formatter.date(from: $0.text) },
                                weather: items("prediccion"), altitude: items("atmosferalibre"), places: places)
    }
}

extension AEMETWebClient {
    /// The forecast valid on `day`. AEMET keeps today and the next four.
    public func mountainForecast(_ area: MountainArea, on day: Date) async throws -> MountainForecast {
        guard area.hasForecast else { throw ClientError.invalidParameter(area.id) }
        return try MountainForecast.parse(
            await data("\(Self.host)/xml/montana/\(Self.mountainStamp(day))_predmmon_\(area.id).xml"))
    }

    public static func mountainStamp(_ day: Date) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Madrid") ?? .current
        let parts = calendar.dateComponents([.year, .month, .day], from: day)
        return String(format: "%04d%02d%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    /// A published PDF, checked to be one.
    public func document(_ document: MountainArea.Document) async throws -> Data {
        let body = try await data(document.url.absoluteString)
        guard body.starts(with: Array("%PDF".utf8)) else { throw ClientError.decoding("document is not a PDF") }
        return body
    }
}
