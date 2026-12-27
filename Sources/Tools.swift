import SwiftUI
import ImageIO
import CoreLocation

enum Guide: String, CaseIterable {
    case none, thirds, golden, spiral, diagonals, centre, fine
    var label: String {
        switch self {
        case .none: return "No grid"; case .thirds: return "Rule of thirds"; case .golden: return "Golden ratio"; case .spiral: return "Golden spiral"
        case .diagonals: return "Diagonals"; case .centre: return "Centre cross"; case .fine: return "Fine grid (straight lines)"
        }
    }
}
enum CropFrame: String, CaseIterable {
    case none, r4x5, r1x1, r9x16, r16x9, r3x4
    var label: String {
        switch self {
        case .none: return "Full photo"; case .r4x5: return "4:5 Instagram post"; case .r1x1: return "1:1 Square"
        case .r9x16: return "9:16 Story or reel"; case .r16x9: return "16:9 Wide"; case .r3x4: return "3:4 Instagram grid"
        }
    }
    var ratio: CGFloat? { switch self { case .none: return nil; case .r4x5: return 0.8; case .r1x1: return 1; case .r9x16: return 9 / 16; case .r16x9: return 16 / 9; case .r3x4: return 0.75 } }
}

final class Tools: ObservableObject {
    private let d = UserDefaults.standard
    @Published var guide: Guide { didSet { d.set(guide.rawValue, forKey: "guide") } }
    @Published var crop: CropFrame = .none
    @Published var flip = 0
    @Published var clipping = false
    @Published var focus = false
    @Published var info: Bool { didSet { d.set(info, forKey: "info") } }
    init() { guide = Guide(rawValue: d.string(forKey: "guide") ?? "") ?? .none; info = d.bool(forKey: "info") }
    var any: Bool { guide != .none || crop != .none || clipping || focus }
    func off() { guide = .none; crop = .none; clipping = false; focus = false }
    func next<T: CaseIterable & Equatable>(_ v: T) -> T { let a = Array(T.allCases); return a[(a.firstIndex(of: v)! + 1) % a.count] }
}

/// Lines and crop frames, drawn on the picture itself so they follow it when zoomed.
final class GuideLayer: CALayer {
    private let dark = CAShapeLayer(), shade = CAShapeLayer(), line = CAShapeLayer()
    override init() {
        super.init()
        dark.fillRule = .evenOdd; dark.fillColor = Theme.cropMask
        for l in [shade, line] { l.fillColor = nil }
        // A dark line under a light one stays readable on white sky and on black.
        shade.strokeColor = Theme.guideShade; shade.lineWidth = 2.5
        line.strokeColor = Theme.guideLine; line.lineWidth = 1
        [dark, shade, line].forEach(addSublayer)
    }
    override init(layer: Any) { super.init(layer: layer) }
    required init?(coder: NSCoder) { fatalError() }

