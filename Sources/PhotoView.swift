import SwiftUI
import AVFoundation

/// Draws one photo. Plain layers, so switching photos costs nothing.
final class PhotoNSView: NSView {
    private let pic = CALayer(), fx = CALayer(), guide = GuideLayer()
    private var fxKey = ""
    var tools: Tools?
    private(set) var item: Item?
    var hasPicture: Bool { pic.contents != nil }
    private var imageSize = CGSize.zero, level: Size?
    var zoom: ZoomState!, onClick: (() -> Void)?, onSwipe: ((Int) -> Void)?, clickZooms = true
    var mode: PhotoZoom = .fit, center = CGPoint(x: 0.5, y: 0.5)
    private var dragged = false, swipe: CGFloat = 0, swiped = false

    override init(frame: NSRect) {
        super.init(frame: frame); wantsLayer = true; layer?.masksToBounds = true
        pic.contentsGravity = .resize; pic.minificationFilter = .trilinear; layer?.addSublayer(pic); layer?.addSublayer(fx); layer?.addSublayer(guide)
        fx.contentsGravity = .resize; fx.magnificationFilter = .nearest
    }
    required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }
    override func layout() { super.layout(); place() }
    override func viewDidChangeBackingProperties() { super.viewDidChangeBackingProperties(); place() }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    func show(_ it: Item) {
        if item !== it {
            item = it; level = nil
            if let c = Loader.shared.cached(it, .full), mode != .fit { set(c, .full) }
            else if let c = Loader.shared.cached(it, .screen) { set(c, .screen) }
            else if let c = Loader.shared.cached(it, .thumb) { set(c, .thumb) }
            else { imageSize = .zero; noAnim { pic.contents = nil } }
        }
        if level == nil || level == .thumb {
            Loader.shared.load(it, .screen, priority: .veryHigh) { [weak self] i in if let self, self.item === it, self.level != .full, let i { self.set(i, .screen) } }
        }
        if mode != .fit, level != .full, it.kind == .photo {
            Loader.shared.load(it, .full, priority: .high) { [weak self] i in if let self, self.item === it, let i { self.set(i, .full) } }
        }
        place()
    }
    private func noAnim(_ f: () -> Void) { CATransaction.begin(); CATransaction.setDisableActions(true); f(); CATransaction.commit() }
    private func set(_ i: CGImage, _ l: Size) { level = l; imageSize = CGSize(width: i.width, height: i.height); noAnim { pic.contents = i }; place() }
    private var fit: CGSize {
        guard imageSize.width > 0, imageSize.height > 0 else { return .zero }
        let k = min(bounds.width / imageSize.width, bounds.height / imageSize.height)
        return CGSize(width: imageSize.width * k, height: imageSize.height * k)
    }
    private var backingScale: CGFloat { window?.backingScaleFactor ?? 1 }
    private var drawnSize: CGSize {
        guard imageSize.width > 0 else { return .zero }
        let pixels: CGSize
        if level != .full, let item, item.meta.w > 0, item.meta.h > 0 {
            pixels = CGSize(width: item.meta.w, height: item.meta.h)
        } else {
            pixels = imageSize
        }
        return mode.size(fit: fit, pixels: pixels, backingScale: backingScale)
    }
    private func clamp(_ c: CGPoint) -> CGPoint {
        let size = drawnSize
        func one(_ v: CGFloat, _ size: CGFloat, _ room: CGFloat) -> CGFloat { size <= room || size == 0 ? 0.5 : min(max(v, room / 2 / size), 1 - room / 2 / size) }
        return CGPoint(x: one(c.x, size.width, bounds.width), y: one(c.y, size.height, bounds.height))
    }
    private func place() {
        let size = drawnSize, c = clamp(center)
        noAnim {
            pic.contentsScale = backingScale
            let origin = CGPoint(x: bounds.midX - size.width * c.x, y: bounds.midY - size.height * c.y)
            let pixelAligned = CGPoint(x: (origin.x * backingScale).rounded() / backingScale,
                                       y: (origin.y * backingScale).rounded() / backingScale)
            pic.frame = CGRect(origin: mode == .pixels ? pixelAligned : origin, size: size)
            pic.cornerRadius = mode == .fit ? Theme.corner : 0; pic.masksToBounds = mode == .fit
            pic.magnificationFilter = mode == .pixels || size.width > fit.width * 3 ? .nearest : .linear
            fx.frame = pic.frame; guide.frame = bounds
            guide.draw(imageSize.width > 0 ? pic.frame : .zero, tools?.guide ?? .none, tools?.crop ?? .none, tools?.flip ?? 0)
        }
        effects()
    }
    /// Exposure and focus marks for the picture now on screen.
    private func effects() {
        guard let t = tools, t.clipping || t.focus, let it = item, it.kind == .photo, let l = level, l != .thumb, let img = pic.contents else {
            if fxKey != "" { fxKey = ""; noAnim { fx.contents = nil } }; return
        }
        let key = "\(it.id)|\(t.clipping)|\(t.focus)"
        guard key != fxKey else { return }
        if !fxKey.hasPrefix(it.id + "|") { noAnim { fx.contents = nil } }
        fxKey = key
        let cg = Loader.shared.cached(it, .screen) ?? (img as! CGImage)
        Pixels.overlay(it.id, cg, clip: t.clipping, focus: t.focus) { [weak self] o in if let self, self.fxKey == key { self.noAnim { self.fx.contents = o } } }
    }
    private func spot(_ e: NSEvent) -> CGPoint {
        let p = convert(e.locationInWindow, from: nil)
        guard pic.frame.width > 0 else { return CGPoint(x: 0.5, y: 0.5) }
        return CGPoint(x: min(1, max(0, (p.x - pic.frame.minX) / pic.frame.width)), y: min(1, max(0, (p.y - pic.frame.minY) / pic.frame.height)))
    }
    override func mouseDown(with e: NSEvent) { dragged = false }
    override func mouseDragged(with e: NSEvent) {
        guard mode != .fit, drawnSize.width > 0 else { return }
        dragged = true; pan(e.deltaX, e.deltaY)
    }
    private func pan(_ dx: CGFloat, _ dy: CGFloat) {
        let c = clamp(center), size = drawnSize
        guard size.width > 0, size.height > 0 else { return }
        zoom.center = clamp(CGPoint(x: c.x - dx / size.width, y: c.y - dy / size.height))
    }
    override func mouseUp(with e: NSEvent) {
        if dragged { return }
        if !clickZooms && e.clickCount < 2 { onClick?(); return }
        if mode != .fit { zoom.reset() } else if item?.kind == .photo, fit.width > 0 {
            zoom.center = spot(e); zoom.mode = .pixels
        }
    }
    override func magnify(with e: NSEvent) {
        guard fit.width > 0 else { return }
        let n = min(10, max(1, drawnSize.width / fit.width * (1 + e.magnification)))
        if mode == .fit, n > 1 { zoom.center = spot(e) }
        zoom.mode = n < 1.02 ? .fit : .magnified(n)
    }
    override func scrollWheel(with e: NSEvent) {
        if mode != .fit { pan(e.scrollingDeltaX, e.scrollingDeltaY); return }
        // Two-finger swipe: one photo per swipe, however hard.
        if e.phase == .began { swipe = 0; swiped = false }
        guard e.momentumPhase == [], e.hasPreciseScrollingDeltas else { return }
        swipe += e.scrollingDeltaX
        if !swiped, abs(swipe) > 45 { swiped = true; onSwipe?(swipe < 0 ? 1 : -1) }
    }
}

