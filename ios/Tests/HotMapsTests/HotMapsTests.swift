#if canImport(UIKit)
import XCTest
@testable import HotMaps

final class HotMapsTests: XCTestCase {
    // The RR frame builder is pure and platform-independent — assert it keeps the
    // fixed rrweb node ids the dashboard player and Android SDK rely on.
    func testFullSnapshotShape() throws {
        let full = RR.full(src: "data:image/jpeg;base64,AAAA", w: 390, h: 844, at: 1000)
        XCTAssertEqual(full["type"] as? Int, 2)            // FullSnapshot
        let data = full["data"] as? [String: Any]
        let node = data?["node"] as? [String: Any]
        XCTAssertEqual(node?["id"] as? Int, 1)             // document
        let html = (node?["childNodes"] as? [[String: Any]])?.last
        XCTAssertEqual(html?["id"] as? Int, 3)             // html
    }

    func testIncrementalFrameTargetsImgNode() throws {
        let frame = RR.frame(src: "data:image/jpeg;base64,BBBB", at: 2000)
        XCTAssertEqual(frame["type"] as? Int, 3)           // IncrementalSnapshot
        let data = frame["data"] as? [String: Any]
        let attrs = data?["attributes"] as? [[String: Any]]
        XCTAssertEqual(attrs?.first?["id"] as? Int, RR.imgId) // node 6 = <img>
    }

    func testTapEmitsMoveThenClick() throws {
        let tap = RR.tap(x: 10, y: 20, at: 3000)
        XCTAssertEqual(tap.count, 2)
        XCTAssertEqual((tap[0]["data"] as? [String: Any])?["source"] as? Int, 1) // MouseMove
        XCTAssertEqual((tap[1]["data"] as? [String: Any])?["source"] as? Int, 2) // MouseInteraction
    }
}
#endif