    func draw(_ r: CGRect, _ g: Guide, _ c: CropFrame, _ flip: Int) {
        var box = r
        let p = CGMutablePath()
        if let k = c.ratio, r.width > 0 {
            let w = min(r.width, r.height * k), h = w / k
            box = CGRect(x: r.midX - w / 2, y: r.midY - h / 2, width: w, height: h)
            let d = CGMutablePath(); d.addRect(r); d.addRect(box); dark.path = d
            p.addRect(box)
        } else { dark.path = nil }
        if r.width > 0 { Self.lines(g, box, flip, p) }
        shade.path = p; line.path = p
    }
    static func lines(_ g: Guide, _ r: CGRect, _ flip: Int, _ p: CGMutablePath) {
        func v(_ f: CGFloat) { p.move(to: CGPoint(x: r.minX + r.width * f, y: r.minY)); p.addLine(to: CGPoint(x: r.minX + r.width * f, y: r.maxY)) }
        func h(_ f: CGFloat) { p.move(to: CGPoint(x: r.minX, y: r.minY + r.height * f)); p.addLine(to: CGPoint(x: r.maxX, y: r.minY + r.height * f)) }
        switch g {
        case .none: break
        case .thirds: [1.0 / 3, 2.0 / 3].forEach { v($0); h($0) }
        case .golden: [0.382, 0.618].forEach { v($0); h($0) }
        case .centre: v(0.5); h(0.5)
        case .fine: (1..<12).forEach { v(CGFloat($0) / 12); h(CGFloat($0) / 12) }
        case .diagonals:
            // Corner to corner, plus the square-corner lines from the other two corners.
            let a = CGPoint(x: r.minX, y: r.minY), b = CGPoint(x: r.maxX, y: r.maxY), c = CGPoint(x: r.maxX, y: r.minY), d = CGPoint(x: r.minX, y: r.maxY)
            p.move(to: a); p.addLine(to: b); p.move(to: c); p.addLine(to: d)
        case .spiral:
            let phi: CGFloat = 1.618034
            var x: CGFloat = 0, y: CGFloat = 0, w = phi, t: CGFloat = 1
            var pts: [CGPoint] = []
            for i in 0..<10 {
                let s = min(w, t); var c = CGPoint.zero, a0: CGFloat = 0
                switch i % 4 {
                case 0: c = CGPoint(x: x + s, y: y + s); a0 = .pi; x += s; w -= s
                case 1: c = CGPoint(x: x, y: y + s); a0 = 1.5 * .pi; y += s; t -= s
                case 2: c = CGPoint(x: x + w - s, y: y); a0 = 0; w -= s
                default: c = CGPoint(x: x + s, y: y + t - s); a0 = .pi / 2; t -= s
                }
                for k in 0...16 { let a = a0 + .pi / 2 * CGFloat(k) / 16; pts.append(CGPoint(x: (c.x + s * cos(a)) / phi, y: c.y + s * sin(a))) }
            }
            let tall = r.height > r.width
            p.addLines(between: pts.map { q in
                var u = tall ? q.y : q.x, z = tall ? q.x : q.y
                if flip & 1 == 1 { u = 1 - u }; if flip & 2 == 2 { z = 1 - z }
                return CGPoint(x: r.minX + u * r.width, y: r.minY + z * r.height)
            })
        }
    }
}

/// Reads the pixels: blown highlights, lost shadows, sharp edges, histogram.
enum Pixels {
    struct Histogram { var r: [Float], g: [Float], b: [Float]; var blown: Double, lost: Double }
    private static let cache: NSCache<NSString, CGImage> = { let c = NSCache<NSString, CGImage>(); c.countLimit = 24; return c }()
    private static let q = DispatchQueue(label: "sift.pixels", qos: .userInitiated, attributes: .concurrent)
    static func reset() { cache.removeAllObjects() }

