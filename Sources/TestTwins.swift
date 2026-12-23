import Foundation

/// Two files whose names look the same. Swift takes K and the sign for kelvin for one text; HFS+, FAT and ExFAT keep them as two files.
/// And names that differ only in capitals, on a disk that tells them apart. Two files are two photos, always.
extension SelfTest {
    static func hex(_ s: String) -> String { s.utf8.map { String(format: "%02x", $0) }.joined() }
    /// The names in a folder exactly as the disk gives them.
    static func listing(_ u: URL) -> [String] {
        guard let d = opendir(u.path) else { return [] }; defer { closedir(d) }; var out: [String] = []
        while let e = readdir(d) { let n = withUnsafePointer(to: &e.pointee.d_name) { $0.withMemoryRebound(to: CChar.self, capacity: 1024) { String(cString: $0) } }; if n.first != "." { out.append(n) } }
        return out.sorted { hex($0) < hex($1) }
    }
    static func content(_ p: String) -> Data? { let h = Darwin.open(p, O_RDONLY); guard h >= 0 else { return nil }; let f = FileHandle(fileDescriptor: h, closeOnDealloc: true); return try? f.readToEnd() ?? Data() }
    /// What is in a folder: how many names, and which contents.
    static func holds(_ u: URL) -> [Data] { listing(u).compactMap { content(u.path + "/" + $0) }.sorted { $0.count == $1.count ? $0.lexicographicallyPrecedes($1) : $0.count < $1.count } }

    static func twinsTests(_ root: URL, _ real: URL, _ names: [String], _ home: URL) {
        let fm = FileManager.default, args = CommandLine.arguments, at = args.firstIndex(of: "--selftest")!, env = ProcessInfo.processInfo.environment
        var disks: [(String, URL)] = []
        if args.count > at + 4 { disks.append(("HFS+", URL(fileURLWithPath: args[at + 4]).appendingPathComponent("twins"))) }
        for (n, k) in [("FAT32", "SIFT_FAT"), ("ExFAT", "SIFT_EXFAT")] { if let d = env[k] { disks.append((n, URL(fileURLWithPath: d).appendingPathComponent("twins"))) } }
        let pic = names.prefix(4).map { try! Data(contentsOf: real.appendingPathComponent($0)) }, edits = Data("edits".utf8), raw = Data("raw".utf8), usual = Engine.bin
        defer { Engine.bin = usual }
        Engine.bin = { u in let d = u.deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("bin/\(UUID().uuidString)"); try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true); try Disk.rename(u, to: d.appendingPathComponent(u.lastPathComponent)); return d.appendingPathComponent(u.lastPathComponent) }
        /// Straight to the system: Foundation would rewrite the letters. False when the disk says the name is taken.
        @discardableResult func put(_ f: URL, _ n: String, _ d: Data) -> Bool {
            let h = Darwin.open(f.path + "/" + n, O_CREAT | O_EXCL | O_WRONLY, 0o644); guard h >= 0 else { return false }
            FileHandle(fileDescriptor: h, closeOnDealloc: true).write(d); var t = [timeval(tv_sec: 1_700_000_000, tv_usec: 0), timeval(tv_sec: 1_700_000_000, tv_usec: 0)]; utimes(f.path + "/" + n, &t); return true
        }
        func ready(_ s: Store) { s.askTrash = { _ in true }; s.askRestored = { _ in false } }
        func start(_ f: URL) -> Store { UserDefaults.standard.set(true, forKey: "startedOnce"); let s = Store(home: home); ready(s); open(s, f); if s.stage == .setup { s.start() }; settle(s); return s }
        func again(_ s: Store, _ f: URL) -> Store { s.saveNow(); close(s); return start(f) }
        func item(_ s: Store, _ n: String) -> Item? { s.items.first { hex($0.name) == hex(n) } ?? s.items.first { hex(Disk.spelled($0.name)) == hex(Disk.spelled(n)) } }
        func press(_ s: Store, _ n: String, _ keys: String) { guard let i = item(s, n) else { ok(false, "twins: \(hex(n)) is not in the list"); return }; for k in keys { s.setView(.one); s.finished = false; s.currentID = i.id; key(s, String(k)) }; settle(s) }
        func trash(_ s: Store) { s.toast = nil; s.finished = true; key(s, "t"); wait(s) }
        func undo(_ s: Store) { key(s, "z", cmd: true); wait(s); settle(s) }
        func said(_ s: Store) -> String { s.toast?.text ?? "" }
        func sort(_ l: [Data]) -> [Data] { l.sorted { $0.count == $1.count ? $0.lexicographicallyPrecedes($1) : $0.count < $1.count } }
        func new(_ base: URL, _ n: String) -> (URL, URL) { let f = base.appendingPathComponent(n); try! fm.createDirectory(at: f, withIntermediateDirectories: true); return (f, URL(fileURLWithPath: f.path + " p")) }

