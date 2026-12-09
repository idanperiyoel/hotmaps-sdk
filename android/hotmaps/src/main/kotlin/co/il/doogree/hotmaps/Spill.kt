package co.il.doogree.hotmaps

import java.io.File

/**
 * Bounded on-device queue for batches that could not be sent yet (offline,
 * server unreachable, screen frames waiting for Wi-Fi, app crashing). Survives
 * process death; the next drain sends the oldest first.
 *
 * Bounded by total bytes — when full, the OLDEST local batch is dropped. This
 * only ever deletes the device's own unsent copy, never anything on the server.
 *
 * Files: "<kind>-<epochMs>-<seq>.json" where kind = e (events) | m (screen media).
 */
internal class Spill(dir: File, private val maxBytes: Long) {
    private val root = File(dir, "hotmaps-spill").also { it.mkdirs() }
    private var seq = 0

    @Synchronized
    fun write(kind: Char, body: String) {
        try {
            val f = File(root, "$kind-${System.currentTimeMillis()}-${seq++}.json")
            f.writeText(body, Charsets.UTF_8)
            trim()
        } catch (_: Throwable) { /* disk full etc. → drop, never throw */ }
    }

    /** Oldest-first files of the given kinds. */
    @Synchronized
    fun pending(kinds: String, limit: Int): List<File> =
        (root.listFiles() ?: emptyArray())
            .filter { it.name.isNotEmpty() && it.name[0] in kinds && it.name.endsWith(".json") }
            .sortedBy { it.name.substringAfter('-') }
            .take(limit)

    @Synchronized
    fun hasAny(kinds: String): Boolean =
        (root.listFiles() ?: emptyArray()).any { it.name.isNotEmpty() && it.name[0] in kinds }

    /** Delete every unsent local batch (device-side only; never touches the server). */
    @Synchronized
    fun clear() { (root.listFiles() ?: return).forEach { it.delete() } }

    private fun trim() {
        val files = (root.listFiles() ?: return).sortedBy { it.name.substringAfter('-') }
        var total = files.sumOf { it.length() }
        for (f in files) {
            if (total <= maxBytes) break
            total -= f.length()
            f.delete()
        }
    }
}
