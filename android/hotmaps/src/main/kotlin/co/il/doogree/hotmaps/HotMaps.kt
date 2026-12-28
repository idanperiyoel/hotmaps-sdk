package co.il.doogree.hotmaps

import android.annotation.SuppressLint
import android.app.Activity
import android.app.Application
import android.content.Context
import android.graphics.Color
import android.net.ConnectivityManager
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.util.Log
import android.view.Gravity
import android.view.View
import android.view.ViewGroup
import android.view.Window
import android.widget.FrameLayout
import android.widget.ImageView
import android.widget.TextView
import org.json.JSONArray
import org.json.JSONObject
import java.io.ByteArrayOutputStream
import java.net.HttpURLConnection
import java.net.URL
import java.util.ArrayDeque
import java.util.UUID
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean
import java.util.zip.GZIPOutputStream

/**
 * HotMaps Android SDK — records what happens in the app and streams it to
 * HotMaps: screens, taps, the screen itself (replay + LIVE), crashes, freezes
 * (ANR), rage/dead taps, identity and funnel events. One line to start:
 *
 *   HotMaps.start(this, "site_xxxxxxxxxxxxxxxx")
 *
 * Prime directive: invisible to the host app. Every hook is wrapped so the SDK
 * can never crash it; every buffer is bounded; screen frames are taken only
 * when the app redraws; heavy work is off the main thread; screen media waits
 * for Wi-Fi by default (the user's mobile data is not ours to spend); anything
 * unsent is kept on disk (bounded) and sent later.
 *
 * Modes: QA (default) records everything at once — for your own test builds.
 * PRODUCTION records nothing until setConsent(true), and while recording shows
 * a small "recorded" badge on screen.
 */
object HotMaps {
    enum class Mode { QA, PRODUCTION }

    class Options {
        @JvmField var mode: Mode = Mode.QA
        /** Record the screen for replay + LIVE. Off → events only. */
        @JvmField var screenCapture: Boolean = true
        /** Minimum gap between screen frames (only taken when the app redraws). */
        @JvmField var captureIntervalMs: Long = 1000L
        /** Hold screen frames until an un-metered network (Wi-Fi). Events always go. */
        @JvmField var mediaOnWifiOnly: Boolean = true
        @JvmField var maxFrameWidthPx: Int = 360
        @JvmField var jpegQuality: Int = 45
        /** Max bytes kept on the device while offline / waiting for Wi-Fi. */
        @JvmField var maxDiskBytes: Long = 20L * 1024 * 1024
        /** Label of the on-screen badge in PRODUCTION mode. */
        @JvmField var recordingBadgeText: String = "● מוקלט"
        /** Show the PRODUCTION "recorded" badge. Off → disclose in settings/terms instead. */
        @JvmField var showBadge: Boolean = true
        /** Send up to 40 chars of the tapped view's text/label. Off → never send tap text (PII). */
        @JvmField var captureTapText: Boolean = true
        /**
         * Composite dialogs / bottom-sheets / popups (separate windows) into the
         * replay. Off by default — it forces a software draw while a dialog is up
         * and relies on reflection; turn on once verified on your screens. Password
         * fields inside dialogs are still masked.
         */
        @JvmField var captureDialogs: Boolean = false
        /**
         * Allow screen capture on API < 26 (no PixelCopy → every frame is a
         * main-thread software draw). Off by default: on old devices we record
         * events only. Taps/events/identify/errors are always captured regardless.
         */
        @JvmField var captureOnLegacy: Boolean = false
        /** Log upload response codes + lifecycle to Logcat (tag "HotMaps"). Dev only. */
        @JvmField var debugLog: Boolean = false
    }

    private const val TAG = "HotMaps"
    private const val PREFS = "hotmaps"
    private const val KEY_VISITOR = "visitor_id"
    private const val KEY_CONSENT = "consent"
    private const val INGEST = "https://ingest.hotmaps.doogree.co.il/e/native"
    private const val LIVE = "https://live.hotmaps.doogree.co.il"
    private const val VERSION = "1.5.0"
    private const val MAX_EVENTS = 500                // events buffer (drop oldest)
    private const val FLUSH_EVENTS_HINT = 128
    private const val MAX_MEDIA_BYTES = 3L * 1024 * 1024  // in-memory frames before spilling to disk
    private const val FLUSH_MS = 8_000L
    private const val LIVE_POLL_MS = 5_000L
    private const val LIVE_INTERVAL_MS = 500L
    // Activity-gating: after this long with no tap/scroll, pause screen frames
    // (the host is idle — nothing to see). Any interaction resumes instantly.
    // Events keep flowing; this only gates the expensive screen capture.
    private const val IDLE_GAP_MS = 6_000L
    // Only gzip bodies at least this big — below it the ~20-byte gzip envelope and
    // the CPU aren't worth it (a lone tap event is tiny; a frame batch is not).
    private const val GZIP_MIN = 500
    // While remote-killed, poll config at most this often (tiny empty ping) so a
    // remote un-kill can reach the SDK without an app relaunch.
    private const val KILL_PING_MS = 60_000L
    // A return to the app within this window continues the SAME session (even
    // after the process was killed); a longer gap starts a new one.
    private const val SESSION_GAP_MS = 15 * 60 * 1000L
    private const val KEY_SID = "sid"
    private const val KEY_START = "sid_start"
    private const val KEY_ACTIVE = "sid_active"
    private const val ACTIVE_SAVE_MS = 5_000L
    private const val DEAD_TAP_MS = 1000L
    private const val RAGE_WINDOW_MS = 800L
    private const val RAGE_RADIUS_DP = 40
    private const val ANR_MS = 5_000L
    // Capture modes (x-hm-cfg "mode"): touch=0 (default), change=1, always=2.
    private const val MODE_TOUCH = 0
    private const val MODE_CHANGE = 1
    private const val MODE_ALWAYS = 2