    private static func context(_ w: Int, _ h: Int) -> CGContext? {
        CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    }
    static func overlay(_ id: String, _ img: CGImage, clip: Bool, focus: Bool, done: @escaping (CGImage?) -> Void) {
        let key = "\(clip)\(focus)|\(id)|\(img.width)" as NSString
        if let c = cache.object(forKey: key) { done(c); return }
        q.async {
            let o = make(img, clip, focus)
            DispatchQueue.main.async { if let o { cache.setObject(o, forKey: key) }; done(o) }
        }
    }
    static func make(_ img: CGImage, _ clip: Bool, _ focus: Bool) -> CGImage? {
        let k = min(1, 2400 / CGFloat(max(img.width, img.height))), w = Int(CGFloat(img.width) * k), h = Int(CGFloat(img.height) * k)
        guard w > 8, h > 8, let src = context(w, h), let out = context(w, h) else { return nil }
        src.interpolationQuality = .high; src.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
        // The drawing owns these bytes, so it has to outlive the last read.
        defer { withExtendedLifetime((src, out)) {} }
        guard let s = src.data?.assumingMemoryBound(to: UInt8.self), let o = out.data?.assumingMemoryBound(to: UInt8.self) else { return nil }
        memset(o, 0, w * h * 4)
        func put(_ i: Int, _ r: UInt8, _ g: UInt8, _ b: UInt8) { o[i] = r; o[i + 1] = g; o[i + 2] = b; o[i + 3] = 255 }
        if clip {
            for p in 0..<(w * h) {
                let i = p * 4, a = min(s[i], s[i + 1], s[i + 2]), b = max(s[i], s[i + 1], s[i + 2])
                if a >= 253 { put(i, 255, 60, 60) } else if b <= 3 { put(i, 70, 130, 255) }
            }
        }
        if focus {
            var y = [Int32](repeating: 0, count: w * h)
            for p in 0..<(w * h) { let i = p * 4; y[p] = (Int32(s[i]) * 77 + Int32(s[i + 1]) * 150 + Int32(s[i + 2]) * 29) >> 8 }
            y.withUnsafeBufferPointer { y in
                for r in 1..<(h - 1) { for c in 1..<(w - 1) {
                    let p = r * w + c
                    // Second derivative: high only where detail is truly crisp, not on soft strong edges.
                    let l = abs(8 * y[p] - y[p - 1] - y[p + 1] - y[p - w] - y[p + w] - y[p - w - 1] - y[p - w + 1] - y[p + w - 1] - y[p + w + 1])
                    if l > 230 { put(p * 4, 60, 255, 90) }
                } }
            }
        }
        return out.makeImage()
    }
    static func histogram(_ img: CGImage) -> Histogram? {
        let w = min(400, img.width), h = max(1, img.height * w / max(1, img.width))
        guard let c = context(w, h) else { return nil }
        c.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
        defer { withExtendedLifetime(c) {} }
        guard let s = c.data?.assumingMemoryBound(to: UInt8.self) else { return nil }
        var b = [[Float]](repeating: [Float](repeating: 0, count: 128), count: 3), hi = 0, lo = 0
        for p in 0..<(w * h) {
            let i = p * 4; for k in 0..<3 { b[k][Int(s[i + k]) / 2] += 1 }
            if min(s[i], s[i + 1], s[i + 2]) >= 253 { hi += 1 }; if max(s[i], s[i + 1], s[i + 2]) <= 3 { lo += 1 }
        }
        // Scale to the tallest inner bar so one blown sky does not flatten the rest.
        let top = max(1, b.flatMap { $0[2..<126] }.max() ?? 1)
        func n(_ a: [Float]) -> [Float] { a.map { min(1, sqrt($0 / top)) } }
        return Histogram(r: n(b[0]), g: n(b[1]), b: n(b[2]), blown: Double(hi) / Double(w * h), lost: Double(lo) / Double(w * h))
    }
}

