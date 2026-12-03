import XCTest
@testable import AuraKit

final class KeyExpiryTests: XCTestCase {
    /// A JWT-shaped string with the given payload JSON (header and signature are placeholders).
    private func jwt(_ payload: String) -> String {
        let b64 = Data(payload.utf8).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
        return "eyJhbGciOiJIUzI1NiJ9.\(b64).sig"
    }

    func testReadsExpClaim() {
        let key = jwt(#"{"sub":"a@b.c","jti":"x","exp":1796000000}"#)
        XCTAssertEqual(AuraKeychain.expiry(ofKey: key), Date(timeIntervalSince1970: 1_796_000_000))
    }

    func testIgnoresWrappedWhitespace() {
        let key = jwt(#"{"exp":1796000000}"#)
        let wrapped = String(key.prefix(10)) + "\n " + String(key.dropFirst(10))
        XCTAssertEqual(AuraKeychain.expiry(ofKey: wrapped), Date(timeIntervalSince1970: 1_796_000_000))
    }

    func testNilWithoutExpOrNotAJWT() {
        XCTAssertNil(AuraKeychain.expiry(ofKey: jwt(#"{"sub":"a"}"#)))
        XCTAssertNil(AuraKeychain.expiry(ofKey: "not-a-jwt"))
        XCTAssertNil(AuraKeychain.expiry(ofKey: "a.!!!.c"))
        XCTAssertNil(AuraKeychain.expiry(ofKey: ""))
    }

    func testLooksLikeKey() {
        XCTAssertTrue(AuraKeychain.looksLikeKey(jwt(#"{"exp":1796000000}"#)))
        XCTAssertTrue(AuraKeychain.looksLikeKey("  " + jwt(#"{"exp":1}"#) + "\n"))
        XCTAssertFalse(AuraKeychain.looksLikeKey("https://opendata.aemet.es/"))
        XCTAssertFalse(AuraKeychain.looksLikeKey("hola mundo"))
        XCTAssertFalse(AuraKeychain.looksLikeKey("a.b"))
        XCTAssertFalse(AuraKeychain.looksLikeKey(""))
    }
}
