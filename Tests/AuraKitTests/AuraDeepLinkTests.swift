import XCTest
@testable import AuraKit

final class AuraDeepLinkTests: XCTestCase {
    func testWarningLinkRoundTrips() throws {
        let url = try XCTUnwrap(AuraDeepLink.url(ine: "09059", showingWarning: true))
        let link = try XCTUnwrap(AuraDeepLink.parse(url))
        XCTAssertEqual(link.ine, "09059")   // the leading zero matters
        XCTAssertTrue(link.showsWarning)
    }

    func testPlainLinkDoesNotAskForTheWarning() throws {
        let link = try XCTUnwrap(AuraDeepLink.parse(try XCTUnwrap(AuraDeepLink.url(ine: "28079"))))
        XCTAssertEqual(link.ine, "28079")
        XCTAssertFalse(link.showsWarning)
    }

    func testRejectsOtherLinks() throws {
        for text in ["https://location/28079", "aura://settings/28079", "aura://location", "aura://location/"] {
            XCTAssertNil(AuraDeepLink.parse(try XCTUnwrap(URL(string: text))), text)
        }
    }
}