        // Capitals, on a disk that tells them apart.
        if let c = env["SIFT_CASED"].map({ URL(fileURLWithPath: $0).appendingPathComponent("twins") }) {
            for (k, dress) in [("alone", false), ("with RAW", true)] {
                let (f, _) = new(c, "Capitals \(k)"); put(f, "IMG_1.JPG", pic[0]); put(f, "img_1.JPG", pic[0]); put(f, "other.JPG", pic[2]); if dress { put(f, "IMG_1.CR3", raw); put(f, "img_1.CR3", raw) }
                var s = start(f); press(s, "IMG_1.JPG", "4x"); trash(s); s = again(s, f)
                ok(s.items.count == 2 && item(s, "img_1.JPG")?.mark == Mark.none && item(s, "img_1.JPG")?.stars == 0, "Trash, \(k): the same photo in other capitals does not inherit from the one in the Trash (\(item(s, "img_1.JPG")?.mark.rawValue ?? "gone"), \(item(s, "img_1.JPG")?.stars ?? -1))"); close(s)
            }
            let (f, _) = new(c, "Capitals gone"); put(f, "IMG_1.JPG", pic[0]); put(f, "img_1.JPG", pic[0]); var s = start(f); press(s, "IMG_1.JPG", "4x"); s.saveNow(); close(s); unlink(f.path + "/IMG_1.JPG"); s = start(f)
            ok(s.items.count == 1 && s.items[0].mark == .none && s.items[0].stars == 0, "Capitals: nor from one deleted in Finder (\(s.items[0].mark.rawValue))"); close(s)
            let (g, _) = new(c, "Capitals renamed"); put(g, "IMG_1.JPG", pic[0]); s = start(g); press(s, "IMG_1.JPG", "4x"); s.saveNow(); close(s); Darwin.rename(g.path + "/IMG_1.JPG", g.path + "/img_1.JPG"); s = start(g)
            ok(s.items.count == 1 && s.items[0].mark == .reject && s.items[0].stars == 4, "Capitals: a photo the user renamed keeps what the user chose (\(s.items[0].mark.rawValue))"); close(s)
        }
        // Back from the Trash by hand, under its own name: the same photo. Another file with that name, size and date: not.
        for same in [true, false] {
            let (f, _) = new(root, "Put Back \(same)"); put(f, "IMG_1.JPG", pic[0]); put(f, "other.JPG", pic[2]); var bin = URL(fileURLWithPath: "/"), s = start(f); press(s, "IMG_1.JPG", "4x")
            let was = Engine.bin; Engine.bin = { let u = try was($0); bin = u!; return u }; trash(s); Engine.bin = was; s.saveNow(); close(s)
            if same { Darwin.rename(bin.path, f.path + "/IMG_1.JPG") } else { var d = pic[0]; d[d.count - 9] ^= 1; put(f, "IMG_1.JPG", d) }
            s = start(f); let i = item(s, "IMG_1.JPG"); ok(s.items.count == 2 && (same ? i?.mark == .reject && i?.stars == 4 : i?.mark == Mark.none && i?.stars == 0), "Trash: \(same ? "Put Back brings the photo back as the user left it" : "another file under its name has no mark") (\(i?.mark.rawValue ?? "gone"), \(i?.stars ?? -1))"); close(s)
        }
        // A trashed photo that had moved to the rejected folder first. Another file there since is not it.
        for same in [true, false] {
            let (f, _) = new(root, "Put Back aside \(same)"), r = URL(fileURLWithPath: f.path + " rejected"); put(f, "IMG_1.JPG", pic[0]); put(f, "other.JPG", pic[2]); var bin = URL(fileURLWithPath: "/"), s = start(f); s.changeSending(mode: .move, moveRejects: true); press(s, "IMG_1.JPG", "x")
            let was = Engine.bin; Engine.bin = { let u = try was($0); bin = u!; return u }; trash(s); Engine.bin = was; s.saveNow(); close(s); try! fm.createDirectory(at: r, withIntermediateDirectories: true)
            if same { Darwin.rename(bin.path, r.path + "/IMG_1.JPG") } else { put(r, "IMG_1.JPG", pic[3]) }
            s = start(f); ok(s.items.count == (same ? 2 : 1) && content(r.path + "/IMG_1.JPG") == (same ? pic[0] : pic[3]), "Trash: \(same ? "Put Back into the rejected folder: the user is there again, dropped" : "another file in the rejected folder is not that photo") (\(s.items.map(\.name)))"); s.changeSending(mode: .copy, moveRejects: false); settle(s); close(s)
        }

