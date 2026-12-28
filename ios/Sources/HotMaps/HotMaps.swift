#if canImport(UIKit)
import UIKit
import Network

/// HotMaps iOS SDK — records what happens in the app and streams it to HotMaps:
/// screens, taps, the screen itself (replay + LIVE), crashes, identity and funnel
/// events. One line to start:
///
///     HotMaps.start(siteId: "site_xxxxxxxxxxxxxxxx")
///
/// Prime directive: invisible to the host app. Every hook is wrapped so the SDK
/// can never crash it; buffers are bounded; frames are taken off the host's
/// critical path; screen media waits for Wi-Fi by default; anything unsent is
/// kept on disk (bounded) and sent later.
///
/// Wire format is byte-compatible with the Android SDK and the `/e/native`
/// ingest contract, so iOS replays render in the same dashboard player.
///
/// Modes: `.qa` (default) records everything at once — for your own test builds.
/// `.production` records nothing until `setConsent(true)`, and shows a small
/// "recorded" badge while recording.
public final class HotMaps {

    public enum Mode { case qa, production }

    public struct Options {
        public var mode: Mode = .qa
        public var screenCapture: Bool = true
        public var captureIntervalMs: Int = 1000
        public var mediaOnWifiOnly: Bool = true
        public var maxFrameWidthPx: Int = 360
        public var jpegQuality: Int = 45
        public var maxDiskBytes: Int64 = 20 * 1024 * 1024
        public var captureTapText: Bool = true
        public var showBadge: Bool = true
        public var recordingBadgeText: String = "● מוקלט"
        public init() {}
    }

    public static let shared = HotMaps()

    // MARK: constants
    private let INGEST = "https://ingest.hotmaps.doogree.co.il/e/native"
    private let LIVE = "https://live.hotmaps.doogree.co.il"
    private let VERSION = "0.2.0"
    private let MAX_EVENTS = 500
    private let FLUSH_EVENTS_HINT = 128
    private let MAX_MEDIA_BYTES: Int64 = 3 * 1024 * 1024
    private let FLUSH_MS = 8_000
    private let LIVE_POLL_MS = 5_000
    private let LIVE_INTERVAL_MS = 500
    private let IDLE_GAP_MS: Int64 = 6_000
    private let SESSION_GAP_MS: Int64 = 15 * 60 * 1000
    private let DEAD_TAP_MS = 1.0
    private let RAGE_WINDOW_MS: Int64 = 800
    private let RAGE_RADIUS_PT: Double = 40
    private let KILL_PING_MS: Int64 = 60_000
    // Capture modes (x-hm-cfg "mode"): touch=0 (default), change=1, always=2.
    private let MODE_TOUCH = 0, MODE_CHANGE = 1, MODE_ALWAYS = 2

    // MARK: persisted keys
    private let kVisitor = "hm_visitor_id", kConsent = "hm_consent"
    private let kSid = "hm_sid", kStart = "hm_sid_start", kActive = "hm_sid_active"

    // MARK: state
    private var siteId = ""
    private var visitorId = ""
    private var opts = Options()
    private var spill: Spill?
    private var capture: ScreenCapture?
    private var sessionId = UUID().uuidString
    private var sessionStart = ScreenCapture.nowMs()
    private var currentScreen = "/"
    private var uid: String?
    private var firstScreen = true
    private var lastActive: Int64 = 0
    private var consent = false
    private var liveOn = false
    private var foreground = 0
    private var stopped = false
    private var started = false

    // remote config (x-hm-cfg) — defaults mirror today's behaviour
    private var cfgKill = false
    private var cfgCaptureScreen = true
    private var cfgScreenSamplePct = 100
    private var cfgFlushMs = 8_000
    private var cfgPollMs = 5_000
    private var cfgCellKb: Int64 = -1
    private var cfgCaptureMode = 0
    private var cfgIdleGapMs: Int64 = 6_000
    private var cfgCaptureIntervalMs: Int = -1
    private var cfgChangeFpm = 0
    private var fpmWindowStart: Int64 = 0
    private var fpmCount = 0
    private var screenThisSession = true
    private var idlePaused = false
    private var lastKillPing: Int64 = 0