/// Everything the camera wrote into the file, read when the panel is open.
final class InfoModel: ObservableObject {
    struct Line: Identifiable { var id: String; var value: String }
    @Published var lines: [Line] = []
    @Published var hist: Pixels.Histogram?
    @Published var place: CLLocationCoordinate2D?
    private var id: String?
    func load(_ it: Item) {
        guard id != it.id else { return }
        id = it.id
        let url = it.url, kind = it.kind, files = it.files, meta = it.meta
        if kind == .video { hist = nil }
        DispatchQueue.global(qos: .userInitiated).async {
            let (l, p) = Self.read(url, kind, files, meta)
            DispatchQueue.main.async { if self.id == it.id { self.lines = l; self.place = p } }
        }
        if kind == .photo { Loader.shared.load(it, .thumb, priority: .veryHigh) { [weak self] i in
            guard let self, self.id == it.id, let i else { return }
            self.hist = Pixels.histogram(i)
        } }
    }
    static func read(_ u: URL, _ kind: Kind, _ files: [URL], _ m: Meta) -> ([Line], CLLocationCoordinate2D?) {
        var out: [Line] = []; var place: CLLocationCoordinate2D?
        func add(_ k: String, _ v: String?) { if let v, !v.isEmpty { out.append(Line(id: k, value: v)) } }
        let df = DateFormatter(); df.dateFormat = "EEE d MMM yyyy, h:mm:ss a"
        add("Taken", df.string(from: m.date))
        if kind == .photo, let s = CGImageSourceCreateWithURL(u as CFURL, nil), let p = CGImageSourceCopyPropertiesAtIndex(s, 0, nil) as? [CFString: Any] {
            let e = p[kCGImagePropertyExifDictionary] as? [CFString: Any] ?? [:], x = p[kCGImagePropertyExifAuxDictionary] as? [CFString: Any] ?? [:]
            func num(_ k: CFString) -> Double? { (e[k] as? NSNumber)?.doubleValue }
            add("Camera", m.camera)
            add("Lens", (e[kCGImagePropertyExifLensModel] as? String) ?? (x[kCGImagePropertyExifAuxLensModel] as? String))
            add("Shutter", Fmt.shutter(m.shutter).map { $0 + " s" })
            add("Aperture", Fmt.aperture(m.f))
            add("ISO", m.iso.map(String.init))
            if let f = m.focal, let length = Fmt.focal(f) {
                let full = num(kCGImagePropertyExifFocalLenIn35mmFilm).flatMap { x in
                    Fmt.whole(x) != Fmt.whole(f) ? Fmt.focal(x).map { " (\($0) full frame)" } : nil
                } ?? ""
                add("Focal length", length + full)
            }
            add("Exposure", num(kCGImagePropertyExifExposureBiasValue).map { abs($0) < 0.05 ? "0 EV" : String(format: "%+.1f EV", $0) })
            add("Mode", num(kCGImagePropertyExifExposureProgram).flatMap { [1: "Manual", 2: "Auto program", 3: "Aperture priority", 4: "Shutter priority"][Fmt.whole($0)] })
            add("Metering", num(kCGImagePropertyExifMeteringMode).flatMap { [1: "Average", 2: "Centre weighted", 3: "Spot", 4: "Multi spot", 5: "Whole scene", 6: "Partial"][Fmt.whole($0)] })
            add("White balance", num(kCGImagePropertyExifWhiteBalance).map { $0 == 0 ? "Auto" : "Manual" })
            add("Flash", num(kCGImagePropertyExifFlash).map { Fmt.whole($0) & 1 == 1 ? "Fired" : "Off" })
            add("Colour", p[kCGImagePropertyProfileName] as? String)
            if let g = p[kCGImagePropertyGPSDictionary] as? [CFString: Any], let la = (g[kCGImagePropertyGPSLatitude] as? NSNumber)?.doubleValue, let lo = (g[kCGImagePropertyGPSLongitude] as? NSNumber)?.doubleValue, la != 0 || lo != 0 {
                place = CLLocationCoordinate2D(latitude: (g[kCGImagePropertyGPSLatitudeRef] as? String) == "S" ? -la : la, longitude: (g[kCGImagePropertyGPSLongitudeRef] as? String) == "W" ? -lo : lo)
            }
        }
        if m.w > 0 { add("Size", "\(m.w) × \(m.h)" + (kind == .photo ? String(format: "  (%.0f MP)", Double(m.w) * Double(m.h) / 1_000_000) : "")) }
        let bytes = files.compactMap { f in Engine.info(f.path)?.size }.reduce(0, +)
        add("File", ByteCountFormatter.string(fromByteCount: bytes > 0 ? bytes : Engine.info(u.path)?.size ?? 0, countStyle: .file) + ", " + files.map { $0.pathExtension.uppercased() }.joined(separator: " + "))
        add("Folder", u.deletingLastPathComponent().path.replacingOccurrences(of: NSHomeDirectory(), with: "~"))
        return (out, place)
    }
}

