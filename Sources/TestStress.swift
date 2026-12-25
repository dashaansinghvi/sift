import AppKit
import AVFoundation
import SwiftUI

/// Hard use, never shown on a screen: many folders, many keys, folders changed while they load, files and disks that go away.
/// `SIFT_STRESS=opens|keys|look Sift --selftest <empty folder> <folder of JPGs>`, with SIFT_SECONDS, SIFT_SEED, SIFT_OPENS, SIFT_VIDEO, SIFT_BIG (a real camera JPG).
/// `look` never decides anything, so it is safe with any version of the app. When the app dies the last keys are printed with the place it died in.
enum Stress {
    struct Dice { var x: UInt64
        mutating func next() -> UInt64 { x &+= 0x9E3779B97F4A7C15; var z = x; z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9; z = (z ^ (z >> 27)) &* 0x94D049BB133111EB; return z ^ (z >> 31) }
        mutating func n(_ k: Int) -> Int { Int(next() % UInt64(max(1, k))) }
        mutating func one<T>(_ a: [T]) -> T { a[n(a.count)] }
        mutating func odds(_ k: Int) -> Bool { n(k) == 0 }
    }
    static let env = ProcessInfo.processInfo.environment
    static var ready: (Store) -> Void = { _ in }
    static func spin(_ s: Double) { autoreleasepool { _ = RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(s)) } }
    static func megabytes() -> Int {
        var i = task_vm_info_data_t(), n = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let r = withUnsafeMutablePointer(to: &i) { $0.withMemoryRebound(to: integer_t.self, capacity: Int(n)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &n) } }
        return r == KERN_SUCCESS ? Int(i.phys_footprint >> 20) : 0
    }

    // MARK: made-up photos

    private static func be(_ v: UInt32, _ n: Int) -> [UInt8] { (0..<n).reversed().map { UInt8(truncatingIfNeeded: v >> (8 * UInt32($0))) } }
    /// A small picture with camera data as a camera writes it. `odd`: numbers no camera should write, but some files have.
    static func jpeg(_ w: Int = 60, _ h: Int = 40, date: Date? = nil, exposure: (UInt32, UInt32) = (1, 250), f: (UInt32, UInt32) = (28, 10), focal: (UInt32, UInt32) = (50, 1)) -> Data {
        let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        c.setFillColor(CGColor(srgbRed: CGFloat(w % 7) / 7, green: CGFloat(h % 5) / 5, blue: 0.4, alpha: 1)); c.fill(CGRect(x: 0, y: 0, width: w, height: h))
        let d = NSMutableData(), x = CGImageDestinationCreateWithData(d, "public.jpeg" as CFString, 1, nil)!
        CGImageDestinationAddImage(x, c.makeImage()!, nil); CGImageDestinationFinalize(x)
        let day = Array((date.map(Fmt.exif.string) ?? "2026:06:04 10:00:00").utf8) + [0]
        let tags: [(UInt32, UInt32, [UInt8])] = [(0x829a, 5, be(exposure.0, 4) + be(exposure.1, 4)), (0x829d, 5, be(f.0, 4) + be(f.1, 4)), (0x9003, 2, day), (0x920a, 5, be(focal.0, 4) + be(focal.1, 4))]
        var t: [UInt8] = [0x4d, 0x4d, 0, 42] + be(8, 4) + be(1, 2) + be(0x8769, 2) + be(4, 2) + be(1, 4) + be(26, 4) + be(0, 4) + be(UInt32(tags.count), 2), values: [UInt8] = []
        for (tag, type, v) in tags { t += be(tag, 2) + be(type, 2) + be(type == 2 ? UInt32(v.count) : 1, 4) + be(UInt32(26 + 2 + 12 * tags.count + 4 + values.count), 4); values += v }
        let body = Array("Exif".utf8) + [0, 0] + t + be(0, 4) + values, plain = d as Data
        return plain.prefix(2) + Data([0xff, 0xe1] + be(UInt32(body.count + 2), 2) + body) + plain.dropFirst(2)
    }
    /// The same file, saying that it has no height.
    static func flat(_ j: Data) -> Data {
        var b = [UInt8](j), i = 2
        while i + 9 < b.count, b[i] == 0xff { let n = Int(b[i + 2]) << 8 | Int(b[i + 3]); if (0xc0...0xc2).contains(b[i + 1]) { b[i + 5] = 0; b[i + 6] = 0; break }; i += 2 + n }
        return Data(b)
    }
    static let start = Fmt.exif.date(from: "2026:06:04 10:00:00")!
    enum Sort: Int, CaseIterable { case bursts, raw, videos, broken, empty, nested, big, twins, odd, many }
    /// One folder of each sort. Returns where it is.
    static func make(_ sort: Sort, _ dir: URL, _ d: inout Dice, count: Int? = nil) -> URL {
        let fm = FileManager.default; try! fm.createDirectory(at: dir, withIntermediateDirectories: true)
        func put(_ n: String, _ data: Data) { let u = dir.appendingPathComponent(n); try? fm.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true); try! data.write(to: u) }
        func bursts(_ n: Int, _ prefix: String = "", raw: Bool = false) {
            var t = start, k = 0
            while k < n { let run = 1 + d.n(9); for _ in 0..<run where k < n { let up = d.odds(3), j = jpeg(up ? 40 : 60, up ? 60 : 40 + d.n(9), date: t); let name = prefix + String(format: "IMG_%04d", k)
                put(name + ".JPG", j); if raw { put(name + ".CR3", d.odds(3) ? Data("raw".utf8) : j); if d.odds(4) { put(name + ".xmp", Data("<x/>".utf8)) } }; k += 1; t += Double(d.n(3)) }; t += Double(5 + d.n(200)) }
        }
        func video(_ n: String) { if let v = env["SIFT_VIDEO"] { try? fm.copyItem(at: URL(fileURLWithPath: v), to: dir.appendingPathComponent(n)) } }
        switch sort {
        case .bursts: bursts(count ?? 40 + d.n(60))
        case .raw: bursts(count ?? 30, raw: true); for k in 0..<6 { put("R_\(k).NEF", jpeg(80, 60, date: start + Double(k * 50))) }
        case .videos: bursts(12); video("MVI_1.MOV"); video("MVI_2.mp4"); put("MVI_3.mov", Data("no video".utf8)); put("MVI_4.mp4", Data()); put("OLD.AVI", Data("x".utf8))
        case .broken:
            bursts(8); let j = jpeg(600, 400); put("empty.jpg", Data()); put("half.jpg", j.prefix(j.count / 2)); put("head.jpg", j.prefix(200)); put("text.png", Data("hello".utf8)); put("text.cr3", Data(repeating: 7, count: 5000)); put("text.heic", Data("ftyp".utf8)); put("flat.jpg", flat(j))
            try? fm.createDirectory(at: dir.appendingPathComponent("folder.jpg"), withIntermediateDirectories: true); try? fm.createSymbolicLink(at: dir.appendingPathComponent("link.jpg"), withDestinationURL: dir.appendingPathComponent("nowhere.jpg"))
            put("shut.jpg", j); chmod(dir.appendingPathComponent("shut.jpg").path, 0)
        case .empty: if d.odds(2) { put("notes.txt", Data("x".utf8)) }
        case .nested: for a in 0..<4 { bursts(8, "100CANON/\(a)/deep/er/") }
        case .big:
            bursts(4); put("wide.jpg", jpeg(9000, 20)); put("tall.jpg", jpeg(10, 9000)); put("dot.png", jpeg(1, 1))
            if let b = env["SIFT_BIG"] { for k in 0..<6 { try? fm.copyItem(at: URL(fileURLWithPath: b), to: dir.appendingPathComponent("DSC_\(k).jpg")) } }
        case .twins:
            // Same name but for capitals or accents. Most disks here keep one of the two; a card or a case-sensitive disk keeps both.
            for (a, b) in [("IMG_1.jpg", "img_1.JPG"), ("Kelvin.jpg", "\u{212A}elvin.jpg"), ("e\u{301}t\u{e9}.jpg", "\u{e9}t\u{e9}.jpg"), ("clip.jpg", "clip.mov")] { put(a, jpeg(61, 40)); put(b, jpeg(62, 40)) }; bursts(6)
        case .odd:
            for (k, v) in [(0, 1), (0, 0), (1, 0), (UInt32.max, 1), (1, UInt32.max), (UInt32.max, UInt32.max)].enumerated() { put("ODD_\(k).JPG", jpeg(date: start + Double(k * 9), exposure: v, f: v, focal: v)) }; bursts(6)
        case .many: bursts(count ?? 3000)
        }
        return dir
    }

    // MARK: the window and the keys

    static var window: NSWindow!
    static var trail: [String] = []
    private static weak var on: Store?
    static func now() -> String { on.map { "[\($0.stage) \($0.view) \($0.filter) \($0.visible.count) of \($0.items.count) shown, at \($0.currentIndex ?? -1)]" } ?? "" }
    static func show(_ s: Store) {
        let a = NSApplication.shared; _ = a.setActivationPolicy(.prohibited)
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1440, height: 852), styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false; on = s
        window.contentView = NSHostingView(rootView: Root().environmentObject(s)); draw()
        guard !window.isVisible, !a.isActive else { print("the window may not be on screen"); exit(3) }
    }
    static func draw() { if trail.last != "·" { trail.append("·") }; autoreleasepool { window?.contentView?.layoutSubtreeIfNeeded(); window?.displayIfNeeded() } }
    static func press(_ s: Store, _ c: String, _ code: UInt16, cmd: Bool = false, shift: Bool = false, alt: Bool = false, ctrl: Bool = false, held: Bool = false) {
        trail.append((cmd ? "cmd " : "") + (shift ? "shift " : "") + (alt ? "alt " : "") + (ctrl ? "ctrl " : "") + (held ? "held " : "") + (c.isEmpty ? "#\(code)" : c)); if trail.count > 60 { trail.removeFirst() }
        _ = s.key(c, code: code, cmd: cmd, shift: shift, alt: alt, ctrl: ctrl, held: held)
    }
    /// Keys that only look: nothing is decided, copied, moved or trashed.
    static func lookKey(_ s: Store, _ d: inout Dice) {
        if d.odds(4) { press(s, d.one(["e", "c", "g", "z", "i", "o", "r", "w", "s", "m", "j", "l", "k", ",", ".", "b", "-", "=", "?"]), 999, shift: d.odds(8)); return }
        if d.odds(9) { press(s, d.one(["a", "u", "p", "x", "v", "0", "1", "a", "a"]), 999, ctrl: true); return }
        let up: [UInt16] = s.view == .grid ? [123, 124, 124, 125, 126, 49] : [123, 124, 124, 49, 53]
        press(s, "", d.one(up), shift: d.odds(5), held: d.odds(6))
    }
    static func anyKey(_ s: Store, _ d: inout Dice) {
        switch d.n(20) {
        case 0...6: lookKey(s, &d)
        case 7...11: press(s, "", d.one([125, 126, 36, 51, 125, 36]))
        case 12, 13: press(s, d.one(["p", "x", "u", "p", "x"]), 999)
        case 14: press(s, String(d.n(6)), 999, shift: d.odds(3))
        case 15: press(s, "z", 6, cmd: true, shift: d.odds(3))
        case 16: press(s, d.one(["v", "v", "c", "t"]), 999)
        case 17: press(s, String(1 + d.n(4)), 999, alt: true)
        case 18: press(s, d.one(["r", "=", "-"]), 999, cmd: true)
        default: press(s, d.one(["t", "p", ""]), d.one([999, 53, 36]))
        }
    }
    static func menus(_ s: Store, _ d: inout Dice) {
        trail.append("menu")
        switch d.n(14) {
        case 0: s.sort = d.one(SortBy.allCases); case 1: s.section = d.one(SectionBy.allCases); case 2: s.typeFilter = d.one(TypeFilter.allCases)
        case 3: s.filter = d.one(Filter.allCases); case 4: s.minStars = d.n(4); case 5: s.clearFilters(); case 6: s.addAlbum(d.one(["Food", "Trip", "x/y"])); case 7: s.albumFilter = s.albums.isEmpty ? nil : d.one(s.albums)
        case 8: s.showSend.toggle(); case 9: s.changeSending(split: d.one(SplitBy.allCases)); case 10: s.changeSending(mode: d.one([.copy, .move])); case 11: s.changeSending(moveRejects: d.odds(2))
        case 12: s.putBack(); default: if let i = s.visible.isEmpty ? nil : d.one(s.visible) { s.currentID = i.id }
        }
    }
    static func resize(_ d: inout Dice) { window?.setContentSize(d.one([NSSize(width: 1180, height: 600), NSSize(width: 1440, height: 852), NSSize(width: 2560, height: 1400), NSSize(width: 1512, height: 945)])); draw() }

    // MARK: the runs

    static func run() -> Never {
        for g in [SIGTRAP, SIGILL, SIGABRT, SIGSEGV, SIGBUS] { signal(g) { g in
            print("DIED signal \(g), \(Stress.now()) \(Stress.trail.suffix(30).joined(separator: ", "))"); fflush(stdout); var f = [UnsafeMutableRawPointer?](repeating: nil, count: 200); let n = backtrace(&f, 200); backtrace_symbols_fd(&f, n, 1); _exit(99) } }
        setvbuf(stdout, nil, _IOLBF, 0)
        guard Bundle.main.bundleIdentifier?.hasPrefix("local.sift.test") == true else { exit(2) }
        let a = CommandLine.arguments, root = URL(fileURLWithPath: a[a.firstIndex(of: "--selftest")! + 1]).standardizedFileURL
        guard SelfTest.ls(root).isEmpty else { print("test folder must be empty"); exit(2) }
        UserDefaults.standard.set(true, forKey: "firstRunGuideDone")
        let mode = env["SIFT_STRESS"]!, seed = UInt64(env["SIFT_SEED"] ?? "1")!, seconds = Double(env["SIFT_SECONDS"] ?? "50")!
        var d = Dice(x: seed), s = Store(home: root.appendingPathComponent("home")); ready(s); s.askRestored = { _ in true }
        // How long the screen would have stood still.
        var beat = Date(), stall = 0.0, asleep = true; let lock = NSLock()
        Thread.detachNewThread { while true { Thread.sleep(forTimeInterval: 0.05); let t = Date(); DispatchQueue.main.async { let w = Date().timeIntervalSince(t); lock.lock(); if !asleep { stall = max(stall, w) }; lock.unlock() } } }
        _ = beat; beat = Date()
        show(s)
        let began = Date(), look = mode == "look"; var opens = 0, keys = 0, peak = 0, cut = 0
        func measure() { peak = max(peak, megabytes()) }
        func wait(_ t: Double) { let e = Date().addingTimeInterval(t); while Date() < e { spin(0.004); draw() } }
        func opened(_ u: URL) { opens += 1; trail.append("open \(u.lastPathComponent)"); s.open(u, reconcileOnOpen: d.odds(2)) }
        /// Waits for all file work. A long queue is fine, one that stands still is not.
        func quiet() { var e = Date().addingTimeInterval(30), was = s.pending; while s.pending > 0 || s.stage == .scanning { spin(0.005); if s.pending != was { was = s.pending; e = Date().addingTimeInterval(30) }; if Date() > e { print("FAIL  nothing has moved for 30 s: \(s.stage) \(s.pending)"); exit(1) } } }
        func watched(_ on: Bool) { lock.lock(); asleep = !on; lock.unlock() }

        if mode == "opens" {
            let goal = Int(env["SIFT_OPENS"] ?? "200")!, sorts = Sort.allCases
            var stock: [URL] = []
            for k in 0..<30 { stock.append(make(sorts[k % sorts.count], root.appendingPathComponent("F\(k)"), &d, count: sorts[k % sorts.count] == .many ? (k < 10 ? 3000 : 600) : nil)) }
            watched(true)
            while opens < goal {
                let u = opens < stock.count ? stock[opens] : d.one(stock)
                opened(u)
                if d.odds(4) { cut += 1; wait(Double(d.n(30)) / 1000); continue }      // the next folder before this one is there
                quiet(); if s.stage == .setup { s.start() }
                for _ in 0..<(4 + d.n(16)) { anyKey(s, &d); keys += 1; if d.odds(3) { spin(0.002); draw() } }
                if d.odds(5) { wait(0.05) }; if d.odds(9) { s.closeSession() }; measure()
            }
            quiet()
        } else {
            var n = 0
            func fresh() -> URL { watched(false); defer { spin(0.06); watched(true) }; n += 1; let sort = d.one([Sort.bursts, .bursts, .raw, .videos, .nested, .broken, .big, .odd, .twins]); return make(sort, root.appendingPathComponent("K\(n)"), &d) }
            var here = fresh(); opened(here); quiet(); if s.stage == .setup { s.start() }
            watched(true)
            while Date().timeIntervalSince(began) < seconds {
                for _ in 0..<(1 + d.n(12)) { look ? lookKey(s, &d) : anyKey(s, &d); keys += 1 }
                if !look, d.odds(6) { menus(s, &d) }
                if d.odds(3) { spin(0.003) }; draw()
                if d.odds(60) { resize(&d) }; if d.odds(40) { wait(0.2); measure() }
                if d.odds(80), let i = s.current { trail.append("file gone"); try? FileManager.default.removeItem(at: i.url) }       // a file is deleted while it is on screen
                if d.odds(400) { trail.append("folder gone"); try? FileManager.default.removeItem(at: here) }                      // the disk is pulled out
                if s.stage == .welcome || d.odds(250) {
                    if s.stage != .welcome, d.odds(2) { trail.append("close"); s.closeSession(); if d.odds(2) { spin(0.01); draw() } }
                    if !look, d.odds(3) { trail.append("new start"); quiet(); s = Store(home: root.appendingPathComponent("home")); ready(s); s.askRestored = { _ in true }; watched(false); show(s); spin(0.06); watched(true) }
                    here = fresh(); opened(here); quiet(); if s.stage == .setup { s.start() }
                }
            }
            quiet()
        }
        lock.lock(); let still = stall; lock.unlock(); measure()
        print(String(format: "stress %@ seed %llu: %d folder opens (%d cut short), %d keys in %.0f s, memory at most %d MB, now %d MB, longest wait of the screen %.0f ms", mode, seed, opens, cut, keys, Date().timeIntervalSince(began), peak, megabytes(), still * 1000))
        print("ALIVE"); exit(0)
    }
}