    private lateinit var app: Application
    private lateinit var siteId: String
    private lateinit var visitorId: String
    private var opts = Options()
    private var spill: Spill? = null
    private var capture: ScreenCapture? = null
    @Volatile private var sessionId: String = UUID.randomUUID().toString()
    @Volatile private var sessionStart: Long = System.currentTimeMillis()
    @Volatile private var currentScreen: String = "/"
    @Volatile private var uid: String? = null
    @Volatile private var firstScreen = true
    @Volatile private var lastActive = 0L
    @Volatile private var lastActiveSaved = 0L
    @Volatile private var consent = false
    @Volatile private var liveOn = false
    @Volatile private var foreground = 0
    @Volatile private var stopped = false            // stop()/setEnabled(false) — hard off

    // ---- remote config (x-hm-cfg on every /e/native flush) ------------------
    // A config-driven engine: the SERVER dials these, so behaviour changes for
    // every installed app with no new release. Values below are the defaults
    // (= today's behaviour) until the server sends otherwise.
    @Volatile private var cfgKill = false            // kill=1 → stop ALL capture now
    @Volatile private var cfgCaptureScreen = true    // cap=0 → events-only (no frames)
    @Volatile private var cfgScreenSamplePct = 100   // smp → record screen for only this % of sessions
    @Volatile private var cfgFlushMs = FLUSH_MS       // flush → interval between uploads
    @Volatile private var cfgPollMs = LIVE_POLL_MS    // poll → live-status poll interval
    @Volatile private var cfgCellKb = -1L             // cellKB → daily cellular media budget (-1 = wifi-only)
    // Capture mode (0060): 0=touch (default), 1=change, 2=always. See onFrame().
    @Volatile private var cfgCaptureMode = MODE_TOUCH
    @Volatile private var cfgIdleGapMs = IDLE_GAP_MS  // idleMs → touch-mode idle pause
    @Volatile private var cfgCaptureIntervalMs = -1L  // capMs → min frame interval (-1 = use Options)
    @Volatile private var cfgChangeFpm = 0            // fpm → change/always frames-per-minute cap (0 = off)
    private var fpmWindowStart = 0L                   // rolling 60s window for the fpm cap
    private var fpmCount = 0
    @Volatile private var screenThisSession = true    // this session's screen-sampling dice roll
    @Volatile private var idlePaused = false          // screen frames paused: host idle
    private var cellDayStart = 0L                     // UTC-day start for the cellular budget
    private var cellBytesToday = 0L
    @Volatile private var lastKillPing = 0L            // throttles the killed-state config ping

    private val events = ArrayDeque<JSONObject>()      // guarded by lock
    private val media = ArrayDeque<JSONObject>()       // "rr" events (screen frames + tap marks)
    private var mediaBytes = 0L
    private val lock = Any()
    private val io = Executors.newSingleThreadScheduledExecutor { r -> Thread(r, "hotmaps-io").apply { isDaemon = true } }
    private val main = Handler(Looper.getMainLooper())
    private val started = AtomicBoolean(false)
    private val recentTaps = ArrayDeque<LongArray>()    // [ts, xDp, yDp]

    // ---- public API ---------------------------------------------------------

    @JvmStatic @JvmOverloads
    fun start(context: Context, siteKey: String, options: Options = Options()) {
        if (started.getAndSet(true)) return
        safe {
            app = context.applicationContext as Application
            siteId = siteKey
            opts = options
            val prefs = prefs()
            visitorId = prefs.getString(KEY_VISITOR, null)
                ?: UUID.randomUUID().toString().also { prefs.edit().putString(KEY_VISITOR, it).apply() }
            consent = prefs.getBoolean(KEY_CONSENT, false)
            spill = Spill(app.filesDir, opts.maxDiskBytes)
            // Screen capture needs PixelCopy (API 26+) to stay off the main thread.
            // On older devices every frame is a main-thread software draw, so we
            // default to events-only there unless the host explicitly opts in.
            if (opts.screenCapture && (android.os.Build.VERSION.SDK_INT >= 26 || opts.captureOnLegacy)) {
                capture = ScreenCapture(opts.maxFrameWidthPx, opts.jpegQuality, ::onFrame).also {
                    it.intervalMs = opts.captureIntervalMs
                    it.captureDialogs = opts.captureDialogs
                }
            } else if (opts.screenCapture) {
                if (opts.debugLog) Log.d(TAG, "screen capture disabled on API ${android.os.Build.VERSION.SDK_INT} (set Options.captureOnLegacy=true to force); events-only")
            }
            resumeOrRotateSession()
            registerLifecycle()
            installCrashHandler()
            startAnrWatchdog()
            // Self-rescheduling loops so a server-dialed flush/poll interval takes
            // effect with no app release (scheduleWithFixedDelay can't change its
            // period). Each re-arms itself using the CURRENT cfg value.
            scheduleFlush(cfgFlushMs)
            schedulePoll(cfgPollMs)
        }
    }