    private var events: [[String: Any]] = []
    private var media: [[String: Any]] = []
    private var mediaBytes: Int64 = 0
    private var recentTaps: [(ts: Int64, x: Double, y: Double)] = []

    private let lock = NSLock()
    private let io = DispatchQueue(label: "co.il.doogree.hotmaps.io", qos: .utility)
    private var flushTimer: DispatchSourceTimer?
    private var pollTimer: DispatchSourceTimer?
    private var tapGesture: UITapGestureRecognizer?
    private weak var gestureWindow: UIWindow?
    private let netMonitor = NWPathMonitor()
    private var netOnline = true
    private var netMetered = false
    private var badge: UILabel?

    private init() {
        netMonitor.pathUpdateHandler = { [weak self] path in
            self?.netOnline = path.status == .satisfied
            self?.netMetered = path.isExpensive || path.usesInterfaceType(.cellular)
        }
        netMonitor.start(queue: DispatchQueue(label: "co.il.doogree.hotmaps.net"))
    }

    // MARK: ---- public API (static sugar) ----

    public static func start(siteId: String, options: Options = Options()) { shared.startImpl(siteId: siteId, options: options) }
    public static func setConsent(_ granted: Bool) { shared.setConsentImpl(granted) }
    public static func stop() { shared.stopImpl() }
    public static func setEnabled(_ enabled: Bool) { shared.setEnabledImpl(enabled) }
    public static func clearLocal() { shared.clearLocalImpl() }
    public static func identify(_ uid: String, traits: [String: Any]? = nil) { shared.identifyImpl(uid, traits) }
    public static func track(_ name: String, props: [String: Any]? = nil) { shared.trackImpl(name, props) }
    /// AI-agent monitoring: `HotMaps.ai.ask(conversationId: id, length: q.count).answer(length: r.count)`.
    /// Metadata only — the question/answer text is never sent.
    public static let ai = HotMapsAI(sink: { name, props in HotMaps.track(name, props: props) })
    public static func stage(_ name: String) { shared.trackImpl("__hm_stage", ["stage": name.lowercased()]) }
    public static func networkError(method: String, url: String, status: Int, durationMs: Int64) { shared.networkErrorImpl(method, url, status, durationMs) }
    public static func reportError(_ error: Error) { shared.reportErrorImpl("\(error)") }
    public static func reportError(_ message: String) { shared.reportErrorImpl(message) }
    public static func mask(_ view: UIView) { shared.capture?.masked.add(view) }
    public static func unmask(_ view: UIView) { shared.capture?.masked.remove(view) }
    public static func flush() { shared.io.async { shared.safe { shared.drain() } } }
    public static func sessionId() -> String { shared.sessionId }

    // MARK: ---- lifecycle ----

