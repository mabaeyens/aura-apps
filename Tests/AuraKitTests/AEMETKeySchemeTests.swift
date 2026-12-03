import XCTest
@testable import AuraKit

/// AEMET accepts a given key in only one of two forms (the `api_key` header or the `?api_key=` query
/// parameter). These pin that `AEMETClient` finds the one that works, remembers it so later calls cost a
/// single request, and reports a key as rejected only when both forms fail.
final class AEMETKeySchemeTests: XCTestCase {

    /// Records each request and answers it from `handler`.
    final class StubProtocol: URLProtocol, @unchecked Sendable {
        nonisolated(unsafe) static var handler: (URLRequest) -> (Int, String) = { _ in (200, "{}") }
        nonisolated(unsafe) static var requests: [URLRequest] = []

        override class func canInit(with request: URLRequest) -> Bool { true }
        override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
        override func startLoading() {
            Self.requests.append(request)
            let (code, body) = Self.handler(request)
            let response = HTTPURLResponse(url: request.url!, statusCode: code, httpVersion: nil, headerFields: nil)!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: Data(body.utf8))
            client?.urlProtocolDidFinishLoading(self)
        }
        override func stopLoading() {}
    }

    private let envelope = #"{"descripcion":"exito","estado":200,"datos":"https://opendata.aemet.es/opendata/sh/x"}"#
    private let rejection = #"{"descripcion":"API key invalido","estado":401}"#

    private func makeClient(key: String) -> AEMETClient {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StubProtocol.self]
        return AEMETClient(apiKey: key, session: URLSession(configuration: config))
    }

    private func usesHeader(_ r: URLRequest) -> Bool { r.value(forHTTPHeaderField: "api_key") != nil }
    private func usesQuery(_ r: URLRequest) -> Bool { r.url?.query?.contains("api_key=") == true }

    override func setUp() {
        StubProtocol.requests = []
    }

    func testHeaderKeyCostsOneRequestEveryTime() async {
        let key = "header-only-key-\(UUID().uuidString)"
        AEMETClient.forgetScheme(for: key)
        StubProtocol.handler = { [self] r in usesHeader(r) ? (200, envelope) : (401, rejection) }
        let client = makeClient(key: key)

        let first = await client.verifyKey()
        let second = await client.verifyKey()

        XCTAssertEqual(first, .valid)
        XCTAssertEqual(second, .valid)
        XCTAssertEqual(StubProtocol.requests.count, 2)                 // one request per call
        XCTAssertTrue(StubProtocol.requests.allSatisfy(usesHeader))
        XCTAssertFalse(StubProtocol.requests.contains(where: usesQuery))   // key never in the URL
    }

    func testQueryOnlyKeyFallsBackOnceThenRemembersTheForm() async {
        let key = "query-only-key-\(UUID().uuidString)"
        AEMETClient.forgetScheme(for: key)
        StubProtocol.handler = { [self] r in usesQuery(r) ? (200, envelope) : (401, rejection) }
        let client = makeClient(key: key)

        let first = await client.verifyKey()
        XCTAssertEqual(first, .valid)
        XCTAssertEqual(StubProtocol.requests.count, 2)                 // header rejected, then query accepted
        XCTAssertTrue(usesHeader(StubProtocol.requests[0]))
        XCTAssertTrue(usesQuery(StubProtocol.requests[1]))

        StubProtocol.requests = []
        let second = await client.verifyKey()
        XCTAssertEqual(second, .valid)
        XCTAssertEqual(StubProtocol.requests.count, 1)                 // straight to the form that works
        XCTAssertTrue(usesQuery(StubProtocol.requests[0]))
        XCTAssertFalse(usesHeader(StubProtocol.requests[0]))
    }

    func testMemoryIsPerKey() async {
        let queryKey = "query-key-\(UUID().uuidString)"
        let headerKey = "header-key-\(UUID().uuidString)"
        AEMETClient.forgetScheme(for: queryKey); AEMETClient.forgetScheme(for: headerKey)
        StubProtocol.handler = { [self] r in
            let isQueryKey = (r.url?.query ?? "").contains(queryKey) || r.value(forHTTPHeaderField: "api_key") == queryKey
            if isQueryKey { return usesQuery(r) ? (200, envelope) : (401, rejection) }
            return usesHeader(r) ? (200, envelope) : (401, rejection)
        }
        _ = await makeClient(key: queryKey).verifyKey()
        StubProtocol.requests = []
        let other = await makeClient(key: headerKey).verifyKey()       // a different key starts fresh
        XCTAssertEqual(other, .valid)
        XCTAssertEqual(StubProtocol.requests.count, 1)
        XCTAssertTrue(usesHeader(StubProtocol.requests[0]))
    }

    func testBothFormsRejectedReportsInvalidKey() async {
        let key = "dead-key-\(UUID().uuidString)"
        AEMETClient.forgetScheme(for: key)
        StubProtocol.handler = { [self] _ in (401, rejection) }
        let result = await makeClient(key: key).verifyKey()
        XCTAssertEqual(result, .invalidKey)
        XCTAssertEqual(StubProtocol.requests.count, 2)                 // each form tried once, no more
        XCTAssertNil(AEMETClient.preferredScheme(for: key))            // nothing remembered for a dead key
    }
}
