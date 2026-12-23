import Foundation

/// The file rules of 1.0.2 for the Trash, and names with accents.
/// Locked files, links, other capitals, steps that stop half way, sidecars two photos share.
extension SelfTest {
    static func rulesTests(_ root: URL, _ real: URL, _ names: [String], _ home: URL) {
        let fm = FileManager.default, j = Array(names.prefix(6)), base = j.map { ($0 as NSString).deletingPathExtension }, x = base.map { $0 + ".xmp" }, raw = base.map { $0 + ".CR3" }, png = base[3] + ".PNG"
        let cased = ProcessInfo.processInfo.environment["SIFT_CASED"].map { URL(fileURLWithPath: $0) }
        func put(_ f: URL, _ n: String, _ t: String) { try! fm.createDirectory(at: f, withIntermediateDirectories: true); try! Data(t.utf8).write(to: f.appendingPathComponent(n)) }
        func has(_ f: URL, _ n: String) -> Bool { Disk.there(f.appendingPathComponent(n).path) }
        func text(_ f: URL, _ n: String) -> String? { (try? Data(contentsOf: f.appendingPathComponent(n))).map { String(decoding: $0, as: UTF8.self) } }
        func photo(_ k: Int, _ f: URL, _ n: String) { try! fm.createDirectory(at: f, withIntermediateDirectories: true); try! fm.copyItem(at: real.appendingPathComponent(names[k]), to: f.appendingPathComponent(n)) }
        func lock(_ u: URL, _ flag: Int32 = UF_IMMUTABLE) { chflags(u.path, UInt32(flag)) }
        func locked(_ u: URL) -> Bool { var s = stat(); return lstat(u.path, &s) == 0 && s.st_flags & UInt32(UF_IMMUTABLE | UF_APPEND) != 0 }
        func rule(_ u: URL, _ add: Bool) { let c = Process(); c.executableURL = URL(fileURLWithPath: "/bin/chmod"); c.arguments = add ? ["+a", "everyone deny delete", u.path] : ["-N", u.path]; try! c.run(); c.waitUntilExit() }
        func rename(_ f: URL, _ a: String, _ b: String) { precondition(Darwin.rename(f.path + "/" + a, f.path + "/" + b) == 0) }
        func hidden(_ d: URL) -> [String] { ls(d).filter { ($0 as NSString).lastPathComponent.hasPrefix(".") } }
        func ready(_ s: Store) { s.askTrash = { _ in true }; s.askRestored = { _ in false } }
        func make(_ name: String, _ mode: SendMode = .copy, rejects: Bool = false, on: URL? = nil, _ dress: @escaping (URL) -> Void = { _ in }) -> (Store, URL, URL) {
            let (s, f) = folder(on ?? root, real, j, home, name, mode, rejects: rejects, prepare: dress); ready(s)
            return (s, f, URL(fileURLWithPath: f.path + " picks"))
        }
        func again(_ s: Store, _ f: URL) -> Store { s.saveNow(); close(s); let t = Store(home: home); ready(t); open(t, f); if t.stage == .setup { t.start() }; settle(t); return t }
        func at(_ s: Store, _ n: String) { s.endCompare(); s.setView(.one); s.finished = false; s.currentID = s.items.first { Family.low($0.name) == Family.low(n) }!.id }
        func press(_ s: Store, _ n: String, _ keys: String) { for k in keys { at(s, n); key(s, String(k)) }; settle(s) }
        func trash(_ s: Store) { s.toast = nil; s.finished = true; key(s, "t"); wait(s) }
        func undo(_ s: Store) { key(s, "z", cmd: true); wait(s) }
        func said(_ s: Store) -> String { s.toast?.text ?? "" }
        func why(_ s: Store, _ n: String) -> String { s.items.first { Family.low($0.name) == Family.low(n) }.map { $0.problem ?? "" } ?? "not in the list" }
        let bin = Engine.bin
        var (s, f, p) = make("Bare"); close(s)

        // The Trash. 1. A file that may not go keeps its whole photo here, the others go.
        for (what, k) in [("photo", 0), ("RAW", 1), ("XMP file", 2)] {
            for how in ["locked", "append only", "not to be deleted"] {
                (s, f, p) = make("Trash \(what) \(how)") { put($0, raw[0], "raw"); put($0, x[0], "edits") }; let was = bytes(f), u = f.appendingPathComponent([j[0], raw[0], x[0]][k])
                press(s, j[0], "x"); press(s, j[1], "x")
                switch how { case "locked": lock(u); case "append only": lock(u, UF_APPEND); default: rule(u, true) }
                trash(s); let now = bytes(f)
                ok(now == was.filter { $0.key != j[1] } && s.items.contains { $0.name == j[0] && $0.mark == .reject } && said(s).contains(u.lastPathComponent) && said(s).contains(how == "not to be deleted" ? "may not be moved" : "locked"), "Trash 1: \(what) \(how): its photo stays whole, the other goes, the user is told why (\(said(s)))")
                ok(how == "not to be deleted" || locked(u), "Trash 1: and it stays \(how)"); lock(u, 0); rule(u, false)
                trash(s); ok(!has(f, j[0]) && !has(f, raw[0]) && !has(f, x[0]), "Trash 1: once it may, all three go"); undo(s); undo(s); ok(bytes(f) == was, "Trash 1: and undo brings all of it back"); close(s)
            }
        }
        // 2. Links are their, and stay with their photo.
        for n in [raw[0], x[0]] {
            (s, f, p) = make("Trash link \(n)") { put($0.deletingLastPathComponent().appendingPathComponent("away"), n, "far"); try! fm.createSymbolicLink(at: $0.appendingPathComponent(n), withDestinationURL: $0.deletingLastPathComponent().appendingPathComponent("away/" + n)) }
            press(s, j[0], "x"); trash(s); ok(has(f, j[0]) && has(f, n) && text(root.appendingPathComponent("away"), n) == "far" && said(s).contains("link"), "Trash 2: \(n) is a link: nothing goes (\(said(s)))"); close(s)
        }
        // 3. Other capitals are the same photo.
        for (what, list) in [("the ending", [(j[0], base[0] + ".jpg")]), ("the name", [(j[0], base[0].lowercased() + ".jpg"), (x[0], base[0].lowercased() + ".xmp"), (raw[0], base[0].lowercased() + ".cr3")]), ("the RAW", [(raw[0], base[0] + ".cr3")]), ("the XMP", [(x[0], base[0] + ".XMP")])] {
            for later in [false, true] {
                (s, f, p) = make("Trash capitals \(what) \(later)") { put($0, raw[0], "raw"); put($0, x[0], "edits") }; press(s, j[0], "3x")
                if later { s.saveNow(); close(s) }; for (a, b) in list { rename(f, a, b) }; let was = bytes(f); if later { s = Store(home: home); ready(s); open(s, f); settle(s) }
                ok(s.items.count == j.count && s.items.first { Family.low($0.name) == Family.low(j[0]) }?.stars == 3, "Trash 3: other capitals in \(what), \(later ? "between two sessions" : "while open"): still one photo with its stars")
                trash(s); ok(bytes(f).keys.allSatisfy { !$0.lowercased().hasPrefix(base[0].lowercased()) }, "Trash 3: photo, RAW and XMP go together (\(said(s)))"); undo(s)
                ok(bytes(f).count == was.count && bytes(f).values.map(\.count).sorted() == was.values.map(\.count).sorted(), "Trash 3: and come back \(ls(f).filter { $0.lowercased().hasPrefix(base[0].lowercased()) })"); close(s)
            }
        }
        // 4. A shared sidecar stays, in any order, also after opening again.
        for (ext, side) in [(".PNG", ".xmp"), (".MOV", ".AAE"), (".AVI", ".xmp")] {
            for first in [0, 1] where ext != ".AVI" || first == 0 {
                (s, f, p) = make("Trash shared \(ext) \(first)") { photo(3, $0, base[3] + ext); put($0, base[3] + side, "edits") }; let two = first == 0 ? [j[3], base[3] + ext] : [base[3] + ext, j[3]]
                press(s, two[0], "x"); trash(s); s = again(s, f)
                if ext == ".AVI" { ok(!has(f, j[3]) && has(f, two[1]) && text(f, base[3] + side) == "edits", "Trash 4: a video this Mac can't play counts too"); close(s); continue }
                press(s, two[1], "x"); trash(s); ok(!has(f, two[0]) && !has(f, two[1]) && text(f, base[3] + side) == "edits", "Trash 4: \(two[0]), then \(two[1]): their \(side) stays (\(said(s)))"); close(s)
            }
        }
        (s, f, p) = make("Trash after move", .move) { photo(3, $0, png); put($0, x[3], "edits") }; press(s, png, "p"); press(s, j[3], "x"); trash(s)
        ok(!has(f, j[3]) && has(p, png) && text(f, x[3]) == "edits", "Trash 4: the other photo has moved to the picks: the file they share still stays"); close(s)
        // 5. Half way. The RAW can't go, and the name of the JPG is taken before it is back.
        (s, f, p) = make("Trash half") { put($0, raw[0], "raw"); put($0, x[0], "edits") }; let half = bytes(f)
        press(s, j[0], "x"); Engine.bin = { u in if u.lastPathComponent == raw[0] { put(f, j[0], "another photo"); throw NSError(domain: NSPOSIXErrorDomain, code: Int(EPERM)) }; return try bin(u) }
        trash(s); Engine.bin = bin
        ok(text(f, j[0]) == "another photo" && text(f, raw[0]) == "raw" && text(f, x[0]) == "edits" && said(s).contains(raw[0]) && said(s).contains("Still in the Trash: \(j[0])"), "Trash 5: a roll-back that fails names what is still in the Trash, and overwrites nothing (\(said(s)))"); close(s)
        ok(half[j[0]].map { d in ls(root.deletingLastPathComponent().appendingPathComponent("bin")).contains { $0.hasSuffix(j[0]) && (try? Data(contentsOf: root.deletingLastPathComponent().appendingPathComponent("bin/" + $0))) == d } } == true, "Trash 5: and the photo is there, whole")
        // 6. A photo with a file missing is no whole photo: it does not go.
        (s, f, p) = make("Trash part", .move, rejects: true) { put($0, raw[0], "raw") }; let r = URL(fileURLWithPath: f.path + " rejected"); press(s, j[0], "x"); try! fm.moveItem(at: r.appendingPathComponent(raw[0]), to: f.appendingPathComponent(raw[0]))
        trash(s); ok(has(r, j[0]) && has(f, raw[0]), "Trash 6: a dropped photo whose RAW is not with it stays (\(said(s)))"); _ = s.key("r", code: 15, cmd: true, shift: false, alt: false); settle(s); trash(s); ok(!has(r, j[0]) && !has(f, raw[0]) && !has(r, raw[0]), "Trash 6: after Try again both go"); close(s)
        // 7. A folder that can't change is named.
        (s, f, p) = make("Trash fixed") { photo(4, $0.appendingPathComponent("sub"), "SUB.JPG") }; let sub = f.appendingPathComponent("sub"); press(s, "SUB.JPG", "x"); chmod(sub.path, 0o555); trash(s); ok(has(sub, "SUB.JPG") && said(s).contains("folder sub"), "Trash 7: the folder that can't change is named (\(said(s)))"); chmod(sub.path, 0o755); close(s)
        if let cased {
            (s, f, p) = make("Trash cased", on: cased) { photo(1, $0, base[0] + ".jpg"); put($0, x[0], "edits") }; s.items.first { $0.name == j[0] }.map { s.currentID = $0.id }; s.setView(.one); s.finished = false; s.decide(.reject); settle(s); trash(s)
            ok(!has(f, j[0]) && has(f, base[0] + ".jpg") && text(f, x[0]) == "edits", "Trash 3: two photos that differ only in capitals, on a disk that tells them apart: the XMP stays \(ls(f).prefix(3))"); close(s)
        }

        // A problem counts wherever it is found, and in the words for these photos.
        (s, f, p) = make("Count", .move, rejects: true) { put($0, raw[0], "raw") }; let aside = URL(fileURLWithPath: f.path + " rejected")
        press(s, j[0], "x"); for i in s.items where i.mark == .none { s.currentID = i.id; s.decide(.reject) }; settle(s); s.finished = true; ok(s.finishTitle == "All done." && s.problems == 0, "Count: all dropped, all done")
        try! fm.moveItem(at: aside.appendingPathComponent(raw[0]), to: f.appendingPathComponent(raw[0])); for i in s.items where i.name != j[0] { i.mark = .none; s.sync(i) }; settle(s); s.finished = true; key(s, "t"); wait(s)
        ok(s.problems == 1 && s.sendState == .problem && s.finishTitle == "1 dropped photo not moved." && s.bannerProblem != nil && has(aside, j[0]), "Count: T finds a dropped photo without its RAW: it counts, the finish screen says so (\(s.finishTitle), \(why(s, j[0])))")
        _ = s.key("r", code: 15, cmd: true, shift: false, alt: false); settle(s); ok(s.problems == 0 && has(aside, raw[0]) && s.bannerProblem == nil, "Count: and ⌘R there mends it"); close(s)
        (s, f, p) = make("Take back"); press(s, j[0], "p"); Engine.bin = { _ in throw NSError(domain: NSPOSIXErrorDomain, code: Int(EPERM)) }; press(s, j[0], "u"); Engine.bin = bin
        ok(s.problems == 1 && s.finishTitle == "1 photo not put back.", "Count: a copy that can't be taken back is no pick any more (\(s.finishTitle))"); s.resync(again: true); settle(s); ok(s.problems == 0 && ls(p).isEmpty, "Count: Try again takes it back"); close(s)
        (s, f, p) = make("Shelf/Drop", .move, rejects: true); let shelf = f.deletingLastPathComponent(); chmod(shelf.path, 0o555); press(s, j[0], "x"); chmod(shelf.path, 0o755)
        ok(has(f, j[0]) && s.finishTitle == "1 dropped photo not moved." && why(s, j[0]).contains("can't write to Shelf"), "Count: no room for the rejected folder: that folder is named, not the picks folder (\(why(s, j[0])))"); s.resync(again: true); settle(s); ok(s.problems == 0, "Count: and Try again moves it"); close(s)
        // T in the picks panel.
        var asked = 0; (s, f, p) = make("Panel T"); s.askTrash = { _ in asked += 1; return true }; press(s, j[0], "x"); s.finished = false; key(s, "t"); wait(s); ok(asked == 0 && has(f, j[0]), "T: nothing while the user is choosing")
        s.showSend = true; key(s, "t"); wait(s); ok(asked == 1 && !has(f, j[0]), "T: in the picks panel it asks and moves the dropped photo to the Trash"); undo(s); close(s)
        // clip.mov.xmp can be from clip.mov or from clip.mov.JPG.
        (s, f, p) = make("Clip", .move) { photo(2, $0, "clip.mov.JPG"); put($0, "clip.mov.xmp", "edits") }; press(s, "clip.mov.JPG", "p"); ok(ls(p) == ["clip.mov.JPG", "clip.mov.xmp"], "Clip: clip.mov.JPG takes its XMP file along \(ls(p))"); s.putBack(); settle(s)
        put(f, "clip.mov", "a video"); press(s, "clip.mov.JPG", "p"); ok(ls(p) == ["clip.mov.JPG"] && text(f, "clip.mov.xmp") == "edits", "Clip: with clip.mov there it could be either's, so it stays \(ls(p)) (\(said(s)))"); close(s)

        // Smaller notes of the checks of 1.0.2. the user drags only the JPG home and then says: keep my choices, or: leave them.
        for fresh in [true, false] {
            (s, f, p) = make("JPG home \(fresh)", .move) { put($0, raw[0], "raw") }; press(s, j[0], "p"); try! fm.moveItem(at: p.appendingPathComponent(j[0]), to: f.appendingPathComponent(j[0])); s.saveNow(); close(s)
            s = Store(home: home); ready(s); s.askRestored = { _ in fresh }; open(s, f); settle(s)
            ok(s.items.count == j.count && s.problems == 0 && (fresh ? has(f, j[0]) && has(f, raw[0]) && ls(p).isEmpty : ls(p) == [raw[0], j[0]]), "Note 3: only the JPG was dragged home, \(fresh ? "Start fresh brings the RAW home too" : "Keep my choices moves both out again") \(ls(p)) (\(why(s, j[0])))"); close(s)
        }

        // The two rare notes of the last check of 1.0.2.
        (s, f, p) = make("Edited pick, new XMP"); press(s, j[0], "p"); spin(1.1); put(f, x[0], lightroom()); spin(1.1); var d = try! Data(contentsOf: p.appendingPathComponent(j[0])); d[d.count - 9] ^= 1; try! d.write(to: p.appendingPathComponent(j[0]))
        s = again(s, f); ok(s.problems == 0 && s.deliveredCount == 1, "Note 1: another app adds an XMP file, then the user edits the copy: nothing is missing (\(why(s, j[0])))"); close(s)
        if let cased {
            (s, f, p) = make("Three sessions", on: cased) { put($0, x[0], "edits") }; p = cased.appendingPathComponent("three picks"); s.changeSending(dest: p, mode: .move); press(s, j[0], "3"); s.saveNow(); close(s); rename(f, j[0], base[0] + ".jpg")
            s = Store(home: home); ready(s); open(s, f); settle(s); press(s, base[0] + ".jpg", "p"); s = again(s, f); press(s, base[0] + ".jpg", "u"); press(s, base[0] + ".jpg", "p")
            ok(ls(p) == [base[0] + ".jpg", x[0]] && s.problems == 0, "Note 2: a photo renamed in capitals on a disk that tells them apart keeps its XMP file in the third session \(ls(p)) (\(said(s)))"); close(s)
        }
    }
}

