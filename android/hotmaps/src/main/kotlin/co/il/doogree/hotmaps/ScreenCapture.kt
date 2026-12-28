package co.il.doogree.hotmaps

import android.app.Activity
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.Rect
import android.os.Build
import android.os.Handler
import android.os.HandlerThread
import android.os.Looper
import android.text.InputType
import android.util.Base64
import android.view.PixelCopy
import android.view.View
import android.view.ViewGroup
import android.view.ViewTreeObserver
import android.widget.EditText
import android.widget.TextView
import java.io.ByteArrayOutputStream
import java.lang.ref.WeakReference
import java.util.Collections
import java.util.WeakHashMap
import java.util.zip.CRC32

/**
 * Screen recording for the replay + LIVE view.
 *
 * Cost discipline (the host app always wins):
 *  - A frame is taken ONLY when the app actually redrew (OnDrawListener sets a
 *    dirty flag). A still screen costs nothing.
 *  - At most one frame per [intervalMs]; a frame still being encoded makes the
 *    next tick skip (never a backlog).
 *  - PixelCopy (API 26+) copies straight from the GPU surface into a SMALL
 *    reused bitmap (~360px wide) — no full-resolution copy, no per-frame alloc.
 *    Masking, JPEG encoding and base64 all run on a background thread.
 *  - Identical frames (same bytes) are dropped.
 *
 * Privacy: password fields and views passed to HotMaps.mask() are painted over
 * on the device before the frame is encoded — those pixels never leave it.
 */
