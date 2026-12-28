import Foundation

/// AI-agent monitoring — report your chatbot / AI agent turns so HotMaps can
/// show what the USER did after each answer (asked again, rage-tapped, left,
/// asked for a human). METADATA ONLY: never pass the question or answer text —
/// only lengths, latency and ok/error. Same wire event as the web SDK
/// (`__hm_ai`, see docs/VISITOR_EVENTS_CONTRACT.md §AI).
///
///     let turn = HotMaps.ai.ask(conversationId: id, length: q.count)
///     do { let r = try await bot(q); turn.answer(length: r.count) }
///     catch { turn.fail("timeout") }
public final class HotMapsAI {
    public typealias Sink = (_ name: String, _ props: [String: Any]) -> Void
    public static let eventName = "__hm_ai"

    private final class Conv { var n = 0; var askedAt: Int64? }
    private let sink: Sink
    private let clock: () -> Int64
    private var convs: [String: Conv] = [:]
    private let lock = NSLock()

    public init(sink: @escaping Sink, clock: (() -> Int64)? = nil) {
        self.sink = sink
        self.clock = clock ?? { Int64(Date().timeIntervalSince1970 * 1000) }
    }

    /// One question/answer pair. Call `answer` or `fail` once; later calls are ignored.
    public final class Turn {
        private let ai: HotMapsAI
        private let c: String?, n: Int, agent: String?, askedAt: Int64
        private var done = false
        fileprivate init(_ ai: HotMapsAI, _ c: String?, _ n: Int, _ agent: String?, _ askedAt: Int64) {
            self.ai = ai; self.c = c; self.n = n; self.agent = agent; self.askedAt = askedAt
        }
        /// The agent answered. `length` = answer length in chars (0 = empty answer).
        public func answer(length: Int? = nil, ok: Bool = true, error: String? = nil) {
            if done { return }
            done = true
            ai.send("answer", c, n, agent, ms: ai.clock() - askedAt, ok: ok, error: error, len: length)
        }
        /// The agent failed (timeout, HTTP error, exception). `error` = a short machine code.
        public func fail(_ error: String = "error") { answer(ok: false, error: error) }
    }

    /// The user asked. `length` = question length in chars.
    @discardableResult
    public func ask(conversationId: String? = nil, length: Int? = nil, agent: String? = nil) -> Turn {
        let at = clock()
        let n: Int = withConv(conversationId) { $0.n += 1; $0.askedAt = at; return $0.n }
        send("ask", conversationId, n, agent, len: length)
        return Turn(self, conversationId, n, agent, at)
    }

    /// An answer without a `Turn` handle (latency measured from the last `ask`).
    public func answer(conversationId: String? = nil, length: Int? = nil, ok: Bool = true, error: String? = nil, agent: String? = nil, latencyMs: Int64? = nil) {
        let now = clock()
        let (n, askedAt): (Int, Int64?) = withConv(conversationId) { ($0.n, $0.askedAt) }
        send("answer", conversationId, n, agent, ms: latencyMs ?? askedAt.map { now - $0 }, ok: ok, error: error, len: length)
    }

    /// The user asked for a new answer ("regenerate" / "try again").
    public func retry(conversationId: String? = nil, agent: String? = nil) {
        send("retry", conversationId, withConv(conversationId) { $0.n }, agent)
    }

    /// Thumbs up (true) / down (false) on the last answer.
    public func feedback(_ up: Bool, conversationId: String? = nil, agent: String? = nil) {
        send("feedback", conversationId, withConv(conversationId) { $0.n }, agent, rating: up ? 1 : -1)
    }

    /// The user asked to talk to a human.
    public func handoff(conversationId: String? = nil, agent: String? = nil) {
        send("handoff", conversationId, withConv(conversationId) { $0.n }, agent)
    }

    private func withConv<T>(_ id: String?, _ f: (Conv) -> T) -> T {
        lock.lock(); defer { lock.unlock() }
        let key = id ?? ""
        let conv = convs[key] ?? { let c = Conv(); convs[key] = c; return c }()
        return f(conv)
    }

    /// Builds ONLY the whitelisted metadata keys — there is no way to pass text.
    public static func buildProps(_ phase: String, _ c: String?, _ n: Int, _ agent: String?,
                                  ms: Int64? = nil, ok: Bool? = nil, error: String? = nil, len: Int? = nil, rating: Int? = nil) -> [String: Any] {
        var p: [String: Any] = ["p": phase]
        if let c = c, !c.isEmpty { p["c"] = String(c.prefix(64)) }
        if n > 0 { p["n"] = n }
        if let a = agent, !a.isEmpty { p["a"] = String(a.prefix(40)) }
        if let ms = ms { p["ms"] = min(3_600_000, max(0, ms)) }
        var e: String? = nil
        if let raw = error {
            let cleaned = String(raw.prefix(40)).unicodeScalars.map { s -> String in
                let keep = (CharacterSet.alphanumerics.contains(s) && s.isASCII) || "_.:-".unicodeScalars.contains(s)
                return keep ? String(s) : "_"
            }.joined()
            if !cleaned.isEmpty { e = cleaned }
        }
        if phase == "answer" { p["ok"] = e != nil ? false : (ok ?? true) }
        if let e = e { p["e"] = e }
        if let len = len { p["len"] = max(0, len) }
        if let r = rating { p["r"] = r }
        return p
    }

    fileprivate func send(_ phase: String, _ c: String?, _ n: Int, _ agent: String?,
                          ms: Int64? = nil, ok: Bool? = nil, error: String? = nil, len: Int? = nil, rating: Int? = nil) {
        sink(HotMapsAI.eventName, HotMapsAI.buildProps(phase, c, n, agent, ms: ms, ok: ok, error: error, len: len, rating: rating))
    }
}
