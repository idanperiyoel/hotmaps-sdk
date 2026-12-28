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

    // AI turns: metadata only, latency from ask, turn numbers, one answer per turn.
    func testAiTurnsAreMetadataOnly() {
        var sent: [[String: Any]] = []
        var now: Int64 = 1000
        let ai = HotMapsAI(sink: { name, p in XCTAssertEqual(name, "__hm_ai"); sent.append(p) }, clock: { now })
        let t = ai.ask(conversationId: "c1", length: 42, agent: "bot")
        now = 1800
        t.answer(length: 300)
        t.answer(length: 1) // ignored
        ai.ask(conversationId: "c1").fail("HTTP 500!")
        ai.feedback(false, conversationId: "c1")
        XCTAssertEqual(sent.count, 5)     // ask, answer, ask, answer(fail), feedback
        XCTAssertEqual(sent[1]["ms"] as? Int64, 800)
        XCTAssertEqual(sent[1]["len"] as? Int, 300)
        XCTAssertEqual(sent[2]["n"] as? Int, 2)
        XCTAssertEqual(sent[3]["e"] as? String, "HTTP_500_")
        XCTAssertEqual(sent[3]["ok"] as? Bool, false)
        XCTAssertEqual(sent[4]["r"] as? Int, -1)
        XCTAssertNil(sent[0]["text"])
    }
}
#endif