internal class ScreenCapture(
    private val maxWidthPx: Int,
    private val jpegQuality: Int,
    private val onFrame: (src: String, wDp: Int, hDp: Int, screen: String) -> Unit,
) {
    @Volatile var intervalMs: Long = 1000L
    @Volatile var needFull = true
    // "always" mode: take a frame every tick even without a redraw. Identical
    // frames are still CRC-deduped in encode(), so a static screen costs nothing.
    @Volatile var forceTick = false
    // Composite dialogs / bottom-sheets / popups (separate app windows) on top of
    // the Activity frame. Off by default: it forces a software draw while a dialog
    // is up and relies on reflecting WindowManagerGlobal, so a host opts in once
    // verified. No dialog up → unchanged (PixelCopy fast path).
    @Volatile var captureDialogs = false
    @Volatile var lastDrawAt = 0L
        private set

    private val main = Handler(Looper.getMainLooper())
    private val worker = HandlerThread("hotmaps-capture").also { it.start() }
    private val bg = Handler(worker.looper)
    private var activity: WeakReference<Activity>? = null
    private var screen = "/"
    @Volatile private var dirty = true
    @Volatile private var busy = false
    private var bitmap: Bitmap? = null
    private var lastCrc = -1L
    private var running = false
    private val black = Paint().apply { color = Color.BLACK }

    val masked: MutableSet<View> = Collections.newSetFromMap(WeakHashMap())

    private val drawListener = ViewTreeObserver.OnDrawListener {
        dirty = true
        lastDrawAt = System.currentTimeMillis()
    }

    private val tick = object : Runnable {
        override fun run() {
            if (!running) return
            try { if ((dirty || forceTick) && !busy) capture() } catch (_: Throwable) { busy = false }
            main.postDelayed(this, intervalMs)
        }
    }

    fun attach(a: Activity, screenName: String) {
        detach()
        activity = WeakReference(a)
        screen = screenName
        try { a.window?.decorView?.viewTreeObserver?.addOnDrawListener(drawListener) } catch (_: Throwable) {}
        dirty = true
        needFull = true
        if (!running) { running = true; main.post(tick) }
    }

    fun detach() {
        val a = activity?.get()
        try { a?.window?.decorView?.viewTreeObserver?.removeOnDrawListener(drawListener) } catch (_: Throwable) {}
        activity = null
        running = false
        main.removeCallbacks(tick)
    }

    /** Force a fresh full frame soon (new session, viewer joined LIVE). */
    fun refresh() { needFull = true; dirty = true; lastCrc = -1 }

    private fun capture() {
        val a = activity?.get() ?: return
        val window = a.window ?: return
        val decor = window.decorView
        val w = decor.width; val h = decor.height
        if (w <= 0 || h <= 0) return
        dirty = false
        busy = true

        val density = a.resources.displayMetrics.density
        val wDp = (w / density).toInt(); val hDp = (h / density).toInt()
        val scale = minOf(1f, maxWidthPx.toFloat() / w)
        val bw = maxOf(1, (w * scale).toInt()); val bh = maxOf(1, (h * scale).toInt())
        val bmp = bitmap?.takeIf { it.width == bw && it.height == bh }
            ?: Bitmap.createBitmap(bw, bh, Bitmap.Config.ARGB_8888).also { bitmap?.recycle(); bitmap = it }
        // Extra app windows above the Activity (dialogs / bottom-sheets / popups).
        // Only looked up when the host opted in; any reflection failure → empty.
        val extras = if (captureDialogs) extraDecors(decor) else emptyList()
        val roots = if (extras.isEmpty()) listOf(decor) else listOf(decor) + extras
        val masks = maskRects(roots, scale)
        val name = screen

        val finish = { ok: Boolean ->
            bg.post {
                try { if (ok) encode(bmp, masks, wDp, hDp, name) } catch (_: Throwable) {}
                busy = false
            }
            Unit
        }
        // Fast path (no dialog up, API 26+): GPU PixelCopy of the Activity window.
        if (Build.VERSION.SDK_INT >= 26 && extras.isEmpty()) {
            PixelCopy.request(window, bmp, { result -> finish(result == PixelCopy.SUCCESS) }, bg)
        } else {
            // Software composite (main thread): the Activity view tree, then each
            // extra window drawn on top at its screen offset. Used pre-O always,
            // and whenever a dialog is up (PixelCopy can't span windows). Misses
            // GPU-only surfaces (video) — fine for standard dispatcher UI.
            val c = Canvas(bmp); c.scale(scale, scale)
            try { decor.draw(c) } catch (_: Throwable) {}
            if (extras.isNotEmpty()) {
                val rootLoc = IntArray(2).also { decor.getLocationOnScreen(it) }
                val eLoc = IntArray(2)
                for (e in extras) {
                    try {
                        e.getLocationOnScreen(eLoc)
                        c.save(); c.translate((eLoc[0] - rootLoc[0]).toFloat(), (eLoc[1] - rootLoc[1]).toFloat())
                        e.draw(c); c.restore()
                    } catch (_: Throwable) {}
                }
            }
            finish(true)
        }
    }

    // All attached top-level app windows ABOVE the Activity decor, in z-order
    // (dialogs, bottom-sheets, spinners, popups). Reflects WindowManagerGlobal —
    // no public API exposes sibling windows — and is fully guarded: any failure
    // (or a non-List mViews on exotic ROMs) yields an empty list, so capture
    // silently falls back to the Activity-only frame.
    private fun extraDecors(activityDecor: View): List<View> {
        return try {
            val cls = Class.forName("android.view.WindowManagerGlobal")
            val wmg = cls.getMethod("getInstance").invoke(null)
            val f = cls.getDeclaredField("mViews").apply { isAccessible = true }
            @Suppress("UNCHECKED_CAST")
            val views = f.get(wmg) as? List<View>
            if (views == null) emptyList() else {
                val idx = views.indexOf(activityDecor)
                views.filterIndexed { i, v ->
                    v !== activityDecor && v.visibility == View.VISIBLE && v.windowToken != null &&
                        v.width > 0 && v.height > 0 && (idx < 0 || i > idx)
                }
            }
        } catch (_: Throwable) { emptyList() }
    }

    private fun encode(bmp: Bitmap, masks: List<Rect>, wDp: Int, hDp: Int, name: String) {
        if (masks.isNotEmpty()) {
            val c = Canvas(bmp)
            for (r in masks) c.drawRect(r, black)
        }
        val out = ByteArrayOutputStream(48 * 1024)
        bmp.compress(Bitmap.CompressFormat.JPEG, jpegQuality, out)
        val bytes = out.toByteArray()
        val crc = CRC32().apply { update(bytes) }.value
        if (crc == lastCrc && !needFull) return            // nothing visibly changed
        lastCrc = crc
        onFrame("data:image/jpeg;base64," + Base64.encodeToString(bytes, Base64.NO_WRAP), wDp, hDp, name)
    }

    /**
     * Screen rects (already scaled to the bitmap) to paint over. Main thread.
     * Walks every root (the Activity decor + any dialog/popup windows) in SCREEN
     * coordinates, relative to the first root (the Activity decor), so masked and
     * password fields are covered even when they live inside a dialog window.
     */
    private fun maskRects(roots: List<View>, scale: Float): List<Rect> {
        val out = ArrayList<Rect>()
        if (roots.isEmpty()) return out
        val loc = IntArray(2)
        val rootLoc = IntArray(2).also { roots[0].getLocationOnScreen(it) }
        var budget = 3000                                     // bound the walk on huge trees
        fun walk(v: View) {
            if (--budget < 0 || v.visibility != View.VISIBLE) return
            if (v in masked || isPassword(v)) {
                v.getLocationOnScreen(loc)
                val l = ((loc[0] - rootLoc[0]) * scale).toInt(); val t = ((loc[1] - rootLoc[1]) * scale).toInt()
                out.add(Rect(l, t, l + (v.width * scale).toInt() + 1, t + (v.height * scale).toInt() + 1))
                return
            }
            if (v is ViewGroup) for (i in 0 until v.childCount) walk(v.getChildAt(i))
        }
        for (r in roots) walk(r)
        return out
    }

    companion object {
        fun isPassword(v: View): Boolean {
            if (v !is EditText && v !is TextView) return false
            val t = (v as TextView).inputType
            val variation = t and InputType.TYPE_MASK_VARIATION
            return (t and InputType.TYPE_MASK_CLASS) == InputType.TYPE_CLASS_TEXT &&
                (variation == InputType.TYPE_TEXT_VARIATION_PASSWORD ||
                    variation == InputType.TYPE_TEXT_VARIATION_WEB_PASSWORD ||
                    variation == InputType.TYPE_TEXT_VARIATION_VISIBLE_PASSWORD) ||
                ((t and InputType.TYPE_MASK_CLASS) == InputType.TYPE_CLASS_NUMBER &&
                    (t and InputType.TYPE_MASK_VARIATION) == InputType.TYPE_NUMBER_VARIATION_PASSWORD)
        }
    }
}