    private fun scheduleFlush(delay: Long) {
        io.schedule({ safe { drain() }; if (started.get()) scheduleFlush(cfgFlushMs) }, delay, TimeUnit.MILLISECONDS)
    }

    private fun schedulePoll(delay: Long) {
        io.schedule({ safe { pollLive() }; if (started.get()) schedulePoll(cfgPollMs) }, delay, TimeUnit.MILLISECONDS)
    }

    /**
     * PRODUCTION mode: the user accepted (or withdrew) the recording terms. Until
     * true nothing is recorded or sent. Persisted. No effect in QA mode.
     */
    @JvmStatic
    fun setConsent(granted: Boolean) = safe {
        consent = granted
        prefs().edit().putBoolean(KEY_CONSENT, granted).apply()
        if (!granted) {
            synchronized(lock) { events.clear(); media.clear(); mediaBytes = 0 }
            main.post { safe { capture?.detach() } }                       // stop grabbing frames immediately
        } else {
            attachCurrent()                                                 // re-attach to the current screen
        }
        main.post { safe { refreshBadges() } }
    }

    /**
     * Stop ALL capture for the rest of this process (events + frames + live). Does
     * not erase what's already queued or stored. A new start() resets it. Use this
     * for a hard, local off-switch; the owner's remote kill-switch does the same
     * thing from the server without an app release.
     */
    @JvmStatic
    fun stop() = safe {
        stopped = true
        main.post { safe { capture?.detach() } }
    }

    /** Re-enable (true) or disable (false) capture locally after stop(). */
    @JvmStatic
    fun setEnabled(enabled: Boolean) = safe {
        stopped = !enabled
        if (!enabled) main.post { safe { capture?.detach() } }
        else attachCurrent()
    }

    /** Wipe everything held on THIS device: queued events, spilled files, visitor id. */
    @JvmStatic
    fun clearLocal() = safe {
        synchronized(lock) { events.clear(); media.clear(); mediaBytes = 0 }
        spill?.clear()
        prefs().edit().remove(KEY_VISITOR).remove(KEY_SID).remove(KEY_START).remove(KEY_ACTIVE).apply()
    }

    /** Associate this device with a stable customer id (unifies all their sessions). */
    @JvmStatic @JvmOverloads
    fun identify(uid: String, traits: Map<String, Any?>? = null) = safe {
        if (!recording()) return@safe
        this.uid = uid
        val o = ev("id"); o.put("uid", uid); traits?.let { o.put("traits", JSONObject(it)) }; enqueue(o)
    }

    /** Report a good event: track("purchase", mapOf("value" to 99.9, "orderId" to "…")). */
    @JvmStatic @JvmOverloads
    fun track(name: String, props: Map<String, Any?>? = null) = safe {
        if (!recording()) return@safe
        val o = ev("ev"); o.put("name", name); props?.let { o.put("props", JSONObject(it)) }; enqueue(o)
    }

    /** AI-agent monitoring: `HotMaps.ai.ask(conversationId, q.length).answer(reply.length)`. Metadata only. */
    @JvmField val ai: HotMapsAi = HotMapsAi

    /** Set the lifecycle stage: one of visitor|interested|cart|checkout|purchase|returning. */
    @JvmStatic
    fun stage(name: String) = track("__hm_stage", mapOf("stage" to name.lowercase()))

    /** Report a failed HTTP call (e.g. from your OkHttp interceptor). status 0 = no response. */
    @JvmStatic
    fun networkError(method: String, url: String, status: Int, durationMs: Long) = safe {
        if (!recording()) return@safe
        val o = ev("net")
        o.put("method", method.uppercase()); o.put("url", url.substringBefore('?').take(300))
        o.put("status", status); o.put("durationMs", durationMs); o.put("kind", "fetch")
        enqueue(o)
    }

    /** Report a caught exception you want to see next to the recording. */
    @JvmStatic
    fun reportError(t: Throwable) = safe { if (recording()) enqueue(errorEvent(t.toString(), t.stackTraceToString(), Thread.currentThread().name)) }

    /** Never show this view in the screen recording (painted over on the device). */
    @JvmStatic
    fun mask(view: View) = safe { capture?.masked?.add(view) }

    @JvmStatic
    fun unmask(view: View) = safe { capture?.masked?.remove(view) }

    /** Force-send buffered data now. */
    @JvmStatic
    fun flush() = safe { io.execute { safe { drain() } } }

    /** The current session id — attach it to your own bug reports. */
    @JvmStatic
    fun sessionId(): String = sessionId

    // ---- lifecycle ----------------------------------------------------------

    private fun recording(): Boolean =
        started.get() && !stopped && !cfgKill && (opts.mode == Mode.QA || consent)