        // A photo that lands under " 2" keeps all of its files under it, whatever the capitals or the accents of their names.
        for (k, (photo, side)) in [("IMG_1", "img_1"), ("img_1", "IMG_1"), ("Caf\u{E9}", "Cafe\u{301}"), ("Cafe\u{301}", "CAF\u{C9}"), ("K7", "\u{212A}7")].enumerated() {
            for m in [SendMode.move, .copy] {
                let way = "clash, \(m.rawValue), \(photo) and \(side)"
                for dark in [false, true] {
                    let (f, p) = new(root, "Clash \(k) \(m.rawValue) \(dark)"); try! fm.createDirectory(at: p, withIntermediateDirectories: true); put(f, photo + ".JPG", pic[0]); put(f, side + (dark ? ".CR3.xmp" : ".xmp"), edits); if dark { put(f, photo + ".CR3", raw) }; put(p, photo + ".JPG", pic[1])
                    let end = dark ? ".CR3.xmp" : ".xmp", want = Set([photo + ".JPG", photo + " 2.JPG", side + " 2" + end] + (dark ? [photo + " 2.CR3"] : []))
                    var s = start(f); s.changeSending(dest: p, mode: m); settle(s); press(s, photo + ".JPG", "p"); ok(Set(listing(p)) == want && s.problems == 0, "\(way): every file of it gets the 2 \(listing(p)) (\(said(s)))")
                    // The sidecar goes missing in the picks and is sent again.
                    if m == .move { Darwin.rename(p.path + "/" + side + " 2" + end, f.path + "/" + side + end) } else { unlink(p.path + "/" + side + " 2" + end) }
                    s = again(s, f); s.resync(again: true); settle(s); ok(Set(listing(p)) == want && s.problems == 0, "\(way): ⌘R puts it next to its own photo, not the stranger \(listing(p)) (\(s.problem.map { $0.text(destination: p, count: 1) } ?? ""))")
                    // Also when the stranger has a sidecar of that very name.
                    if m == .move { Darwin.rename(p.path + "/" + side + " 2" + end, f.path + "/" + side + end) } else { unlink(p.path + "/" + side + " 2" + end) }; put(p, photo + end, raw)
                    s.resync(again: true); settle(s); ok(Set(listing(p)) == want.union([photo + end]) && s.problems == 0 && content(p.path + "/" + photo + end) == raw, "\(way): also when the stranger has one \(listing(p)) (\(s.problem.map { $0.text(destination: p, count: 1) } ?? ""))")
                    s.putBack(); settle(s); ok(Set(listing(f)) == Set([photo + ".JPG", side + end] + (dark ? [photo + ".CR3"] : [])) && holds(p) == sort([pic[1], raw]), "\(way): and the way home gives the old names back \(listing(f))")
                    // A sidecar another app writes next to the moved photo goes home without the 2.
                    if m == .move { unlink(f.path + "/" + side + end); press(s, photo + ".JPG", "p"); put(p, side + " 2" + end, edits); s.putBack(); settle(s); ok(Set(listing(f)) == Set([photo + ".JPG", side + end] + (dark ? [photo + ".CR3"] : [])), "\(way): one made there goes home under the old name \(listing(f))") }
                    close(s)
                }
            }
        }