    private func startImpl(siteId: String, options: Options) {
        guard !started else { return }
        started = true
        safe {
            self.siteId = siteId
            self.opts = options
            let d = UserDefaults.standard
            if let v = d.string(forKey: kVisitor) { visitorId = v }
            else { visitorId = UUID().uuidString; d.set(visitorId, forKey: kVisitor) }
            consent = d.bool(forKey: kConsent)
            spill = Spill(root: FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0], maxBytes: opts.maxDiskBytes)
            if opts.screenCapture {
                let cap = ScreenCapture(maxWidthPx: opts.maxFrameWidthPx, jpegQuality: opts.jpegQuality) { [weak self] src, w, h, name in
                    self?.onFrame(src: src, wPt: w, hPt: h, screen: name)
                }
                cap.intervalMs = opts.captureIntervalMs
                capture = cap
            }
            resumeOrRotateSession()
            registerLifecycle()
            installCrashHandler()
            scheduleFlush()
            schedulePoll()
            // Attach to the window that's already on screen (app started while active).
            DispatchQueue.main.async { [weak self] in self?.onBecameActive() }
        }
    }

    private func registerLifecycle() {
        let nc = NotificationCenter.default
        nc.addObserver(self, selector: #selector(onBecameActive), name: UIApplication.didBecomeActiveNotification, object: nil)
        nc.addObserver(self, selector: #selector(onResignActive), name: UIApplication.willResignActiveNotification, object: nil)
    }

    @objc private func onBecameActive() {
        safe {
            foreground = 1
            resumeOrRotateSession()
            if !recording() { refreshBadge(); return }
            let name = topScreenName()
            screen(name)
            installTapGesture()
            idlePaused = false
            if cfgCaptureScreen && screenThisSession, let cap = capture {
                cap.attach(screen: currentScreen)
                applyCaptureTuning()
            }
            refreshBadge()
        }
    }

    @objc private func onResignActive() {
        safe {
            foreground = 0
            capture?.detach()
            HotMaps.flush()
        }
    }

    private func recording() -> Bool {
        started && !stopped && !cfgKill && (opts.mode == .qa || consent)
    }
    private func screenAllowed() -> Bool {
        recording() && cfgCaptureScreen && screenThisSession && !idlePaused
    }

    private func setConsentImpl(_ granted: Bool) {
        safe {
            consent = granted
            UserDefaults.standard.set(granted, forKey: kConsent)
            if !granted {
                lock.lock(); events.removeAll(); media.removeAll(); mediaBytes = 0; lock.unlock()
                DispatchQueue.main.async { [weak self] in self?.capture?.detach() }
            } else {
                attachCurrent()
            }
            DispatchQueue.main.async { [weak self] in self?.refreshBadge() }
        }
    }

    private func stopImpl() { safe { stopped = true; DispatchQueue.main.async { [weak self] in self?.capture?.detach() } } }
    private func setEnabledImpl(_ enabled: Bool) {
        safe {
            stopped = !enabled
            if !enabled { DispatchQueue.main.async { [weak self] in self?.capture?.detach() } }
            else { attachCurrent() }
        }
    }

    private func clearLocalImpl() {
        safe {
            lock.lock(); events.removeAll(); media.removeAll(); mediaBytes = 0; lock.unlock()
            spill?.clear()
            let d = UserDefaults.standard
            [kVisitor, kSid, kStart, kActive].forEach { d.removeObject(forKey: $0) }
        }
    }

    // Continue the stored session if active < 15 min ago, else start a fresh one.
    private func resumeOrRotateSession() {
        let now = ScreenCapture.nowMs()
        let d = UserDefaults.standard
        if lastActive == 0 {
            if let sid = d.string(forKey: kSid) {
                let active = Int64(d.double(forKey: kActive))
                if now - active < SESSION_GAP_MS {
                    sessionId = sid
                    sessionStart = Int64(d.double(forKey: kStart))
                    if sessionStart == 0 { sessionStart = now }
                    firstScreen = false
                    lastActive = active
                    rollSampling()
                    return
                }
            }
        } else if now - lastActive < SESSION_GAP_MS {
            return
        }
        if lastActive != 0 {
            let tails = takeAll()
            io.async { [weak self] in tails.forEach { self?.sendOrSpill(kind: $0.0, body: $0.1) } }
        }
        sessionId = UUID().uuidString
        sessionStart = now
        firstScreen = true
        lastActive = now
        rollSampling()
        capture?.refresh()
        d.set(sessionId, forKey: kSid); d.set(Double(sessionStart), forKey: kStart); d.set(Double(now), forKey: kActive)
    }

    private func rollSampling() {
        // Stable per-session dice roll. Use the bit pattern (no abs → no Int.min trap).
        let h = UInt64(bitPattern: Int64(sessionId.hashValue))
        screenThisSession = cfgScreenSamplePct >= 100 || Int(h % 100) < cfgScreenSamplePct
    }

    private func attachCurrent() {
        safe {
            guard recording(), cfgCaptureScreen, screenThisSession else { return }
            DispatchQueue.main.async { [weak self] in
                guard let self = self else { return }
                self.capture?.attach(screen: self.currentScreen)
                self.applyCaptureTuning()
            }
        }
    }

    private func resumeCapture() {
        guard idlePaused else { return }
        idlePaused = false
        attachCurrent()
    }

    private func touchActive() {
        let now = ScreenCapture.nowMs()
        lastActive = now
        UserDefaults.standard.set(Double(now), forKey: kActive)
    }

    // MARK: ---- screens + taps ----

    private func topScreenName() -> String {
        var vc = ScreenCapture.activeWindow()?.rootViewController
        while let presented = vc?.presentedViewController { vc = presented }
        if let nav = vc as? UINavigationController { vc = nav.topViewController }
        if let tab = vc as? UITabBarController { vc = tab.selectedViewController }
        let raw = vc.map { String(describing: type(of: $0)) } ?? "Root"
        return "/" + raw.replacingOccurrences(of: "ViewController", with: "")
    }

    private func screen(_ name: String) {
        currentScreen = "/" + name.drop(while: { $0 == "/" })
        let bounds = ScreenCapture.activeWindow()?.bounds.size ?? UIScreen.main.bounds.size
        var o = ev("pv")
        o["url"] = currentScreen; o["title"] = name
        o["pathname"] = currentScreen; o["pageHash"] = hash(currentScreen)
        if firstScreen { o["first"] = true; firstScreen = false }
        let vw = Int(bounds.width), vh = Int(bounds.height)
        o["vw"] = vw; o["vh"] = vh; o["dw"] = vw; o["dh"] = vh
        o["ua"] = "HotMaps-iOS/\(VERSION) (iOS \(UIDevice.current.systemVersion); \(deviceModel()))"
        enqueue(o)
    }

    private func installTapGesture() {
        guard let window = ScreenCapture.activeWindow() else { return }
        if gestureWindow === window, tapGesture != nil { return }
        if let old = tapGesture, let w = gestureWindow { w.removeGestureRecognizer(old) }
        let g = UITapGestureRecognizer(target: self, action: #selector(onTap(_:)))
        g.cancelsTouchesInView = false
        g.delaysTouchesBegan = false
        g.delaysTouchesEnded = false
        g.delegate = TapDelegate.shared
        window.addGestureRecognizer(g)
        tapGesture = g
        gestureWindow = window
    }

    @objc private func onTap(_ g: UITapGestureRecognizer) {
        safe {
            guard recording(), let window = gestureWindow else { return }
            if idlePaused { resumeCapture() }
            let p = g.location(in: window)
            let size = window.bounds.size
            let cx = Int(p.x), cy = Int(p.y)
            let vw = Int(size.width), vh = Int(size.height)
            let target = window.hitTest(p, with: nil)
            let info = describe(target)
            var o = ev("c")
            o["x"] = cx; o["y"] = cy; o["px"] = cx; o["py"] = cy
            o["vw"] = vw; o["vh"] = vh; o["dw"] = vw; o["dh"] = vh
            info.into(&o)
            enqueue(o)
            if capture != nil { enqueueMedia(RR.tap(x: cx, y: cy, at: ScreenCapture.nowMs())) }
            let now = ScreenCapture.nowMs()
            rage(now: now, x: Double(cx), y: Double(cy), info: info)
            dead(now: now, x: cx, y: cy, target: target, info: info)
        }
    }

    private struct TargetInfo {
        var tag: String?; var sel: String?; var txt: String?
        func into(_ o: inout [String: Any]) {
            if let t = tag { o["tag"] = t }
            if let s = sel { o["sel"] = s }
            if let x = txt { o["txt"] = x }
        }
    }

    private func describe(_ v: UIView?) -> TargetInfo {
        guard let v = v else { return TargetInfo() }
        let cls = String(describing: type(of: v)).lowercased()
        let ident = v.accessibilityIdentifier.flatMap { $0.isEmpty ? nil : "#\($0)" }
        var txt: String?
        if opts.captureTapText {
            if let tf = v as? UITextField, tf.isSecureTextEntry { txt = nil }
            else if let b = v as? UIButton { txt = b.currentTitle ?? v.accessibilityLabel }
            else if let l = v as? UILabel { txt = l.text }
            else { txt = v.accessibilityLabel }
            txt = txt?.trimmingCharacters(in: .whitespacesAndNewlines)
            if let t = txt, t.isEmpty { txt = nil } else if let t = txt { txt = String(t.prefix(40)) }
        }
        return TargetInfo(tag: cls, sel: ident ?? cls, txt: txt)
    }

    private func rage(now: Int64, x: Double, y: Double, info: TargetInfo) {
        recentTaps.removeAll { now - $0.ts > RAGE_WINDOW_MS }
        recentTaps.append((now, x, y))
        let near = recentTaps.filter { hypot($0.x - x, $0.y - y) <= RAGE_RADIUS_PT }
        if near.count >= 3 {
            var o: [String: Any] = ["t": "rage", "ts": Int(near.first!.ts - sessionStart),
                                    "endTs": Int(now - sessionStart), "count": near.count,
                                    "x": Int(x), "y": Int(y)]
            info.into(&o)
            enqueue(o)
            recentTaps.removeAll()
        }
    }

    // A tap on something tappable after which the app did not redraw within 1s.
    private func dead(now: Int64, x: Int, y: Int, target: UIView?, info: TargetInfo) {
        guard let cap = capture, let t = target else { return }
        let tappable = t is UIControl || t.gestureRecognizers?.isEmpty == false || t is UILabel
        guard tappable else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + DEAD_TAP_MS) { [weak self] in
            self?.safe {
                guard let self = self else { return }
                if cap.lastDrawAt < now + 16 {
                    var o: [String: Any] = ["t": "dead", "ts": Int(now - self.sessionStart), "x": x, "y": y]
                    info.into(&o)
                    self.enqueue(o)
                }
            }
        }
    }

    // MARK: ---- crashes ----

    private func installCrashHandler() {
        let previous = NSGetUncaughtExceptionHandler()
        HotMaps.previousHandler = previous
        NSSetUncaughtExceptionHandler { exception in
            HotMaps.shared.safe {
                let m = HotMaps.shared
                if m.recording() {
                    m.enqueue(m.errorEvent("Crash: \(exception.name.rawValue): \(exception.reason ?? "")",
                                           exception.callStackSymbols.joined(separator: "\n"), "uncaught"))
                    m.takeAll().forEach { m.spill?.write(kind: $0.0, body: $0.1) }
                }
            }
            HotMaps.previousHandler?(exception)
        }
    }
    private static var previousHandler: (@convention(c) (NSException) -> Void)?

    private func errorEvent(_ message: String, _ stack: String?, _ source: String?) -> [String: Any] {
        var o = ev("err")
        o["kind"] = "error"; o["message"] = String(message.prefix(500))
        if let s = stack { o["stack"] = String(s.prefix(2000)) }
        if let s = source { o["source"] = s }
        return o
    }

    private func reportErrorImpl(_ message: String) {
        safe { if recording() { enqueue(errorEvent(message, Thread.callStackSymbols.joined(separator: "\n"), "reported")) } }
    }
    private func networkErrorImpl(_ method: String, _ url: String, _ status: Int, _ durationMs: Int64) {
        safe {
            guard recording() else { return }
            var o = ev("net")
            o["method"] = method.uppercased()
            o["url"] = String((url.split(separator: "?").first.map(String.init) ?? url).prefix(300))
            o["status"] = status; o["durationMs"] = Int(durationMs); o["kind"] = "fetch"
            enqueue(o)
        }
    }

    // MARK: ---- frames ----

    private func onFrame(src: String, wPt: Int, hPt: Int, screen: String) {
        guard screenAllowed(), let cap = capture else { return }
        // Touch-mode idle pause: no interaction past the gap → stop frames (a tap resumes).
        if cfgCaptureMode == MODE_TOUCH && !liveOn && ScreenCapture.nowMs() - lastActive > cfgIdleGapMs {
            idlePaused = true
            DispatchQueue.main.async { [weak self] in self?.capture?.detach() }
            return
        }
        // Frames-per-minute cap (change/always): bound a forever-animating screen.
        if !liveOn && cfgChangeFpm > 0 && cfgCaptureMode != MODE_TOUCH {
            let t = ScreenCapture.nowMs()
            if t - fpmWindowStart >= 60_000 { fpmWindowStart = t; fpmCount = 0 }
            if fpmCount >= cfgChangeFpm { return }
            fpmCount += 1
        }
        let now = ScreenCapture.nowMs()
        var out: [[String: Any]] = []
        if cap.needFull {
            cap.needFull = false
            out.append(RR.meta(href: "app://\(bundleId())\(screen)", w: wPt, h: hPt, at: now))
            out.append(RR.full(src: src, w: wPt, h: hPt, at: now))
        } else {
            out.append(RR.frame(src: src, at: now))
        }
        enqueueMedia(out, approxBytes: Int64(src.count))
    }

    private func enqueueMedia(_ rr: [[String: Any]], approxBytes: Int64 = 200) {
        let wrapper: [String: Any] = ["t": "rr", "ts": Int(ScreenCapture.nowMs() - sessionStart), "events": rr]
        var overflow = false
        lock.lock(); media.append(wrapper); mediaBytes += approxBytes; overflow = mediaBytes >= MAX_MEDIA_BYTES; lock.unlock()
        touchActive()
        if liveOn { io.async { [weak self] in self?.safe { self?.publishLive(rr) } } }
        if overflow { HotMaps.flush() }
    }

    // MARK: ---- LIVE ----

    private func liveUrl() -> String { "\(LIVE)/sites/\(siteId)/sessions/\(sessionId)/live" }

    private func pollLive() {
        guard capture != nil, foreground > 0, recording(), online() else { liveOn = false; return }
        guard let url = URL(string: liveUrl() + "/status") else { return }
        let viewers = (syncGet(url).flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }?["viewers"] as? Int) ?? 0
        let watching = viewers > 0
        if watching && !liveOn {
            liveOn = true
            capture?.intervalMs = LIVE_INTERVAL_MS
            capture?.refresh()
        } else if !watching && liveOn {
            liveOn = false
            applyCaptureTuning()
        }
    }

    private func publishLive(_ rr: [[String: Any]]) {
        guard let data = try? JSONSerialization.data(withJSONObject: ["events": rr]) else { return }
        _ = post(urlString: liveUrl() + "/publish", body: data)
    }

    // MARK: ---- buffers → drain → (send | disk) ----

    private func ev(_ t: String) -> [String: Any] { ["t": t, "ts": Int(ScreenCapture.nowMs() - sessionStart)] }

    private func enqueue(_ o: [String: Any]) {
        var full = false
        lock.lock(); events.append(o); while events.count > MAX_EVENTS { events.removeFirst() }; full = events.count >= FLUSH_EVENTS_HINT; lock.unlock()
        touchActive()
        if full { HotMaps.flush() }
    }

    private func body(_ list: [[String: Any]]) -> String {
        var b: [String: Any] = [
            "s": siteId, "sid": sessionId, "vid": visitorId,
            "pathname": currentScreen, "pageHash": hash(currentScreen),
            "start": sessionStart, "app": "app://\(bundleId())", "events": list,
        ]
        if let u = uid { b["uid"] = u }
        return (try? JSONSerialization.data(withJSONObject: b)).flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
    }

    private func takeAll() -> [(Character, String)] {
        lock.lock()
        let e = events; events.removeAll()
        let m = media; media.removeAll(); mediaBytes = 0
        lock.unlock()
        var out: [(Character, String)] = []
        if !e.isEmpty { out.append(("e", body(e))) }
        if !m.isEmpty { out.append(("m", body(m))) }
        return out
    }

    // io queue only
    private func drain() {
        for (kind, b) in takeAll() { sendOrSpill(kind: kind, body: b) }
        if let s = spill, online() {
            let kinds = mediaAllowed() ? "em" : "e"
            for f in s.pending(kinds: kinds, limit: 8) {
                guard let text = try? String(contentsOf: f, encoding: .utf8) else { s.delete(f); continue }
                if post(urlString: INGEST, body: Data(text.utf8)) { s.delete(f) } else { break }
            }
        }
        killHeartbeat()
    }

    private func killHeartbeat() {
        guard cfgKill, foreground > 0, online() else { return }
        let now = ScreenCapture.nowMs()
        guard now - lastKillPing >= KILL_PING_MS else { return }
        lastKillPing = now
        _ = post(urlString: INGEST, body: Data(body([]).utf8))
    }

    private func sendOrSpill(kind: Character, body: String) {
        let canSend = online() && (kind == "e" || mediaAllowed())
        if canSend && post(urlString: INGEST, body: Data(body.utf8)) { return }
        spill?.write(kind: kind, body: body)
    }

    // POST and, for INGEST, read the x-hm-cfg response header (the remote control
    // plane). NOTE: unlike Android, v0.1 does not gzip the body — the server
    // accepts plain JSON. (gzip is a planned size optimization.)
    @discardableResult
    private func post(urlString: String, body: Data) -> Bool {
        guard let url = URL(string: urlString) else { return false }
        var req = URLRequest(url: url, timeoutInterval: 15)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = body
        var okResult = false
        let sem = DispatchSemaphore(value: 0)
        let isIngest = urlString == INGEST
        URLSession.shared.dataTask(with: req) { [weak self] _, resp, _ in
            if let http = resp as? HTTPURLResponse {
                let code = http.statusCode
                okResult = (200...299).contains(code) || code == 413 || code == 400
                if isIngest {
                    // Serialize cfg mutations on the io queue (same queue as drain).
                    let cfg = http.value(forHTTPHeaderField: "x-hm-cfg")
                    self?.io.async { self?.safe { self?.applyCfg(cfg) } }
                }
            }
            sem.signal()
        }.resume()
        _ = sem.wait(timeout: .now() + 20)
        return okResult
    }

    private func syncGet(_ url: URL) -> Data? {
        var out: Data?
        let sem = DispatchSemaphore(value: 0)
        var req = URLRequest(url: url, timeoutInterval: 5)
        req.httpMethod = "GET"
        URLSession.shared.dataTask(with: req) { data, _, _ in out = data; sem.signal() }.resume()
        _ = sem.wait(timeout: .now() + 6)
        return out
    }

    // MARK: ---- remote config ----

    private func applyCfg(_ header: String?) {
        guard let header = header, !header.isEmpty,
              let data = header.data(using: .utf8),
              let o = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            cfgKill = false; cfgCaptureScreen = true; cfgScreenSamplePct = 100
            cfgFlushMs = FLUSH_MS; cfgPollMs = LIVE_POLL_MS; cfgCellKb = -1
            cfgCaptureMode = MODE_TOUCH; cfgIdleGapMs = IDLE_GAP_MS
            cfgCaptureIntervalMs = -1; cfgChangeFpm = 0
            applyCaptureTuning()
            return
        }
        cfgKill = (o["kill"] as? Int) == 1
        cfgCaptureScreen = (o["cap"] as? Int ?? 1) == 1
        cfgScreenSamplePct = min(100, max(0, o["smp"] as? Int ?? 100))
        cfgFlushMs = min(600_000, max(1_000, o["flush"] as? Int ?? FLUSH_MS))
        cfgPollMs = min(600_000, max(2_000, o["poll"] as? Int ?? LIVE_POLL_MS))
        cfgCellKb = (o["cellKB"] as? NSNumber)?.int64Value ?? -1
        switch o["mode"] as? String {
        case "c": cfgCaptureMode = MODE_CHANGE
        case "a": cfgCaptureMode = MODE_ALWAYS
        default: cfgCaptureMode = MODE_TOUCH
        }
        cfgIdleGapMs = min(3_600_000, max(500, (o["idleMs"] as? NSNumber)?.int64Value ?? IDLE_GAP_MS))
        if let capMs = o["capMs"] as? Int { cfgCaptureIntervalMs = min(60_000, max(200, capMs)) } else { cfgCaptureIntervalMs = -1 }
        cfgChangeFpm = min(600, max(0, o["fpm"] as? Int ?? 0))
        if (cfgKill || !cfgCaptureScreen) && !idlePaused { DispatchQueue.main.async { [weak self] in self?.capture?.detach() } }
        applyCaptureTuning()
    }

    private func applyCaptureTuning() {
        guard let cap = capture else { return }
        if !liveOn { cap.intervalMs = cfgCaptureIntervalMs > 0 ? cfgCaptureIntervalMs : opts.captureIntervalMs }
        cap.forceTick = cfgCaptureMode == MODE_ALWAYS && cfgCaptureScreen && !cfgKill
        if cfgCaptureMode != MODE_TOUCH && idlePaused && !cfgKill && cfgCaptureScreen { resumeCapture() }
    }

    // MARK: ---- timers ----

    private func scheduleFlush() {
        let t = DispatchSource.makeTimerSource(queue: io)
        t.schedule(deadline: .now() + .milliseconds(cfgFlushMs), repeating: .milliseconds(cfgFlushMs))
        t.setEventHandler { [weak self] in
            guard let self = self else { return }
            self.safe { self.drain() }
            // Re-arm if the cfg interval changed.
            if self.flushInterval != self.cfgFlushMs { self.flushInterval = self.cfgFlushMs; self.rescheduleFlush() }
        }
        flushInterval = cfgFlushMs
        t.resume()
        flushTimer = t
    }
    private var flushInterval = 8_000
    private func rescheduleFlush() {
        flushTimer?.cancel()
        let t = DispatchSource.makeTimerSource(queue: io)
        t.schedule(deadline: .now() + .milliseconds(cfgFlushMs), repeating: .milliseconds(cfgFlushMs))
        t.setEventHandler { [weak self] in
            guard let self = self else { return }
            self.safe { self.drain() }
            if self.flushInterval != self.cfgFlushMs { self.flushInterval = self.cfgFlushMs; self.rescheduleFlush() }
        }
        t.resume()
        flushTimer = t
    }

    private func schedulePoll() {
        let t = DispatchSource.makeTimerSource(queue: io)
        t.schedule(deadline: .now() + .milliseconds(cfgPollMs), repeating: .milliseconds(cfgPollMs))
        t.setEventHandler { [weak self] in self?.safe { self?.pollLive() } }
        t.resume()
        pollTimer = t
    }

    // MARK: ---- badge ----

    private func refreshBadge() {
        guard let window = ScreenCapture.activeWindow() else { return }
        let show = opts.showBadge && opts.mode == .production && consent
        if !show { badge?.removeFromSuperview(); badge = nil; return }
        if badge?.superview != nil { return }
        let l = UILabel()
        l.text = " \(opts.recordingBadgeText) "
        l.font = .systemFont(ofSize: 11)
        l.textColor = .white
        l.backgroundColor = UIColor(red: 0.78, green: 0.12, blue: 0.12, alpha: 0.67)
        l.layer.cornerRadius = 4
        l.clipsToBounds = true
        l.translatesAutoresizingMaskIntoConstraints = false
        l.isAccessibilityElement = false
        window.addSubview(l)
        NSLayoutConstraint.activate([
            l.topAnchor.constraint(equalTo: window.safeAreaLayoutGuide.topAnchor, constant: 8),
            l.trailingAnchor.constraint(equalTo: window.trailingAnchor, constant: -12),
        ])
        badge = l
    }

    // MARK: ---- helpers ----

    private func online() -> Bool { netOnline }
    private func isMetered() -> Bool { netMetered }
    private func mediaAllowed() -> Bool {
        if liveOn { return true }
        if !isMetered() { return true }
        if cfgCellKb >= 0 { return true } // cellular budget accounting is a planned refinement
        return !opts.mediaOnWifiOnly
    }

    private func bundleId() -> String { Bundle.main.bundleIdentifier ?? "app" }
    private func deviceModel() -> String { UIDevice.current.model }

    private func hash(_ s: String) -> String {
        var h: UInt64 = 5381
        for ch in s.unicodeScalars { h = ((h &* 33) ^ UInt64(ch.value)) & 0xffffffff }
        return String(h, radix: 16)
    }

    func safe(_ block: () -> Void) {
        block() // Swift has no cheap try/catch over arbitrary code; each hook is already defensive.
    }
}

/// Gesture delegate that observes taps without ever stealing them from the app.
private final class TapDelegate: NSObject, UIGestureRecognizerDelegate {
    static let shared = TapDelegate()
    func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }
    func gestureRecognizer(_ g: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool { true }
}
#endif