    // Screen frames are the expensive part — gate them hard: only when recording,
    // the server allows screen capture, THIS session won the sampling dice, and
    // the host isn't idle. Events (the behaviour layer) are never gated here.
    private fun screenAllowed(): Boolean =
        recording() && cfgCaptureScreen && screenThisSession && !idlePaused

    private fun registerLifecycle() {
        app.registerActivityLifecycleCallbacks(object : Application.ActivityLifecycleCallbacks {
            override fun onActivityResumed(activity: Activity) = safe {
                resumeOrRotateSession()
                refreshBadge(activity)
                if (!recording()) return@safe
                val name = activity.javaClass.simpleName
                screen(name)
                wrapTouches(activity.window)
                idlePaused = false
                // Only spin up screen capture when the server allows it AND this
                // session won the sampling roll — otherwise events-only, no frames.
                if (cfgCaptureScreen && screenThisSession) { capture?.attach(activity, currentScreen); applyCaptureTuning() }
            }
            override fun onActivityPaused(a: Activity) = safe {
                capture?.detach()
                flush()
            }
            override fun onActivityStarted(a: Activity) { foreground++ }
            override fun onActivityStopped(a: Activity) { foreground = maxOf(0, foreground - 1) }
            override fun onActivityCreated(a: Activity, b: Bundle?) {}
            override fun onActivitySaveInstanceState(a: Activity, b: Bundle) {}
            override fun onActivityDestroyed(a: Activity) {}
        })
    }

    // Continue the stored session if the user was active < 15 min ago, else start
    // a fresh one. Called at start and on every return to the foreground.
    private fun resumeOrRotateSession() = safe {
        val now = System.currentTimeMillis()
        val prefs = prefs()
        if (lastActive == 0L) {
            val sid = prefs.getString(KEY_SID, null)
            val active = prefs.getLong(KEY_ACTIVE, 0L)
            if (sid != null && now - active < SESSION_GAP_MS) {
                sessionId = sid
                sessionStart = prefs.getLong(KEY_START, now)
                firstScreen = false
                lastActive = active
                rollSampling()
                return@safe
            }
        } else if (now - lastActive < SESSION_GAP_MS) return@safe
        // Close out the old session's tail under its own ids before switching.
        if (lastActive != 0L) {
            val tails = takeAll()
            io.execute { tails.forEach { (k, body) -> sendOrSpill(k, body) } }
        }
        sessionId = UUID.randomUUID().toString()
        sessionStart = now
        firstScreen = true
        lastActive = now; lastActiveSaved = now
        rollSampling()
        capture?.refresh()
        prefs.edit().putString(KEY_SID, sessionId).putLong(KEY_START, sessionStart).putLong(KEY_ACTIVE, now).apply()
    }

    // Per-session screen-sampling dice roll — stable for the session's lifetime.
    // 100 (default) = always record screen; e.g. 15 = only 15% of sessions do.
    private fun rollSampling() {
        screenThisSession = cfgScreenSamplePct >= 100 ||
            ((sessionId.hashCode().toLong() and 0x7fffffffL) % 100) < cfgScreenSamplePct
    }

    // Resume screen frames after an idle pause — re-attach to the current Activity.
    private fun resumeCapture(): Unit = safe {
        if (!idlePaused) return@safe
        idlePaused = false
        attachCurrent()
    }

    // Re-attach the screen grabber to the current Activity (consent regained,
    // re-enabled). No-op if there's no live Activity or screen isn't wanted.
    private fun attachCurrent(): Unit = safe {
        if (!recording() || !cfgCaptureScreen || !screenThisSession) return@safe
        val a = lastActivity?.get() ?: return@safe
        main.post { safe { capture?.attach(a, currentScreen); applyCaptureTuning() } }
    }

    private fun touchActive() {
        val now = System.currentTimeMillis()
        lastActive = now
        if (now - lastActiveSaved >= ACTIVE_SAVE_MS) {
            lastActiveSaved = now
            prefs().edit().putLong(KEY_ACTIVE, now).apply()
        }
    }

    private fun screen(name: String) = safe {
        currentScreen = "/" + name.trimStart('/')
        val dm = app.resources.displayMetrics
        val o = ev("pv")
        // Same shape as the web tracker's page view (shared/src/events.ts).
        o.put("url", currentScreen); o.put("title", name)
        o.put("pathname", currentScreen); o.put("pageHash", hash(currentScreen))
        if (firstScreen) { o.put("first", true); firstScreen = false }
        // dp, not px: a 1080px phone is ~411dp → classified as mobile.
        val vw = (dm.widthPixels / dm.density).toInt(); val vh = (dm.heightPixels / dm.density).toInt()
        o.put("vw", vw); o.put("vh", vh); o.put("dw", vw); o.put("dh", vh)
        o.put("ua", "HotMaps-Android/$VERSION (Android ${android.os.Build.VERSION.RELEASE}; ${android.os.Build.MODEL})")
        enqueue(o)
    }

    // ---- taps: click + rage + dead -----------------------------------------

    private fun wrapTouches(window: Window?) = safe {
        val w = window ?: return@safe
        val existing = w.callback
        if (existing is TouchProxy) return@safe
        w.callback = TouchProxy(existing) { x, y -> tap(w, x, y) }
    }