struct InfoPanel: View {
    @EnvironmentObject var s: Store
    @ObservedObject var item: Item
    @StateObject private var m = InfoModel()
    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 8) {
                    Text(item.name).type(Theme.mono).lineLimit(1).truncationMode(.middle).textSelection(.enabled)
                    Spacer(minLength: 0)
                    IconButton("xmark", "Close information", tip: "Close (I)") { s.tools.info = false }
                }
                if let h = m.hist { HistogramView(h: h) }
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(m.lines) { l in
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text(l.id).type(Theme.small).foregroundStyle(Theme.text2).frame(width: 96, alignment: .leading)
                            Text(l.value).type(Theme.mono).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                HStack(spacing: 8) {
                    Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([item.url]) }.buttonStyle(Act.plain)
                    if let p = m.place { Button("Map") { if let u = URL(string: "https://maps.apple.com/?ll=\(p.latitude),\(p.longitude)&q=Photo") { NSWorkspace.shared.open(u) } }.buttonStyle(Act.plain) }
                }
            }.padding(16)
        }.frame(width: 280).background(Theme.surface, ignoresSafeAreaEdges: []).clipped()
            .overlay(alignment: .leading) { Theme.line.frame(width: 1) }
            .onAppear { m.load(item) }.onChange(of: item.id) { _, _ in m.load(item) }
    }
}
struct HistogramView: View {
    let h: Pixels.Histogram
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Canvas { c, z in
                func shape(_ v: [Float]) -> Path {
                    var p = Path(); p.move(to: CGPoint(x: 0, y: z.height))
                    for (i, x) in v.enumerated() { p.addLine(to: CGPoint(x: z.width * CGFloat(i) / CGFloat(v.count - 1), y: z.height * (1 - CGFloat(x)))) }
                    p.addLine(to: CGPoint(x: z.width, y: z.height)); p.closeSubpath(); return p
                }
                c.blendMode = .screen
                c.fill(shape(h.r), with: .color(Theme.histogramRed)); c.fill(shape(h.g), with: .color(Theme.histogramGreen)); c.fill(shape(h.b), with: .color(Theme.histogramBlue))
            }.frame(height: 84).background(Theme.bg).clipShape(RoundedRectangle(cornerRadius: Theme.corner))
                .accessibilityLabel("Histogram")
            HStack {
                Text("Black \(pc(h.lost))").foregroundStyle(h.lost > 0.02 ? Theme.clippingBlue : Theme.text2)
                Spacer()
                Text("White \(pc(h.blown))").foregroundStyle(h.blown > 0.02 ? Theme.drop : Theme.text2)
            }.type(Theme.mono)
        }
    }
    func pc(_ v: Double) -> String { v > 0 && v < 0.01 ? "under 1%" : "\(Int((v * 100).rounded()))%" }
}

struct ToolsMenu: View {
    @EnvironmentObject var s: Store
    @ObservedObject var t: Tools
    var body: some View {
        Menu {
            Picker("Grid  (O)", selection: $t.guide) { ForEach(Guide.allCases, id: \.self) { Text($0.label).tag($0) } }.pickerStyle(.inline)
            if t.guide == .spiral { Button("Turn the spiral  (⇧O)") { t.flip = (t.flip + 1) % 4 } }
            Picker("Crop preview  (R)", selection: $t.crop) { ForEach(CropFrame.allCases, id: \.self) { Text($0.label).tag($0) } }.pickerStyle(.inline)
            Divider()
            Toggle("Blown whites and lost blacks  (W)", isOn: $t.clipping)
            Toggle("What is in focus  (S)", isOn: $t.focus)
            if t.any { Divider(); Button("Turn all off") { t.off() } }
        } label: { MenuLabel(text: "Checks", dot: t.any) }
            .menuStyle(.button).buttonStyle(Act.ghost).menuIndicator(.hidden).fixedSize().help("Grids, crop preview, exposure and focus checks")
    }
}
