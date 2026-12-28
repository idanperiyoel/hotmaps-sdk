package co.il.doogree.hotmaps

import android.os.SystemClock
import java.util.concurrent.ConcurrentHashMap

/**
 * AI-agent monitoring — report your chatbot / AI agent turns so HotMaps can
 * show what the USER did after each answer (asked again, rage-tapped, left,
 * asked for a human). METADATA ONLY: never pass the question or answer text —
 * only lengths, latency and ok/error. Same wire event as the web SDK
 * (`__hm_ai`, see docs/VISITOR_EVENTS_CONTRACT.md §AI).
 *
 * ```
 * val turn = HotMaps.ai.ask(conversationId, question.length)
 * try { val reply = bot(question); turn.answer(reply.length) }
 * catch (e: Exception) { turn.fail("timeout") }
 * ```
 */
object HotMapsAi {
    private const val EVENT = "__hm_ai"
    private val ERR = Regex("[^A-Za-z0-9_.:-]")
    private class Conv { var n = 0; var askedAt = 0L }
    private val convs = ConcurrentHashMap<String, Conv>()

    /** One question/answer pair. Call [answer] or [fail] once; later calls are ignored. */
    class Turn internal constructor(
        private val c: String?, private val n: Int, private val agent: String?, private val askedAt: Long,
    ) {
        @Volatile private var done = false

        /** The agent answered. [length] = answer length in chars (0 = empty answer). */
        @JvmOverloads
        fun answer(length: Int? = null, ok: Boolean = true, error: String? = null) {
            if (done) return
            done = true
            send("answer", c, n, agent, ms = SystemClock.elapsedRealtime() - askedAt, ok = ok, error = error, len = length)
        }

        /** The agent failed (timeout, HTTP error, exception). [error] = a short machine code. */
        @JvmOverloads
        fun fail(error: String = "error") = answer(ok = false, error = error)
    }

    /** The user asked. [length] = question length in chars. Returns the turn to close. */
    @JvmStatic @JvmOverloads
    fun ask(conversationId: String? = null, length: Int? = null, agent: String? = null): Turn {
        val st = conv(conversationId)
        val n = synchronized(st) { st.n += 1; st.askedAt = SystemClock.elapsedRealtime(); st.n }
        send("ask", conversationId, n, agent, len = length)
        return Turn(conversationId, n, agent, st.askedAt)
    }

    /** Report an answer without a [Turn] handle (latency measured from the last [ask]). */
    @JvmStatic @JvmOverloads
    fun answer(conversationId: String? = null, length: Int? = null, ok: Boolean = true, error: String? = null, agent: String? = null, latencyMs: Long? = null) {
        val st = conv(conversationId)
        val ms = latencyMs ?: if (st.askedAt > 0) SystemClock.elapsedRealtime() - st.askedAt else null
        send("answer", conversationId, st.n, agent, ms = ms, ok = ok, error = error, len = length)
    }

    /** The user asked for a new answer ("regenerate" / "try again"). */
    @JvmStatic @JvmOverloads
    fun retry(conversationId: String? = null, agent: String? = null) = send("retry", conversationId, conv(conversationId).n, agent)

    /** Thumbs up (true) / down (false) on the last answer. */
    @JvmStatic @JvmOverloads
    fun feedback(up: Boolean, conversationId: String? = null, agent: String? = null) =
        send("feedback", conversationId, conv(conversationId).n, agent, rating = if (up) 1 else -1)

    /** The user asked to talk to a human. */
    @JvmStatic @JvmOverloads
    fun handoff(conversationId: String? = null, agent: String? = null) = send("handoff", conversationId, conv(conversationId).n, agent)

    private fun conv(id: String?) = convs.getOrPut(id ?: "") { Conv() }

    // Builds ONLY the whitelisted metadata keys — there is no way to pass text.
    private fun send(
        phase: String, c: String?, n: Int, agent: String?,
        ms: Long? = null, ok: Boolean? = null, error: String? = null, len: Int? = null, rating: Int? = null,
    ) {
        try {
            val p = HashMap<String, Any?>(8)
            p["p"] = phase
            c?.takeIf { it.isNotEmpty() }?.let { p["c"] = it.take(64) }
            if (n > 0) p["n"] = n
            agent?.takeIf { it.isNotEmpty() }?.let { p["a"] = it.take(40) }
            ms?.let { p["ms"] = it.coerceIn(0, 3_600_000) }
            val e = error?.take(40)?.replace(ERR, "_")?.takeIf { it.isNotEmpty() }
            if (phase == "answer") p["ok"] = if (e != null) false else (ok ?: true)
            e?.let { p["e"] = it }
            len?.let { p["len"] = it.coerceAtLeast(0) }
            rating?.let { p["r"] = it }
            HotMaps.track(EVENT, p)
        } catch (_: Throwable) { /* never break the host chat */ }
    }
}
