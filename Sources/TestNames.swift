import Foundation

/// é can be written as one letter or as e and an accent. Mac disks take both for one name, but keep the way it was written (HFS+ makes it e and an accent).
/// Found by the check of 1.1.0: a photo written one way did not know its sidecar, or its neighbour, written the other way.
extension SelfTest {
    static func namesTests(_ root: URL, _ real: URL, _ names: [String], _ home: URL) {
        let fm = FileManager.default, args = CommandLine.arguments, at = args.firstIndex(of: "--selftest")!
        var disks: [(String, URL)] = [("APFS", root)]
        if args.count > at + 4 { disks.append(("HFS+", URL(fileURLWithPath: args[at + 4]).appendingPathComponent("names"))) }
        if let c = ProcessInfo.processInfo.environment["SIFT_CASED"] { disks.append(("case-sensitive APFS", URL(fileURLWithPath: c).appendingPathComponent("names"))) }
        /// Puts the exact letters on the disk: Foundation would rewrite them.
        func name(_ f: URL, _ from: String, _ to: String) { precondition(Darwin.rename(f.path + "/" + from, f.path + "/" + to) == 0) }
        func photo(_ k: Int, _ f: URL, _ n: String) { try! fm.copyItem(at: real.appendingPathComponent(names[k]), to: f.appendingPathComponent("plain")); name(f, "plain", n) }
        func put(_ f: URL, _ n: String, _ t: String) { try! Data(t.utf8).write(to: f.appendingPathComponent("plain")); name(f, "plain", n) }
        func close(_ s: Store) { s.closeSession(); while s.stage != .welcome { spin(0.02) } }
        func start(_ f: URL) -> Store { UserDefaults.standard.set(true, forKey: "startedOnce"); let s = Store(home: home); s.askRestored = { _ in false }; open(s, f); if s.stage == .setup { s.start() }; settle(s); return s }
        func mark(_ s: Store, _ n: String, _ m: Mark) { s.setView(.one); s.finished = false; s.currentID = s.items.first { $0.name == n }!.id; m == .none ? s.clearMark() : s.decide(m); settle(s) }
        func said(_ s: Store) -> String { s.toast?.text ?? "" }
        for (disk, base) in disks {
            // The sign for kelvin. To APFS it is the letter K; HFS+ and FAT keep the two apart, and then the sidecar is still only this photo's.
            let f = base.appendingPathComponent("Kelvin"), p = base.appendingPathComponent("Kelvin p"); try! fm.createDirectory(at: f, withIntermediateDirectories: true); photo(0, f, "K9.JPG"); put(f, "\u{212A}9.xmp", "edits"); let s = start(f); s.changeSending(dest: p, mode: .move); settle(s)
            mark(s, "K9.JPG", .pick); ok(ls(p) == ["K9.JPG", "K9.xmp"], "names, \(disk): a letter that is written as a sign \(ls(p))"); s.putBack(); settle(s); close(s)
            for (k, word) in ["Café", "É 1", "한글_02", "Ångström"].enumerated() {
                let one = word.precomposedStringWithCanonicalMapping, two = word.decomposedStringWithCanonicalMapping
                for (a, b) in [(one, two), (two, one)] {
                    let way = "\(disk), \(word), \(a.utf8.count < b.utf8.count ? "one letter" : "letter and accent") first"
                    func make(_ what: String, _ dress: (URL) -> Void) -> (URL, URL) {
                        let f = base.appendingPathComponent("\(what) \(k)\(a.utf8.count < b.utf8.count)"); try! fm.createDirectory(at: f, withIntermediateDirectories: true); photo(0, f, a + ".JPG"); photo(1, f, "other.JPG"); dress(f)
                        return (f, URL(fileURLWithPath: f.path + " p"))
                    }
                    let three = [a + ".CR3", a + ".JPG", a + ".xmp"]
                    for m in [SendMode.move, .copy] {
                        let (f, p) = make("Own \(m.rawValue)") { put($0, b + ".xmp", "edits"); put($0, b + ".CR3", "raw") }, s = start(f); s.changeSending(dest: p, mode: m); settle(s)
                        ok(s.items.count == 2, "names, \(way): photo, RAW and XMP are one photo (\(s.items.count))")
                        mark(s, a + ".JPG", .pick); ok(ls(p) == three && ls(f).count == (m == .move ? 1 : 4) && s.problems == 0, "names, \(way): \(m.rawValue) takes all three \(ls(p)) \(said(s))")
                        s.putBack(); settle(s); ok(ls(p).isEmpty && ls(f).count == 4 && s.problems == 0, "names, \(way): and back"); close(s)
                    }
                    do {
                        let (f, p) = make("Late") { put($0, a + ".xmp", "edits") }, s = start(f); s.changeSending(dest: p, mode: .move); settle(s); photo(2, f, b + ".PNG")
                        mark(s, a + ".JPG", .pick); ok(ls(p) == [a + ".JPG"] && ls(f).contains(a + ".xmp"), "names, \(way): a photo with that name arrives while the folder is open: the XMP they share stays \(ls(p))"); close(s)
                    }
                    do {
                        let (f, p) = make("Renamed") { put($0, a + ".xmp", "edits") }; var s = start(f); s.changeSending(dest: p, mode: .move); settle(s); s.setView(.one); s.currentID = s.items.first { $0.name == a + ".JPG" }!.id; s.rate(3); s.saveNow(); close(s)
                        name(f, a + ".JPG", b + ".JPG"); s = start(f); ok(s.items.count == 2 && s.items.first { $0.name == a + ".JPG" }?.stars == 3, "names, \(way): written the other way since: the same photo with its stars")
                        name(f, b + ".JPG", a + ".JPG"); mark(s, a + ".JPG", .pick); ok(ls(p) == [a + ".JPG", a + ".xmp"] && s.problems == 0, "names, \(way): and it moves with its XMP \(ls(p)) \(said(s))"); s.saveNow(); close(s)
                        // The folder itself is opened under its other spelling.
                        let g = base.appendingPathComponent("\(a) shoot \(k)"), h = base.appendingPathComponent("\(b) shoot \(k)")
                        if !fm.fileExists(atPath: g.path) { try! fm.createDirectory(at: g, withIntermediateDirectories: true); photo(0, g, "x.JPG"); photo(1, g, "y.JPG") }
                        s = start(g); s.setView(.one); s.currentID = s.items[0].id; s.rate(4); s.saveNow(); close(s)
                        s = start(URL(fileURLWithPath: h.path)); ok(s.items[0].stars == 4, "names, \(way): the folder opened under its other spelling keeps what the user chose"); s.rate(0); s.saveNow(); close(s)
                    }
                    namesTrash(make, start, a, b, way, photo, put)
                }
            }
        }
    }
}