struct PhotoView: NSViewRepresentable {
    let item: Item
    @ObservedObject var zoom: ZoomState
    @ObservedObject var tools: Tools
    var clickZooms = true
    var onClick: (() -> Void)? = nil
    var onSwipe: ((Int) -> Void)? = nil
    func makeNSView(context: Context) -> PhotoNSView { PhotoNSView() }
    func updateNSView(_ v: PhotoNSView, context: Context) {
        v.tools = tools; v.zoom = zoom; v.mode = zoom.mode; v.center = zoom.center; v.clickZooms = clickZooms; v.onClick = onClick; v.onSwipe = onSwipe
        v.show(item)
    }
}

final class PlayerNSView: NSView {
    let pl = AVPlayerLayer(), guide = GuideLayer()
    var tools: Tools?
    private var watch: NSKeyValueObservation?
    override init(frame: NSRect) {
        super.init(frame: frame); wantsLayer = true; layer?.addSublayer(pl); layer?.addSublayer(guide); pl.videoGravity = .resizeAspect
        watch = pl.observe(\.videoRect) { [weak self] _, _ in DispatchQueue.main.async { self?.lines() } }
    }
    func lines() { CATransaction.begin(); CATransaction.setDisableActions(true); guide.frame = bounds; guide.draw(pl.videoRect, tools?.guide ?? .none, tools?.crop ?? .none, tools?.flip ?? 0); CATransaction.commit() }
    override var isFlipped: Bool { true }
    required init?(coder: NSCoder) { fatalError() }
    override func layout() { super.layout(); CATransaction.begin(); CATransaction.setDisableActions(true); pl.frame = bounds; CATransaction.commit(); lines() }
}
struct PlayerView: NSViewRepresentable {
    let player: AVPlayer
    @ObservedObject var tools: Tools
    func makeNSView(context: Context) -> PlayerNSView { let v = PlayerNSView(); v.pl.player = player; return v }
    func updateNSView(_ v: PlayerNSView, context: Context) { v.tools = tools; v.lines() }
}

/// A small picture for the strip and the grid.
final class ThumbModel: ObservableObject {
    @Published var image: CGImage?
    private var id: String?
    func load(_ it: Item) {
        guard id != it.id || image == nil else { return }
        id = it.id; image = Loader.shared.cached(it, .thumb)
        if image == nil { Loader.shared.load(it, .thumb, priority: .high) { [weak self] i in if self?.id == it.id { self?.image = i } } }
    }
}
struct Thumb: View {
    let item: Item
    var whole = false       // show the full frame instead of filling the box
    @StateObject private var m = ThumbModel()
    var body: some View {
        ZStack {
            Theme.raised
            if let i = m.image { Image(decorative: i, scale: 2).resizable().interpolation(.medium).aspectRatio(contentMode: whole ? .fit : .fill) }
        }.onAppear { m.load(item) }
    }
}