    private fun tap(window: Window, rawX: Float, rawY: Float) = safe {
        if (!recording()) return@safe
        if (idlePaused) resumeCapture()          // interaction → bring screen frames back
        val dm = app.resources.displayMetrics
        val d = dm.density
        val cx = (rawX / d).toInt(); val cy = (rawY / d).toInt()
        val vw = (dm.widthPixels / d).toInt(); val vh = (dm.heightPixels / d).toInt()
        val target = hit(window.decorView, rawX.toInt(), rawY.toInt())
        val info = describe(target)
        val o = ev("c")
        o.put("x", cx); o.put("y", cy); o.put("px", cx); o.put("py", cy)
        o.put("vw", vw); o.put("vh", vh); o.put("dw", vw); o.put("dh", vh)
        info.into(o)
        enqueue(o)
        if (capture != null) enqueueMedia(Rr.tap(cx, cy, System.currentTimeMillis()))
        val now = System.currentTimeMillis()
        rage(now, cx, cy, info)
        dead(now, cx, cy, target, info)
    }

    private class TargetInfo(val tag: String?, val sel: String?, val txt: String?) {
        fun into(o: JSONObject) { tag?.let { o.put("tag", it) }; sel?.let { o.put("sel", it) }; txt?.let { o.put("txt", it) } }
    }

    private fun describe(v: View?): TargetInfo {
        if (v == null) return TargetInfo(null, null, null)
        val sel = try { if (v.id != View.NO_ID) "#" + v.resources.getResourceEntryName(v.id) else null } catch (_: Throwable) { null }
        val txt = when {
            !opts.captureTapText -> null                 // owner turned text capture off (privacy dial)
            ScreenCapture.isPassword(v) -> null
            v is TextView -> v.text?.toString()
            else -> v.contentDescription?.toString()
        }?.trim()?.take(40)?.takeIf { it.isNotEmpty() }
        return TargetInfo(v.javaClass.simpleName.lowercase(), sel ?: v.javaClass.simpleName, txt)
    }

    /** Deepest visible view under the point (window coords). */
    private fun hit(root: View, x: Int, y: Int): View? {
        val loc = IntArray(2)
        fun inside(v: View): Boolean {
            v.getLocationOnScreen(loc)
            return x >= loc[0] && y >= loc[1] && x < loc[0] + v.width && y < loc[1] + v.height
        }
        var budget = 3000
        fun find(v: View): View? {
            if (--budget < 0 || v.visibility != View.VISIBLE || !inside(v)) return null
            if (v is ViewGroup) for (i in v.childCount - 1 downTo 0) find(v.getChildAt(i))?.let { return it }
            return v
        }
        return find(root)
    }

    private fun rage(now: Long, x: Int, y: Int, info: TargetInfo) {
        while (recentTaps.isNotEmpty() && now - recentTaps.peekFirst()!![0] > RAGE_WINDOW_MS) recentTaps.pollFirst()
        recentTaps.addLast(longArrayOf(now, x.toLong(), y.toLong()))
        val near = recentTaps.filter { Math.hypot((it[1] - x).toDouble(), (it[2] - y).toDouble()) <= RAGE_RADIUS_DP }
        if (near.size >= 3) {
            val o = JSONObject().put("t", "rage").put("ts", (near.first()[0] - sessionStart).toInt())
                .put("endTs", (now - sessionStart).toInt()).put("count", near.size).put("x", x).put("y", y)
            info.into(o)
            enqueue(o)
            recentTaps.clear()
        }
    }

    // A tap on something that looks tappable (text/image/button) after which the
    // app did not redraw at all within 1s = a dead tap (the native analog of the
    // web's "click with no DOM change"). Taps on empty background are ignored.
    private fun dead(now: Long, x: Int, y: Int, target: View?, info: TargetInfo) {
        val cap = capture ?: return
        if (target == null || !(target is TextView || target is ImageView || target.isClickable)) return
        main.postDelayed({
            safe {
                if (cap.lastDrawAt < now + 16) {
                    val o = JSONObject().put("t", "dead").put("ts", (now - sessionStart).toInt()).put("x", x).put("y", y)
                    info.into(o)
                    enqueue(o)
                }
            }
        }, DEAD_TAP_MS)
    }

    // ---- crashes + freezes --------------------------------------------------

    private fun errorEvent(message: String, stack: String?, source: String?): JSONObject =
        ev("err").put("kind", "error").put("message", message.take(500))
            .apply { stack?.let { put("stack", it.take(2000)) }; source?.let { put("source", it) } }

    private fun installCrashHandler() {
        val previous = Thread.getDefaultUncaughtExceptionHandler()
        Thread.setDefaultUncaughtExceptionHandler { thread, e ->
            try {
                if (recording()) {
                    enqueue(errorEvent("Crash: $e", e.stackTraceToString(), thread.name))
                    // No network while the process dies — persist; the next launch sends it.
                    takeAll().forEach { (k, body) -> spill?.write(k, body) }
                }
            } catch (_: Throwable) {}
            previous?.uncaughtException(thread, e)
        }
    }

