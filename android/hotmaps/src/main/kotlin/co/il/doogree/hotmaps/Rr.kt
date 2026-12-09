package co.il.doogree.hotmaps

import org.json.JSONArray
import org.json.JSONObject

/**
 * Builds rrweb-shaped events from native screen frames.
 *
 * Why rrweb: the dashboard player and the live relay already speak rrweb. A
 * native screen becomes a one-element "page" — <body><img src=frame></body> —
 * so a new frame is just an attribute change on that <img>. Nothing new is
 * needed on the server or in the player: replay, idle-gap skipping and LIVE
 * all work for apps exactly as they do for websites.
 *
 * Node ids are fixed: 1 document, 2 doctype, 3 html, 4 head, 5 body, 6 img.
 */
internal object Rr {
    const val IMG_ID = 6

    private const val META = 4
    private const val FULL = 2
    private const val INCR = 3
    private const val SRC_MUTATION = 0
    private const val SRC_MOVE = 1
    private const val SRC_MOUSE = 2
    private const val CLICK = 2

    fun meta(href: String, w: Int, h: Int, at: Long): JSONObject =
        JSONObject().put("type", META).put("timestamp", at)
            .put("data", JSONObject().put("href", href).put("width", w).put("height", h))

    fun full(src: String, w: Int, h: Int, at: Long): JSONObject {
        fun el(tag: String, id: Int, attrs: JSONObject, kids: JSONArray = JSONArray()) =
            JSONObject().put("type", 2).put("tagName", tag).put("attributes", attrs)
                .put("childNodes", kids).put("id", id)
        val img = el("img", IMG_ID, JSONObject().put("src", src).put("style", imgStyle(w, h)))
        val body = el("body", 5, JSONObject().put("style", "margin:0;background:#111;overflow:hidden"), JSONArray().put(img))
        val head = el("head", 4, JSONObject())
        val html = el("html", 3, JSONObject(), JSONArray().put(head).put(body))
        val doctype = JSONObject().put("type", 1).put("name", "html").put("publicId", "").put("systemId", "").put("id", 2)
        val doc = JSONObject().put("type", 0).put("childNodes", JSONArray().put(doctype).put(html)).put("id", 1)
        return JSONObject().put("type", FULL).put("timestamp", at)
            .put("data", JSONObject().put("node", doc).put("initialOffset", JSONObject().put("left", 0).put("top", 0)))
    }

    fun frame(src: String, at: Long): JSONObject =
        JSONObject().put("type", INCR).put("timestamp", at).put("data", JSONObject()
            .put("source", SRC_MUTATION)
            .put("texts", JSONArray()).put("removes", JSONArray()).put("adds", JSONArray())
            .put("attributes", JSONArray().put(JSONObject().put("id", IMG_ID).put("attributes", JSONObject().put("src", src)))))

    /** A tap: move the replay cursor there, then play rrweb's click animation. */
    fun tap(x: Int, y: Int, at: Long): List<JSONObject> = listOf(
        JSONObject().put("type", INCR).put("timestamp", at).put("data", JSONObject()
            .put("source", SRC_MOVE)
            .put("positions", JSONArray().put(JSONObject().put("x", x).put("y", y).put("id", IMG_ID).put("timeOffset", 0)))),
        JSONObject().put("type", INCR).put("timestamp", at).put("data", JSONObject()
            .put("source", SRC_MOUSE).put("type", CLICK).put("id", IMG_ID).put("x", x).put("y", y)),
    )

    private fun imgStyle(w: Int, h: Int) = "display:block;width:${w}px;height:${h}px"
}