extension SelfTest {
    static func namesTrash(_ make: (String, (URL) -> Void) -> (URL, URL), _ start: (URL) -> Store, _ a: String, _ b: String, _ way: String, _ photo: (Int, URL, String) -> Void, _ put: @escaping (URL, String, String) -> Void) {
        func drop(_ s: Store) { s.askTrash = { _ in true }; s.setView(.one); s.finished = false; s.currentID = s.items.first { $0.name == a + ".JPG" }!.id; s.decide(.reject); settle(s); s.finished = true; key(s, "t"); wait(s) }
        let usual = Engine.bin; defer { Engine.bin = usual }     // each disk has its own Trash
        Engine.bin = { u in let d = u.deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("bin/\(UUID().uuidString)"); try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true); try Disk.rename(u, to: d.appendingPathComponent(u.lastPathComponent)); return d.appendingPathComponent(u.lastPathComponent) }
        var (f, _) = make("Trash own") { put($0, b + ".xmp", "edits"); put($0, b + ".CR3", "raw") }, s = start(f); let was = bytes(f)
        drop(s); ok(ls(f) == ["other.JPG"], "names, \(way): the Trash takes all three \(ls(f)) (\(s.toast?.text ?? ""))"); key(s, "z", cmd: true); wait(s); ok(bytes(f) == was && s.items.count == 2, "names, \(way): and undo brings them back \(ls(f)) \(ls(f).map(hex)) (\(s.toast?.text ?? ""))"); close(s)
        (f, _) = make("Trash late") { put($0, a + ".xmp", "edits") }; s = start(f); photo(2, f, b + ".PNG")
        drop(s); ok(!ls(f).contains(a + ".JPG") && ls(f).contains(a + ".xmp") && ls(f).contains(a + ".PNG"), "names, \(way): the XMP it shares with a late photo is not trashed \(ls(f))"); close(s)
    }
}