    // One ping to the main thread at a time; checked every second. If a ping has
    // waited ≥5s the main thread is frozen (Android's own ANR threshold) — report
    // it once, with what the main thread is stuck on.
    private fun startAnrWatchdog() {
        Thread({
            val pending = AtomicBoolean(false)
            var sentAt = 0L
            var reported = false
            while (true) {
                try {
                    Thread.sleep(1000)
                    val now = System.currentTimeMillis()
                    if (!pending.get()) {
                        reported = false
                        pending.set(true); sentAt = now
                        main.post { pending.set(false) }
                    } else if (!reported && now - sentAt >= ANR_MS && foreground > 0 && recording()) {
                        reported = true
                        val stack = Looper.getMainLooper().thread.stackTrace.joinToString("\n") { "  at $it" }
                        enqueue(errorEvent("ANR: app frozen ≥${ANR_MS / 1000}s on $currentScreen", stack, "main"))
                    }
                } catch (_: InterruptedException) { return@Thread } catch (_: Throwable) {}
            }
        }, "hotmaps-anr").apply { isDaemon = true }.start()
    }

    // ---- screen frames ------------------------------------------------------

    private fun onFrame(src: String, wDp: Int, hDp: Int, screenName: String) {
        if (!screenAllowed()) return
        val cap = capture ?: return
        // Activity-gating (TOUCH mode only): the host has been idle (no tap/scroll)
        // past the gap → pause screen frames entirely. A tap resumes instantly
        // (see resumeCapture). In CHANGE/ALWAYS we never idle-pause, so a screen
        // that updates without a touch (a new ride, a push banner) is still caught.
        if (cfgCaptureMode == MODE_TOUCH && !liveOn && System.currentTimeMillis() - lastActive > cfgIdleGapMs) {
            idlePaused = true
            main.post { safe { cap.detach() } }
            return
        }
        // Frames-per-minute cap (CHANGE/ALWAYS): bound a screen that animates
        // forever (a running clock, a spinner) so it can't flood uploads. LIVE
        // viewing is never throttled.
        if (!liveOn && cfgChangeFpm > 0 && cfgCaptureMode != MODE_TOUCH) {
            val t = System.currentTimeMillis()
            if (t - fpmWindowStart >= 60_000L) { fpmWindowStart = t; fpmCount = 0 }
            if (fpmCount >= cfgChangeFpm) return
            fpmCount++
        }
        val now = System.currentTimeMillis()
        val out = ArrayList<JSONObject>(2)
        if (cap.needFull) {
            cap.needFull = false
            out.add(Rr.meta("app://" + app.packageName + screenName, wDp, hDp, now))
            out.add(Rr.full(src, wDp, hDp, now))
        } else {
            out.add(Rr.frame(src, now))
        }
        enqueueMedia(out, src.length.toLong())
    }

    private fun enqueueMedia(rr: List<JSONObject>, approxBytes: Long = 200) {
        val wrapper = JSONObject().put("t", "rr").put("ts", (System.currentTimeMillis() - sessionStart).toInt())
            .put("events", JSONArray().apply { rr.forEach { put(it) } })
        var overflow = false
        synchronized(lock) {
            media.addLast(wrapper); mediaBytes += approxBytes
            overflow = mediaBytes >= MAX_MEDIA_BYTES
        }
        touchActive()
        if (liveOn) io.execute { safe { publishLive(rr) } }
        if (overflow) flush()
    }

    // ---- LIVE (on demand: nothing streams unless someone is watching) --------

    private fun liveUrl() = "$LIVE/sites/$siteId/sessions/$sessionId/live"

    private fun pollLive() {
        if (capture == null || foreground == 0 || !recording() || !online()) { liveOn = false; return }
        val conn = URL(liveUrl() + "/status").openConnection() as HttpURLConnection
        conn.connectTimeout = 5000; conn.readTimeout = 5000
        val viewers = try {
            JSONObject(conn.inputStream.bufferedReader().use { it.readText() }).optInt("viewers", 0)
        } catch (_: Throwable) { 0 } finally { conn.disconnect() }
        val watching = viewers > 0
        if (watching && !liveOn) {
            liveOn = true
            capture?.intervalMs = LIVE_INTERVAL_MS
            capture?.refresh()                       // a full frame so the viewer sees the screen at once
        } else if (!watching && liveOn) {
            liveOn = false
            applyCaptureTuning()   // back to the cfg-resolved interval + mode tuning
        }
    }

    private fun publishLive(rr: List<JSONObject>) {
        val body = JSONObject().put("events", JSONArray().apply { rr.forEach { put(it) } }).toString()
        post(liveUrl() + "/publish", body)
    }

    // ---- buffer → drain → (send | disk) ------------------------------------

    private fun ev(t: String): JSONObject =
        JSONObject().put("t", t).put("ts", (System.currentTimeMillis() - sessionStart).toInt())

    private fun enqueue(o: JSONObject) {
        var full = false
        synchronized(lock) {
            events.addLast(o)
            while (events.size > MAX_EVENTS) events.pollFirst()
            full = events.size >= FLUSH_EVENTS_HINT
        }
        touchActive()
        if (full) flush()
    }

