#if canImport(UIKit)
import UIKit

/// Grabs the key window as a JPEG every tick and hands it back as a rrweb data
/// URL. The host app's redraw cadence isn't observable without private hooks, so
/// unlike Android (which captures on redraw) this ticks on a timer; the HotMaps
/// core still gates frequency (interval, idle-pause in touch mode, frames-per-
/// minute cap), so the effective behaviour matches.
///
/// Layout size (`w`/`h`) is reported in POINTS (already density-independent, like
/// Android dp); the JPEG is downscaled to `maxWidthPx` for bytes — the player
/// scales the image to the layout box.
final class ScreenCapture {
    var intervalMs: Int = 1000 { didSet { if timer != nil { restart() } } }
    var forceTick = false
    var needFull = true
    /// Views painted over (never leave the device): secure fields are auto-added.
    let masked = NSHashTable<UIView>.weakObjects()
    private(set) var lastDrawAt: Int64 = 0

    private let maxWidthPx: CGFloat
    private let jpegQuality: CGFloat
    private let onFrame: (_ src: String, _ wPt: Int, _ hPt: Int, _ screen: String) -> Void
    private var timer: Timer?
    private var screenName = "/"
    private let encodeQ = DispatchQueue(label: "co.il.doogree.hotmaps.capture", qos: .utility)

    init(maxWidthPx: Int, jpegQuality: Int,
         onFrame: @escaping (_ src: String, _ wPt: Int, _ hPt: Int, _ screen: String) -> Void) {
        self.maxWidthPx = CGFloat(maxWidthPx)
        self.jpegQuality = CGFloat(jpegQuality) / 100.0
        self.onFrame = onFrame
    }

    func attach(screen: String) {
        screenName = screen
        needFull = true
        start()
    }

    func detach() {
        timer?.invalidate()
        timer = nil
    }

    /// Force the next frame to be a full snapshot (new screen / live viewer joined).
    func refresh() { needFull = true }

    private func start() {
        guard timer == nil else { return }
        restart()
    }

    private func restart() {
        timer?.invalidate()
        let t = Timer(timeInterval: Double(intervalMs) / 1000.0, repeats: true) { [weak self] _ in
            self?.tick()
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func tick() {
        // Render must happen on the main thread.
        guard Thread.isMainThread else { DispatchQueue.main.async { [weak self] in self?.tick() }; return }
        guard let window = Self.activeWindow() else { return }
        let sizePt = window.bounds.size
        guard sizePt.width > 0, sizePt.height > 0 else { return }
        let scale = min(1.0, maxWidthPx / max(1, sizePt.width))
        let pxSize = CGSize(width: floor(sizePt.width * scale), height: floor(sizePt.height * scale))

        let fmt = UIGraphicsImageRendererFormat()
        fmt.scale = 1 // we already downscaled; keep it at 1x so pxSize is literal
        fmt.opaque = true
        let img = UIGraphicsImageRenderer(size: pxSize, format: fmt).image { ctx in
            window.drawHierarchy(in: CGRect(origin: .zero, size: pxSize), afterScreenUpdates: false)
            // Paint over masked + secure views.
            ctx.cgContext.setFillColor(UIColor(white: 0.12, alpha: 1).cgColor)
            for v in Self.maskTargets(in: window, extra: masked.allObjects) {
                let r = v.convert(v.bounds, to: window)
                ctx.cgContext.fill(CGRect(x: r.minX * scale, y: r.minY * scale, width: r.width * scale, height: r.height * scale))
            }
        }
        lastDrawAt = Self.nowMs()
        let wPt = Int(sizePt.width), hPt = Int(sizePt.height)
        let name = screenName
        encodeQ.async { [weak self] in
            guard let self = self, let jpeg = img.jpegData(compressionQuality: self.jpegQuality) else { return }
            let src = "data:image/jpeg;base64," + jpeg.base64EncodedString()
            // The core reads `needFull` to choose meta+full vs an incremental frame.
            self.onFrame(src, wPt, hPt, name)
        }
    }

    // MARK: helpers

    static func nowMs() -> Int64 { Int64(Date().timeIntervalSince1970 * 1000) }

    static func activeWindow() -> UIWindow? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        for scene in scenes where scene.activationState == .foregroundActive {
            if let key = scene.windows.first(where: { $0.isKeyWindow }) ?? scene.windows.first { return key }
        }
        return scenes.first?.windows.first
    }

    /// Secure text fields auto-mask; the host can add more via HotMaps.mask(_:).
    private static func maskTargets(in root: UIView, extra: [UIView]) -> [UIView] {
        var out = extra
        func walk(_ v: UIView) {
            if let tf = v as? UITextField, tf.isSecureTextEntry { out.append(tf) }
            for c in v.subviews { walk(c) }
        }
        walk(root)
        return out
    }
}
#endif
