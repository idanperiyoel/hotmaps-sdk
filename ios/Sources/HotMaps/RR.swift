import Foundation

/// Builds rrweb-shaped events from native screen frames — a direct port of the
/// Android SDK's `Rr` object so iOS replays render in the SAME dashboard player
/// and LIVE relay with no server or player changes.
///
/// A native screen is a one-element "page": `<body><img src=frame></body>`. A new
/// frame is an attribute change on that `<img>`. Node ids are fixed:
/// 1 document, 2 doctype, 3 html, 4 head, 5 body, 6 img.
enum RR {
    static let imgId = 6

    private static let META = 4
    private static let FULL = 2
    private static let INCR = 3
    private static let SRC_MUTATION = 0
    private static let SRC_MOVE = 1
    private static let SRC_MOUSE = 2
    private static let CLICK = 2

    static func meta(href: String, w: Int, h: Int, at: Int64) -> [String: Any] {
        ["type": META, "timestamp": at,
         "data": ["href": href, "width": w, "height": h]]
    }

    static func full(src: String, w: Int, h: Int, at: Int64) -> [String: Any] {
        func el(_ tag: String, _ id: Int, _ attrs: [String: Any], _ kids: [[String: Any]] = []) -> [String: Any] {
            ["type": 2, "tagName": tag, "attributes": attrs, "childNodes": kids, "id": id]
        }
        let img = el("img", imgId, ["src": src, "style": imgStyle(w, h)])
        let body = el("body", 5, ["style": "margin:0;background:#111;overflow:hidden"], [img])
        let head = el("head", 4, [:])
        let html = el("html", 3, [:], [head, body])
        let doctype: [String: Any] = ["type": 1, "name": "html", "publicId": "", "systemId": "", "id": 2]
        let doc: [String: Any] = ["type": 0, "childNodes": [doctype, html], "id": 1]
        return ["type": FULL, "timestamp": at,
                "data": ["node": doc, "initialOffset": ["left": 0, "top": 0]]]
    }

    static func frame(src: String, at: Int64) -> [String: Any] {
        ["type": INCR, "timestamp": at, "data": [
            "source": SRC_MUTATION,
            "texts": [], "removes": [], "adds": [],
            "attributes": [["id": imgId, "attributes": ["src": src]]],
        ]]
    }

    /// A tap: move the replay cursor there, then play rrweb's click animation.
    static func tap(x: Int, y: Int, at: Int64) -> [[String: Any]] {
        [
            ["type": INCR, "timestamp": at, "data": [
                "source": SRC_MOVE,
                "positions": [["x": x, "y": y, "id": imgId, "timeOffset": 0]],
            ]],
            ["type": INCR, "timestamp": at, "data": [
                "source": SRC_MOUSE, "type": CLICK, "id": imgId, "x": x, "y": y,
            ]],
        ]
    }

    private static func imgStyle(_ w: Int, _ h: Int) -> String {
        "display:block;width:\(w)px;height:\(h)px"
    }
}