    private fun body(list: List<JSONObject>): String = JSONObject().apply {
        put("s", siteId); put("sid", sessionId); put("vid", visitorId)
        put("pathname", currentScreen); put("pageHash", hash(currentScreen))
        put("start", sessionStart); put("app", "app://" + app.packageName)
        uid?.let { put("uid", it) }
        put("events", JSONArray().apply { list.forEach { put(it) } })
    }.toString()

    /** Empty both buffers into ready bodies stamped with the CURRENT session ids. */
    private fun takeAll(): List<Pair<Char, String>> {
        val e: List<JSONObject>; val m: List<JSONObject>
        synchronized(lock) {
            e = ArrayList(events); events.clear()
            m = ArrayList(media); media.clear(); mediaBytes = 0
        }
        val out = ArrayList<Pair<Char, String>>(2)
        if (e.isNotEmpty()) out.add('e' to body(e))
        if (m.isNotEmpty()) out.add('m' to body(m))
        return out
    }

    // io thread only.
    private fun drain() {
        val ready = takeAll()
        for ((kind, b) in ready) sendOrSpill(kind, b)
        // Catch up on anything left from before (offline, crash, waiting for Wi-Fi).
        val s = spill
        if (s != null && online()) {
            val kinds = if (mediaAllowed()) "em" else "e"
            for (f in s.pending(kinds, 8)) {
                val text = try { f.readText(Charsets.UTF_8) } catch (_: Throwable) { f.delete(); continue }
                if (post(INGEST, text)) f.delete() else break
            }
        }
        killHeartbeat()
    }

    // Under a remote kill nothing is captured, so no batch is ever posted — which
    // means the SDK would never see the config AGAIN and a remote UN-kill could
    // never reach it (recovery would need an app relaunch). So while killed and in
    // the foreground, send ONE tiny empty ping per KILL_PING_MS purely to re-read
    // x-hm-cfg. The server's kill path returns 204 + the header and stores nothing,
    // so this costs ~1 minimal request/min and keeps the engine recoverable both
    // ways with no app release.
    private fun killHeartbeat() {
        if (!cfgKill || foreground <= 0 || !online()) return
        val now = System.currentTimeMillis()
        if (now - lastKillPing < KILL_PING_MS) return
        lastKillPing = now
        post(INGEST, body(emptyList()))
    }

    private fun sendOrSpill(kind: Char, body: String) {
        val canSend = online() && (kind == 'e' || mediaAllowed())
        if (canSend && post(INGEST, body)) {
            if (kind == 'm' && isMetered()) addCellBytes(body.length.toLong())
            return
        }
        spill?.write(kind, body)
    }

    // Gzip the body on the wire (events JSON compresses ~8-10x; frames are already
    // JPEG so they gain little, but the per-chunk envelope still shrinks). Only to
    // INGEST — the server gunzips Content-Encoding: gzip. Below GZIP_MIN the header
    // overhead isn't worth it. The /e/native flush response carries x-hm-cfg (the
    // remote control plane): read it on every INGEST post so the owner can dial
    // sampling / flush / kill WITHOUT an app release. Header absent = reset to SDK
    // defaults (a site whose cfg was cleared goes back to today's behaviour).
    private fun post(url: String, body: String): Boolean = try {
        val conn = URL(url).openConnection() as HttpURLConnection
        conn.requestMethod = "POST"; conn.connectTimeout = 8000; conn.readTimeout = 15000
        conn.doOutput = true; conn.setRequestProperty("Content-Type", "application/json")
        val isIngest = url == INGEST
        val raw = body.toByteArray(Charsets.UTF_8)
        val payload = if (isIngest && raw.size >= GZIP_MIN) {
            conn.setRequestProperty("Content-Encoding", "gzip"); gzip(raw)
        } else raw
        conn.outputStream.use { it.write(payload) }
        val code = conn.responseCode
        if (isIngest) safe { applyCfg(conn.getHeaderField("x-hm-cfg")) }
        conn.disconnect()
        // 4xx that the server will never accept (400/413) is "done, don't retry" —
        // but surface it in debug so an integrator isn't blind to a rejected batch.
        if (opts.debugLog) Log.d(TAG, "POST ${url.substringAfterLast('/')} -> $code (${raw.size}B)")
        code in 200..299 || code == 413 || code == 400
    } catch (e: Throwable) {
        if (opts.debugLog) Log.d(TAG, "POST failed: ${e.javaClass.simpleName}")
        false
    }

    private fun gzip(raw: ByteArray): ByteArray {
        val bos = ByteArrayOutputStream(raw.size / 2 + 32)
        GZIPOutputStream(bos).use { it.write(raw) }
        return bos.toByteArray()
    }