        // A session of 1.0.2 has the plain path as its key, and no file numbers.
        do {
            let (f, p) = new(root, "Older"); for (k, n) in ["Caf\u{E9}.JPG", "Cafe\u{301} 2.JPG", "K9.JPG", "other.JPG"].enumerated() { put(f, n, pic[k]) }; put(f, "Cafe\u{301}.CR3", raw)
            var s = start(f); s.changeSending(dest: p, mode: .move); settle(s); press(s, "Caf\u{E9}.JPG", "4p"); press(s, "Cafe\u{301} 2.JPG", "3x"); press(s, "K9.JPG", "2"); s.currentID = item(s, "Cafe\u{301} 2.JPG")!.id; s.saveNow(); close(s)
            let u = try! fm.contentsOfDirectory(at: home.appendingPathComponent("sessions"), includingPropertiesForKeys: nil).first { (try? JSONDecoder().decode(SessionFile.self, from: Data(contentsOf: $0)))?.source == f.path }!; var o = try! JSONDecoder().decode(SessionFile.self, from: Data(contentsOf: u)), old: [String: Record] = [:]
            for r in o.records.values { var r = r; r.node = nil; old[(r.files[0] as NSString).lastPathComponent] = r }; o.records = old; o.current = "Cafe\u{301} 2.JPG"; try! JSONEncoder().encode(o).write(to: u)
            s = start(f); ok(s.items.count == 4 && s.deliveredCount == 1 && s.problems == 0 && item(s, "Caf\u{E9}.JPG")?.stars == 4 && item(s, "Cafe\u{301} 2.JPG")?.mark == .reject && item(s, "K9.JPG")?.stars == 2 && s.current?.stars == 3, "a session of an older version opens with everything the user chose (\(s.items.map { "\($0.name) \($0.mark) \($0.stars)" }))")
            s.putBack(); settle(s); ok(listing(f).count == 5 && listing(p).isEmpty && s.problems == 0, "and its picks go home"); close(s)
        }

        // clip.mov.xmp can be from clip.mov or from clip.mov.JPG: they are neighbours wherever they meet.
        for (k, (mine, theirs)) in [("clip.mov.JPG", "clip.mov"), ("clip.mov", "clip.mov.JPG"), ("CLIP.MOV", "clip.mov.jpg")].enumerated() {
            let (f, p) = new(root, "Neighbours \(k)"), side = "clip.mov.xmp"; try! fm.createDirectory(at: p, withIntermediateDirectories: true); put(f, mine, mine.hasSuffix("JPG") ? pic[0] : raw); put(f, side, edits); put(p, theirs, pic[1])
            let s = start(f); s.changeSending(dest: p, mode: .move); settle(s); press(s, mine, "p"); let there = listing(p)
            ok(there.count == 3 && !there.contains(mine) && !there.contains(side) && s.problems == 0, "neighbours, \(theirs) is in the picks: \(mine) and its XMP file get a 2 \(there)")
            if let x = there.first(where: { $0.hasSuffix(".xmp") }) { try! Data("edited there".utf8).write(to: p.appendingPathComponent(x)) }; press(s, mine, "u"); ok(Set(listing(f)) == [mine, side] && content(f.path + "/" + side) == Data("edited there".utf8) && listing(p) == [theirs], "neighbours: edited there, it goes home with \(mine) \(listing(f)) (\(said(s)))"); close(s)
            let (g, q) = new(root, "Neighbours home \(k)"); put(g, mine, mine.hasSuffix("JPG") ? pic[0] : raw); put(g, theirs, theirs.lowercased().hasSuffix("jpg") ? pic[1] : raw); put(g, side, edits); let t = start(g); t.changeSending(dest: q, mode: .move); settle(t); press(t, mine, "p"); press(t, theirs, "p")
            ok(Set(listing(q)) == [mine, theirs] && listing(g) == [side], "neighbours at home: the XMP file stays with neither \(listing(q)) \(listing(g))"); close(t)
        }
        for (k, (mine, side, theirs)) in [("clip.mov", "clip.xmp", "clip.mov.JPG"), ("clip.mov.JPG", "clip.mov.JPG.xmp", "clip.mov"), ("IMG_1.CR3", "IMG_1_01.CR3.xmp", "IMG_1_01.CR3")].enumerated() {
            let (f, p) = new(root, "Neighbours later \(k)"); try! fm.createDirectory(at: p, withIntermediateDirectories: true); put(f, mine, mine.hasSuffix("JPG") ? pic[0] : raw); put(f, side, edits); put(p, theirs, pic[1])
            let s = start(f); s.changeSending(dest: p, mode: .move); settle(s); press(s, mine, "p"); ok(listing(p).count == 3 && !listing(p).contains(mine), "neighbours: \(mine) gets a 2 next to \(theirs) also when its XMP file is \(side) \(listing(p))"); s.putBack(); settle(s); ok(Set(listing(f)) == [mine, side] && listing(p) == [theirs], "neighbours: and goes home"); close(s)
        }

