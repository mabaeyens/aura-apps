import XCTest
@testable import AuraKit

final class HardeningTests: XCTestCase {
    func testAnImpossibleArchiveSizeIsNotFollowed() {
        var header = Data(count: 512)
        header.replaceSubrange(0..<1, with: Array("a".utf8))
        header.replaceSubrange(124..<135, with: Array("77777777777".utf8))
        XCTAssertTrue(TarReader.files(from: header).isEmpty)
    }

    func testAnAbsurdlyDeepDocumentIsRefused() {
        let deep = String(repeating: "<a>", count: 5000) + String(repeating: "</a>", count: 5000)
        XCTAssertNil(XMLNode.parse(Data(deep.utf8)))
    }

    func testOnlyWebLinksComeOutOfAFeed() {
        let feed = """
        <rss><channel><item><title>x</title><link>tel:900000000</link>
        <pubDate>Fri, 01 Jan 2027 10:00:00 +0100</pubDate></item></channel></rss>
        """
        XCTAssertTrue(NewsFeed.parse(Data(feed.utf8), source: .rtve).isEmpty)
    }

    func testTheKeyFollowsRedirectsOnlyWithinTheAPIHost() {
        XCTAssertTrue(KeyRedirectGuard.allows(URL(string: "https://opendata.aemet.es/x")))
        XCTAssertFalse(KeyRedirectGuard.allows(URL(string: "http://opendata.aemet.es/x")))
        XCTAssertFalse(KeyRedirectGuard.allows(URL(string: "https://example.com/x")))
    }
}