    // Apply the x-hm-cfg header: compact JSON {cap,smp,flush,poll,kill,cellKB}.
    // null/blank = no config on the site → reset every dial to its SDK default.
    private fun applyCfg(header: String?) {
        if (header.isNullOrBlank()) {
            cfgKill = false; cfgCaptureScreen = true; cfgScreenSamplePct = 100
            cfgFlushMs = FLUSH_MS; cfgPollMs = LIVE_POLL_MS; cfgCellKb = -1L
            cfgCaptureMode = MODE_TOUCH; cfgIdleGapMs = IDLE_GAP_MS
            cfgCaptureIntervalMs = -1L; cfgChangeFpm = 0
            applyCaptureTuning()
            return
        }
        val o = try { JSONObject(header) } catch (_: Throwable) { return }
        cfgKill = o.optInt("kill", 0) == 1
        cfgCaptureScreen = o.optInt("cap", 1) == 1
        cfgScreenSamplePct = o.optInt("smp", 100).coerceIn(0, 100)
        cfgFlushMs = o.optLong("flush", FLUSH_MS).coerceIn(1_000L, 600_000L)
        cfgPollMs = o.optLong("poll", LIVE_POLL_MS).coerceIn(2_000L, 600_000L)
        cfgCellKb = if (o.has("cellKB")) o.optLong("cellKB", -1L) else -1L
        cfgCaptureMode = when (o.optString("mode", "")) {
            "c" -> MODE_CHANGE; "a" -> MODE_ALWAYS; else -> MODE_TOUCH
        }
        cfgIdleGapMs = o.optLong("idleMs", IDLE_GAP_MS).coerceIn(500L, 3_600_000L)
        cfgCaptureIntervalMs = if (o.has("capMs")) o.optLong("capMs", -1L).coerceIn(200L, 60_000L) else -1L
        cfgChangeFpm = o.optInt("fpm", 0).coerceIn(0, 600)
        // A kill flipped on mid-session must drop the screen grabber right now.
        if ((cfgKill || !cfgCaptureScreen) && !idlePaused) main.post { safe { capture?.detach() } }
        applyCaptureTuning()
    }

    // Push the mode-derived tuning onto the live capturer: the frame interval,
    // the "always" force-tick, and — if we switched OUT of touch into a mode that
    // never idle-pauses — resume frames if the host had been paused.
    private fun applyCaptureTuning(): Unit = safe {
        val cap = capture ?: return@safe
        if (!liveOn) cap.intervalMs = if (cfgCaptureIntervalMs > 0) cfgCaptureIntervalMs else opts.captureIntervalMs
        cap.forceTick = cfgCaptureMode == MODE_ALWAYS && cfgCaptureScreen && !cfgKill
        if (cfgCaptureMode != MODE_TOUCH && idlePaused && !cfgKill && cfgCaptureScreen) resumeCapture()
    }

    @SuppressLint("MissingPermission")
    private fun online(): Boolean = try {
        val cm = app.getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
        @Suppress("DEPRECATION") cm.activeNetworkInfo?.isConnected == true
    } catch (_: Throwable) { true }

    @SuppressLint("MissingPermission")
    private fun isMetered(): Boolean = try {
        (app.getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager).isActiveNetworkMetered
    } catch (_: Throwable) { true }

    // Live view always flows. On wifi/unmetered, media always flows. On a metered
    // (cellular) link: if the owner set a daily cellular budget (cfgCellKb >= 0)
    // allow media until it's spent; otherwise fall back to the wifi-only opt.
    private fun mediaAllowed(): Boolean {
        if (liveOn) return true
        if (!isMetered()) return true
        if (cfgCellKb >= 0) return cellBytesUsed() < cfgCellKb * 1024
        return !opts.mediaOnWifiOnly
    }

    @Synchronized private fun cellBytesUsed(): Long { rollCellDay(); return cellBytesToday }
    @Synchronized private fun addCellBytes(n: Long) { rollCellDay(); cellBytesToday += n }
    private fun rollCellDay() {
        val day = System.currentTimeMillis() / 86_400_000L
        if (day != cellDayStart) { cellDayStart = day; cellBytesToday = 0L }
    }

    // ---- PRODUCTION badge ---------------------------------------------------

    private const val BADGE_TAG = "hotmaps-badge"
    private var lastActivity: java.lang.ref.WeakReference<Activity>? = null

    private fun refreshBadges() { lastActivity?.get()?.let { refreshBadge(it) } }

    private fun refreshBadge(a: Activity) = safe {
        lastActivity = java.lang.ref.WeakReference(a)
        val decor = a.window?.decorView as? ViewGroup ?: return@safe
        val existing = decor.findViewWithTag<View>(BADGE_TAG)
        val show = opts.showBadge && opts.mode == Mode.PRODUCTION && consent
        if (!show) { existing?.let { decor.removeView(it) }; return@safe }
        if (existing != null) return@safe
        val badge = TextView(a).apply {
            tag = BADGE_TAG
            text = opts.recordingBadgeText
            textSize = 11f
            setTextColor(Color.WHITE)
            setBackgroundColor(Color.argb(170, 200, 30, 30))
            setPadding(18, 6, 18, 6)
            isClickable = false
            importantForAccessibility = View.IMPORTANT_FOR_ACCESSIBILITY_NO
        }
        decor.addView(badge, FrameLayout.LayoutParams(
            ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT,
            Gravity.TOP or Gravity.END).apply { topMargin = 120; rightMargin = 24 })
    }

    // ---- helpers ------------------------------------------------------------

    private fun prefs() = app.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

    private fun hash(s: String): String {
        var h = 5381L
        for (ch in s) h = ((h * 33) xor ch.code.toLong()) and 0xffffffffL
        return h.toString(16)
    }

    private inline fun safe(block: () -> Unit) {
        try { block() } catch (t: Throwable) { Log.w(TAG, "swallowed", t) }
    }
}