        for (disk, base) in disks {
            var pairs = 0
            for (k, (one, two)) in [("K", "\u{212A}"), ("\u{C5}", "\u{212B}"), ("\u{8C48}", "\u{F900}"), ("Sho\u{2126}", "Sho\u{3A9}")].enumerated() {
                let a = one + "9", b = two + "9", way = "twins, \(disk), \(hex(one)) and \(hex(two))"
                var (f, p) = new(base, "Two \(k)"); put(f, a + ".JPG", pic[0]); guard put(f, b + ".JPG", pic[1]) else { continue }; pairs += 1
                put(f, a + ".xmp", edits); put(f, "other.JPG", pic[2]); let was = holds(f)
                var s = start(f); s.changeSending(dest: p, mode: .move); settle(s)
                ok(s.items.count == 3 && Set(s.items.map(\.id)).count == 3 && s.visible.count == 3, "\(way): opens and shows both (\(s.items.count))")
                press(s, a + ".JPG", "p"); ok(holds(p) == [pic[0]] && holds(f) == sort([pic[1], pic[2], edits]), "\(way): the first moves, the other and the XMP file they share stay \(listing(p).map(hex)) (\(said(s)))")
                ok(item(s, b + ".JPG")?.mark == Mark.none && item(s, b + ".JPG")?.sent == nil, "\(way): and the other has no mark")
                press(s, b + ".JPG", "p"); ok(holds(p) == sort([pic[0], pic[1]]) && s.deliveredCount == 2 && s.problems == 0, "\(way): then the other moves too \(listing(p).map(hex)) (\(said(s)))")
                s = again(s, f); ok(s.items.count == 3 && s.deliveredCount == 2 && s.problems == 0, "\(way): opened again, both are picks (\(s.items.count), \(s.deliveredCount))")
                press(s, a + ".JPG", "u"); ok(holds(p) == [pic[1]] && content(f.path + "/" + a + ".JPG") == pic[0], "\(way): the first goes home and is itself \(listing(p).map(hex)) \(listing(f).map(hex)) (\(said(s)))"); s.putBack(); settle(s); ok(holds(f) == was && holds(p).isEmpty, "\(way): and all is as it was \(listing(f).map(hex))")
                press(s, a + ".JPG", "3"); press(s, b + ".JPG", "5"); s = again(s, f); ok(item(s, a + ".JPG")?.stars == 3 && item(s, b + ".JPG")?.stars == 5, "\(way): each keeps its own stars (\(item(s, a + ".JPG")?.stars ?? -1), \(item(s, b + ".JPG")?.stars ?? -1))")
                // The Trash.
                press(s, a + ".JPG", "x"); trash(s); ok(holds(f) == sort([pic[1], pic[2], edits]) && item(s, b + ".JPG")?.mark == Mark.none, "\(way): only the dropped one goes to the Trash \(listing(f).map(hex)) (\(said(s)))"); undo(s); ok(holds(f) == was, "\(way): and undo brings it back")
                trash(s); s = again(s, f); ok(s.items.count == 2 && item(s, b + ".JPG")?.mark == Mark.none && item(s, b + ".JPG")?.stars == 5, "\(way): opened again, the one that stayed has its own stars and no mark (\(item(s, b + ".JPG")?.mark.rawValue ?? "gone"), \(item(s, b + ".JPG")?.stars ?? -1))")
                press(s, b + ".JPG", "p"); ok(holds(p) == [pic[1]] && content(f.path + "/" + a + ".xmp") == edits, "\(way): the XMP file they shared stays, also when it moves"); close(s)
                // One is taken away in Finder: the other is not that photo. Same bytes and date here, so only the file itself tells.
                (f, p) = new(base, "Gone \(k)"); put(f, a + ".JPG", pic[0]); put(f, "other.JPG", pic[2]); put(f, b + ".JPG", pic[0]); s = start(f); press(s, a + ".JPG", "4x"); s.saveNow(); close(s); unlink(f.path + "/" + a + ".JPG")
                s = start(f); ok(s.items.count == 2 && item(s, b + ".JPG")?.mark == Mark.none && item(s, b + ".JPG")?.stars == 0, "\(way): one is deleted in Finder, its twin does not inherit (\(item(s, b + ".JPG")?.mark.rawValue ?? "gone"))"); close(s)
                // RAW files go with their own.
                (f, p) = new(base, "RAW \(k)"); put(f, a + ".JPG", pic[0]); put(f, b + ".JPG", pic[1]); put(f, a + ".CR3", raw); put(f, b + ".CR3", edits); s = start(f); s.changeSending(dest: p, mode: .move); settle(s)
                ok(s.items.count == 2, "\(way): two photos with their RAW files (\(s.items.count))"); press(s, b + ".JPG", "p"); ok(holds(p) == sort([pic[1], edits]) && s.problems == 0, "\(way): each takes its own RAW \(listing(p).map(hex))"); s.putBack(); settle(s); close(s)
                (f, p) = new(base, "RAW apart \(k)"); put(f, a + ".JPG", pic[0]); put(f, b + ".CR3", raw); s = start(f); s.changeSending(dest: p, mode: .move); settle(s); press(s, a + ".JPG", "p"); ok(holds(p) == [pic[0]] && holds(f) == [raw], "\(way): a RAW with the other name is not its RAW \(listing(p).map(hex))"); close(s)
                // Two sidecars and one photo: which one is their, nobody can say.
                (f, p) = new(base, "Sidecars \(k)"); put(f, a + ".JPG", pic[0]); put(f, a + ".xmp", edits); put(f, b + ".xmp", raw)
                for m in [SendMode.move, .copy] { s = start(f); s.changeSending(dest: m == .move ? p : root.appendingPathComponent("\(disk) sidecars \(k)"), mode: m); settle(s); press(s, a + ".JPG", "p"); ok(holds(s.dest) == [pic[0]] && listing(f).filter { $0.hasSuffix(".xmp") }.count == 2 && s.problems == 0 && said(s).contains("another file has the same name"), "\(way): two sidecars it could be: both stay, the user is told (\(said(s)))"); s.putBack(); settle(s); close(s) }
                // Out to a disk that takes them for one name.
                (f, p) = new(base, "Out \(k)"); put(f, a + ".JPG", pic[0]); put(f, b + ".JPG", pic[1]); p = root.appendingPathComponent("\(disk) out \(k)"); s = start(f); s.changeSending(dest: p, mode: .copy); settle(s)
                press(s, a + ".JPG", "p"); press(s, b + ".JPG", "p"); ok(holds(p) == sort([pic[0], pic[1]]) && s.problems == 0, "\(way): copied to APFS, both arrive \(listing(p).map(hex)) (\(said(s)))"); s = again(s, f)
                press(s, a + ".JPG", "u"); ok(holds(p) == [pic[1]] && holds(f) == sort([pic[0], pic[1]]) && s.problems == 0, "\(way): taking one back takes that one (\(said(s)))"); s.putBack(); settle(s); ok(holds(p).isEmpty, "\(way): then the other"); close(s)
                // Folders called the same.
                let up = base.appendingPathComponent("Folders \(k)"); try! fm.createDirectory(at: up, withIntermediateDirectories: true); mkdir(up.path + "/" + a, 0o755); mkdir(up.path + "/" + b, 0o755)
                put(URL(fileURLWithPath: up.path + "/" + a), "1.JPG", pic[0]); put(URL(fileURLWithPath: up.path + "/" + b), "1.JPG", pic[1]); put(URL(fileURLWithPath: up.path + "/" + b), "1.CR3", raw); put(URL(fileURLWithPath: up.path + "/" + a), "1.xmp", edits)
                p = URL(fileURLWithPath: up.path + " p"); s = start(up); s.changeSending(dest: p, mode: .move); settle(s); let first = s.items.first { Disk.look($0.url.path)?.size == Int64(pic[0].count) }
                ok(s.items.count == 2 && first?.files.count == 2, "\(way): two folders called the same, two photos (\(s.items.map(\.files.count)))"); if let first { s.setView(.one); s.finished = false; s.currentID = first.id; key(s, "p"); settle(s) }
                ok(holds(p) == sort([pic[0], edits]) && s.problems == 0, "\(way): and each has the files of its own folder \(listing(p).map(hex)) (\(said(s)))"); s.putBack(); settle(s); close(s)
                s = start(URL(fileURLWithPath: up.path + "/" + a)); press(s, "1.JPG", "4"); s.saveNow(); close(s); s = start(URL(fileURLWithPath: up.path + "/" + b)); ok(s.items.count == 1 && s.items[0].stars == 0 && s.items[0].files.count == 2, "\(way): opened by themselves, one folder does not know the other's stars (\(s.items.map(\.stars)))"); close(s)
            }
            ok(pairs > 0, "twins, \(disk): \(pairs) pairs of names were two files here")
            // Names this disk keeps as two files but gives out, or takes, as one. Sift can't tell which is which, so neither goes anywhere.
            for (k, (one, two)) in [(";", "\u{37E}"), ("e\u{323}\u{301}", "e\u{301}\u{323}")].enumerated() {
                let way = "twins, \(disk), \(hex(one)) and \(hex(two))"
                for (m, what) in [(SendMode.move, "move"), (.copy, "copy")] {
                    var (f, p) = new(base, "Same \(k) \(what)"); put(f, one + "1.JPG", pic[0]); guard put(f, two + "1.JPG", pic[1]) else { continue }
                    if m == .copy { p = root.appendingPathComponent("\(disk) same \(k)") }; let list = listing(f), all = holds(f); var s = start(f); s.changeSending(dest: p, mode: m); settle(s)
                    ok(s.items.count == 2 && Set(s.items.map(\.id)).count == 2, "\(way): two files this disk mixes up: both are shown (\(s.items.count))")
                    for i in s.items { s.setView(.one); s.finished = false; s.currentID = i.id; key(s, "p"); settle(s) }; ok(holds(p).allSatisfy { d in all.contains(d) } && listing(f) == list && holds(f) == all && s.items.allSatisfy { $0.sent == nil && $0.problem?.contains("can't tell") == true }, "\(way): \(what) leaves both and says why \(listing(p).map(hex)) (\(s.items[0].problem ?? said(s)))")
                    for i in s.items { s.currentID = i.id; s.finished = false; key(s, "x"); settle(s) }; trash(s); ok(listing(f) == list && holds(f) == all && said(s).contains("can't tell"), "\(way): neither goes to the Trash (\(said(s)))")
                    s = again(s, f); ok(s.items.count == 2, "\(way): and it opens again"); close(s)
                }
            }
        }
    }
}
