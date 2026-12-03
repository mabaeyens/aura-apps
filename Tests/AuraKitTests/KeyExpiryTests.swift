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

    func testKeyNoticeThresholds() {
        let now = Date(timeIntervalSince1970: 1_790_000_000)
        let day: TimeInterval = 86_400
        XCTAssertNil(KeyNotice.text(expiry: nil, rejected: false, now: now))                       // no readable expiry
        XCTAssertNil(KeyNotice.text(expiry: now.addingTimeInterval(30 * day), rejected: false, now: now))
        XCTAssertNil(KeyNotice.text(expiry: now.addingTimeInterval(8 * day), rejected: false, now: now))
        XCTAssertNotNil(KeyNotice.text(expiry: now.addingTimeInterval(7 * day), rejected: false, now: now))
        XCTAssertEqual(KeyNotice.text(expiry: now.addingTimeInterval(day / 2), rejected: false, now: now),
                       auraString("key.notice.expiresTomorrow"))
        XCTAssertEqual(KeyNotice.text(expiry: now.addingTimeInterval(-60), rejected: false, now: now),
                       auraString("key.notice.expired"))
        // AEMET rejecting the key counts as expired even when the date says otherwise.
        XCTAssertEqual(KeyNotice.text(expiry: now.addingTimeInterval(60 * day), rejected: true, now: now),
                       auraString("key.notice.expired"))
        XCTAssertEqual(KeyNotice.text(expiry: nil, rejected: true, now: now), auraString("key.notice.expired"))
    }
}
