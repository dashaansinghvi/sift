import AppKit

/// The seven file-safety bugs an independent check found on 23 Dec 2026, and others of their kind.
/// Everything is done the way the user would do it (keys, buttons, another app writing files), so the same tests also run on older code.
extension SelfTest {
    static func lightroom() -> String { "<x:xmpmeta crs:Exposure2012=\"+0.35\" xmp:Rating=\"2\"/>" }      // stands in for the edits of another app
    static func changedFiles(_ a: [String: Data], _ b: [String: Data]) -> [String] { Set(a.keys).union(b.keys).filter { a[$0] != b[$0] }.sorted() }

    static func safetyTests(_ root: URL, _ real: URL, _ names: [String], _ home: URL) {
        let fm = FileManager.default, stems = names.map { ($0 as NSString).deletingPathExtension }
        let args = CommandLine.arguments, at0 = args.firstIndex(of: "--selftest")!
        let cardFolder = args.count > at0 + 3 ? URL(fileURLWithPath: args[at0 + 3]) : nil
        let cased = ProcessInfo.processInfo.environment["SIFT_CASED"].map { URL(fileURLWithPath: $0) }
        func put(_ f: URL, _ name: String, _ t: String) { try! Data(t.utf8).write(to: f.appendingPathComponent(name)) }
        func has(_ f: URL, _ name: String) -> Bool { fm.fileExists(atPath: f.appendingPathComponent(name).path) }
        func read(_ f: URL, _ name: String) -> String? { try? String(contentsOf: f.appendingPathComponent(name), encoding: .utf8) }
        func edit(_ f: URL, _ name: String, _ a: String, _ b: String) { let t = read(f, name)!; precondition(t.contains(a)); put(f, name, t.replacingOccurrences(of: a, with: b)) }
        func photo(_ n: Int, _ f: URL, _ name: String) { try! fm.copyItem(at: real.appendingPathComponent(names[n]), to: f.appendingPathComponent(name)) }
        func item(_ s: Store, _ name: String) -> Item? { s.items.first { $0.name == name } }
        func at(_ s: Store, _ name: String) { s.endCompare(); s.setView(.one); s.finished = false; s.currentID = item(s, name)!.id }
        func press(_ s: Store, _ name: String, _ keys: String) { for k in keys { at(s, name); key(s, String(k)) }; settle(s) }
        func toTrash(_ s: Store) { s.finished = true; key(s, "t"); wait(s) }
        func undo(_ s: Store) { key(s, "z", cmd: true); wait(s) }
        func openAgain(_ f: URL) -> Store { let s = Store(home: home); s.askTrash = { _ in true }; s.askRestored = { _ in false }; open(s, f); if s.stage == .setup { s.start() }; settle(s); return s }
        func make(_ name: String, _ mode: SendMode = .copy, rejects: Bool = false, in where0: URL? = nil, _ dress: @escaping (URL) -> Void = { _ in }) -> (Store, URL, URL) {
            let (s, f) = folder(where0 ?? root, real, Array(names.prefix(6)), home, name, mode, rejects: rejects, prepare: dress)
            s.askTrash = { _ in true }
            return (s, f, URL(fileURLWithPath: f.path + " picks"))
        }
        let j = names, jx = stems.map { $0 + ".xmp" }, raw = stems.map { $0 + ".CR3" }
        var (s, f, p) = make("Bare"); close(s)

        // 1. Nothing on a camera card is ever deleted, moved or written.
        if let c = cardFolder {
            let was = bytes(c); s = openAgain(c); p = root.appendingPathComponent("Card picks"); s.changeSending(dest: p); settle(s)
            let n = "IMG_0001"; press(s, n + ".JPG", "4p")
            put(c, n + ".xmp", "from another app"); let now = bytes(c)
            s.putBack(); settle(s)
            ok(bytes(c) == now && now.count == was.count + 1, "1 card: Put everything back leaves an XMP file on the card alone")
            try? fm.removeItem(at: c.appendingPathComponent(n + ".xmp")); close(s)
        }
        for m in [SendMode.copy, .move] {
            // The disk turns out to be a card while the folder is open: whatever the user does, not a byte changes.
            (s, f, p) = make("Card \(m.rawValue)", m, rejects: true) { put($0, raw[0], "raw"); put($0, jx[0], lightroom()) }
            press(s, j[0], "4p"); press(s, j[1], "3p"); press(s, j[2], "x"); let usual = Engine.protected, f0 = bytes(f), p0 = bytes(p), r = URL(fileURLWithPath: f.path + " rejected"), r0 = bytes(r)
            Engine.protected = { _ in true }
            press(s, j[0], "2u"); press(s, j[1], "x5"); press(s, j[3], "p4"); press(s, j[4], "x"); press(s, j[2], "p"); s.changeSending(mode: m == .copy ? .move : .copy); settle(s); toTrash(s); s.putBack(); settle(s)
            ok(bytes(f) == f0 && bytes(p) == p0 && bytes(r) == r0, "1 \(m.rawValue): on a card nothing is written, moved or deleted, whatever the user presses (\(changedFiles(f0, bytes(f)) + changedFiles(p0, bytes(p)) + changedFiles(r0, bytes(r))))")
            Engine.protected = usual; s.resync(again: true); settle(s); close(s)
        }

        // 2. Sift never writes an XMP file, whatever the user presses: every sidecar stays as it was, and none appears.
        for m in [SendMode.copy, .move] {
            (s, f, p) = make("Never XMP \(m.rawValue)", m, rejects: true) { put($0, raw[0], "raw"); put($0, jx[0], lightroom()); put($0, raw[0] + ".xmp", "darktable"); put($0, jx[1], lightroom()); photo(3, $0, stems[3] + ".PNG"); put($0, jx[3], lightroom()) }
            let all = bytes(f), r = URL(fileURLWithPath: f.path + " rejected"); func sides() -> [Data] { [f, p, r].flatMap { bytes($0) }.filter { $0.key.lowercased().hasSuffix(".xmp") }.map(\.value) }
            for (n, k) in zip(j, ["4p6", "p39", "2x7", "p18", "5u4", "x3p"]) { press(s, n, k) }
            s.changeSending(split: .stars); settle(s); press(s, j[0], "1"); press(s, j[1], "5"); s.changeSending(split: SplitBy.none); settle(s); s.resync(again: true); settle(s)
            ok(Set(sides()).isSubset(of: [Data(lightroom().utf8), Data("darktable".utf8)]) && sides().count == (m == .copy ? 7 : 4), "2: \(m.rawValue): stars, picks, drops, folders by stars: only whole sidecars, byte for byte (\(sides().count))")
            s.putBack(); settle(s); ok(bytes(f) == all && ls(p).isEmpty && ls(r).isEmpty && s.items.first { $0.name == j[1] }?.stars == 5, "2: \(m.rawValue): and Put everything back leaves the folder as it was \(changedFiles(all, bytes(f)))"); close(s)
        }
        // A session of a test build that had labels and XMP values opens, with its marks and stars.
        (s, f, p) = make("Labels") { put($0, jx[0], lightroom()) }; press(s, j[0], "4p"); press(s, j[1], "2"); close(s)
        for x in ls(home.appendingPathComponent("sessions")) {
            let u = home.appendingPathComponent("sessions/" + x); guard var o = try? JSONSerialization.jsonObject(with: Data(contentsOf: u)) as? [String: Any], o["source"] as? String == f.path, var r = o["records"] as? [String: [String: Any]] else { continue }
            for (k, var v) in r { v["label"] = "Red"; v["xmpBase"] = ["stars": 0, "label": ""]; v["xmpWant"] = ["stars": 4, "label": "Red"]; r[k] = v }
            o["records"] = r; o["xmp"] = true; try! JSONSerialization.data(withJSONObject: o).write(to: u)
        }
        s = openAgain(f); ok(item(s, j[0])?.stars == 4 && item(s, j[0])?.mark == .pick && item(s, j[1])?.stars == 2 && s.problems == 0 && s.deliveredCount == 1, "2: a session with labels opens without them"); press(s, j[0], "6"); s.putBack(); settle(s); ok(read(f, jx[0]) == lightroom() && ls(p).isEmpty, "2: and its XMP file is not touched"); close(s)

        // 3. A sidecar two photos could share stays where it is.
        let pair: (URL) -> Void = { photo(3, $0, stems[3] + ".PNG"); put($0, jx[3], lightroom()) }
        let png = stems[3] + ".PNG"
        for (keep, drop) in [(png, j[3]), (j[3], png)] {
            (s, f, p) = make("Shared \(drop)") { pair($0) }; press(s, keep, "p"); press(s, drop, "x"); toTrash(s)
            ok(!has(f, drop) && has(f, keep) && read(f, jx[3]) == lightroom(), "3: \(drop) goes to the Trash, the XMP file it shares with \(keep) stays"); undo(s); close(s)
            (s, f, p) = make("Shared move \(drop)", .move, rejects: true) { pair($0) }; press(s, keep, "p")
            ok(!has(f, keep) && read(f, jx[3]) == lightroom(), "3: moving \(keep) to the picks leaves the shared file"); press(s, keep, "u"); press(s, drop, "x")
            ok(!has(f, drop) && read(f, jx[3]) == lightroom(), "3: moving \(drop) aside leaves it too"); s.putBack(); settle(s); close(s)
        }
        (s, f, p) = make("Shared later") { put($0, jx[3], lightroom()); put($0, jx[4], lightroom()) }
        for n in [3, 4] { photo(n, f, stems[n] + ".PNG") }
        press(s, j[3], "x"); toTrash(s); ok(!has(f, j[3]) && read(f, jx[3]) == lightroom(), "3: a second photo appears while the folder is open: the XMP file is not taken to the Trash"); close(s)

        // 4. Undo when part of a photo cannot come back.
        let bin = Engine.bin; var went: [String: URL] = [:]
        Engine.bin = { u in let to = try bin(u); went[u.lastPathComponent] = to; return to }
        for aside in [false, true] {
            let word = aside ? "4 moved aside" : "4"
            (s, f, p) = make("Undo part \(aside)", rejects: aside) { put($0, raw[0], "raw 0"); put($0, jx[0], lightroom()); put($0, jx[2], lightroom()) }
            let d = aside ? URL(fileURLWithPath: f.path + " rejected") : f
            press(s, j[0], "x"); press(s, j[2], "x"); toTrash(s)
            try! fm.removeItem(at: went[j[2]]!); try! fm.createDirectory(at: d, withIntermediateDirectories: true); put(d, j[0], "a stranger"); undo(s)
            ok(s.items.allSatisfy { !FileTypes.sidecar.contains($0.url.pathExtension.lowercased()) && !FileTypes.sidecar.contains($0.files[0].pathExtension.lowercased()) }, "\(word): a sidecar alone never becomes a photo \(s.items.map(\.name).filter { $0.hasSuffix(".xmp") })")
            ok(!has(d, jx[2]) && !has(d, jx[0]) && read(d, j[0]) == "a stranger", "\(word): a sidecar does not come back alone, or next to a stranger")
            let left = item(s, raw[0]); ok(left != nil && read(d, raw[0]) == "raw 0" && left?.mark == .reject, "\(word): the RAW is back in the list as a photo of its own")
            try? fm.removeItem(at: d.appendingPathComponent(j[0])); toTrash(s)
            ok(!has(d, raw[0]) && item(s, raw[0]) == nil, "\(word): and can go to the Trash again (\(s.toast?.text ?? ""))")
            undo(s); if item(s, raw[0]) != nil { press(s, raw[0], "p"); ok(has(p, raw[0]), "\(word): back again, it can be picked"); s.putBack(); settle(s) }
            ok(read(f, raw[0]) == "raw 0", "\(word): and Put everything back takes it home"); close(s)
        }
        Engine.bin = bin

        // 5. A copy another app has worked on is their work.
        (s, f, p) = make("Edited") { put($0, jx[0], lightroom()) }
        press(s, j[0], "p"); edit(p, jx[0], "+0.35", "+1.35"); press(s, j[0], "u")
        ok(read(p, jx[0])?.contains("+1.35") == true && !has(p, j[0]), "5: a copied XMP file edited within 2 seconds, same length, stays when the pick is taken back"); close(s)
        (s, f, p) = make("Edited photo"); press(s, j[0], "p")
        var d = try! Data(contentsOf: p.appendingPathComponent(j[0])); d[d.count - 9] ^= 1; try! d.write(to: p.appendingPathComponent(j[0])); press(s, j[0], "u")
        ok((try? Data(contentsOf: p.appendingPathComponent(j[0]))) == d, "5: the same for a copied photo with one byte changed"); close(s)
        (s, f, p) = make("Edited, date kept"); press(s, j[0], "p"); let u = p.appendingPathComponent(j[0]), date = try! fm.attributesOfItem(atPath: u.path)[.modificationDate]!
        try! d.write(to: u); try! fm.setAttributes([.modificationDate: date], ofItemAtPath: u.path); press(s, j[0], "u")
        ok((try? Data(contentsOf: u)) == d, "5: and when the other app kept the file's date, as some tools do"); close(s)

        (s, f, p) = make("Original replaced"); press(s, j[0], "p"); let one = bytes(p); try! fm.removeItem(at: f.appendingPathComponent(j[0])); photo(5, f, j[0]); press(s, j[0], "u")
        ok(bytes(p) == one && s.toast?.text.contains("not the same as the original any more") == true, "5: when the original is another photo by now, the copy is the only one left and stays (\(s.toast?.text ?? ""))"); close(s)

        // A session saved by 1.0.1 has no stamps.
        (s, f, p) = make("Old session"); press(s, j[0], "p"); press(s, j[1], "p"); close(s)
        for x in ls(home.appendingPathComponent("sessions")) {
            let u = home.appendingPathComponent("sessions/" + x); guard var o = try? JSONSerialization.jsonObject(with: Data(contentsOf: u)) as? [String: Any], o["source"] as? String == f.path, var r = o["records"] as? [String: [String: Any]] else { continue }
            for (k, var v) in r { v["prints"] = nil; r[k] = v }
            o["records"] = r; try! JSONSerialization.data(withJSONObject: o).write(to: u)
        }
        let v = p.appendingPathComponent(j[1]), when = try! fm.attributesOfItem(atPath: v.path)[.modificationDate]!; try! d.write(to: v); try! fm.setAttributes([.modificationDate: when], ofItemAtPath: v.path)
        s = openAgain(f); ok(s.picked.count == 2 && s.problems == 0, "5: a session of 1.0.1 opens"); press(s, j[0], "u"); press(s, j[1], "u")
        ok(ls(p) == [j[1]] && (try? Data(contentsOf: v)) == d, "5: there an unchanged copy goes and an edited one stays \(ls(p))"); close(s)

        // 6. Every file of a photo is checked, not only the first.
        for (what, new) in [("other size", "another raw file"), ("same size", "RAW 0")] {
            (s, f, p) = make("Raw \(what)") { put($0, raw[0], "raw 0") }; put(f, raw[0], new); press(s, j[0], "x"); toTrash(s)
            ok(has(f, j[0]) && read(f, raw[0]) == new && item(s, j[0]) != nil, "6: a RAW replaced since (\(what)) keeps the whole photo out of the Trash (\(s.toast?.text ?? ""))"); close(s)
            (s, f, p) = make("Raw aside \(what)", rejects: true) { put($0, raw[0], "raw 0") }; let r = URL(fileURLWithPath: f.path + " rejected"); put(f, raw[0], new); press(s, j[0], "x"); toTrash(s)
            ok(read(r, raw[0]) == new && has(r, j[0]), "6: the same when it was moved aside first (\(what))"); s.putBack(); settle(s); close(s)
        }

        (s, f, p) = make("Last moment") { put($0, raw[0], "raw 0"); put($0, jx[0], lightroom()) }; press(s, j[0], "x"); let all6 = bytes(f)
        Engine.bin = { u in let to = try bin(u); if u.lastPathComponent == j[0] { put(f, raw[0], "RAW 0") }; return to }
        toTrash(s); Engine.bin = bin
        ok(has(f, j[0]) && read(f, raw[0]) == "RAW 0" && read(f, jx[0]) == lightroom() && bytes(f).count == all6.count && item(s, j[0]) != nil, "6: the RAW is saved while its JPEG is on the way to the Trash: all of the photo is back (\(s.toast?.text ?? ""))"); close(s)

        // 7. A disk where IMG.JPG and IMG.jpg are two files.
        if let cased {
            (s, f, p) = make("Cased", in: cased) { photo(3, $0, stems[3] + ".Png"); put($0, jx[3], lightroom()); put($0, raw[0], "raw 0"); put($0, raw[0] + ".XMP", "darktable"); photo(4, $0, stems[4].lowercased() + ".png"); put($0, jx[4], lightroom()) }
            press(s, j[3], "x"); press(s, j[4], "x"); press(s, j[0], "x"); toTrash(s)
            ok(!has(f, j[3]) && !has(f, j[4]) && read(f, jx[3]) == lightroom() && read(f, jx[4]) == lightroom(), "7: IMG.JPG and IMG.Png share a file, or names that differ in capitals only: it stays when one of the two goes to the Trash")
            ok(ls(f).filter { $0.hasPrefix(stems[0]) }.isEmpty, "7: the other photo goes whole, IMG.CR3.XMP too \(ls(f).filter { $0.hasPrefix(stems[0]) })"); undo(s); close(s)
        }

        // More of the same kinds, found while fixing those.
        for m in [SendMode.copy, .move] {
            (s, f, p) = make("Part \(m.rawValue)", m) { put(URL(fileURLWithPath: $0.path + " picks").mk, "." + j[0] + ".part", "their own file") }
            press(s, j[0], "pu"); ok(read(p, "." + j[0] + ".part") == "their own file", "more, \(m.rawValue): a file with the name of Sift's half files is not Sift's to delete"); close(s)
            (s, f, p) = make("Stranger \(m.rawValue)", m) { put(URL(fileURLWithPath: $0.path + " picks").mk, jx[0], "a stranger's edits") }
            press(s, j[0], "p"); let there = ls(p); press(s, j[0], "u")
            ok(there.count == 2 && read(p, jx[0]) == "a stranger's edits" && !has(f, jx[0]) && has(f, j[0]), "more, \(m.rawValue): a stranger's sidecar in the picks folder stays there \(there)"); close(s)
        }
        (s, f, p) = make("Late pick", .move) { put($0, raw[0], "raw 0") }; press(s, j[0], "p"); put(p, jx[0], lightroom()); press(s, j[0], "u")
        ok(read(f, jx[0]) == lightroom() && ls(p).isEmpty, "more: edits another app saved next to a moved pick go home with it"); close(s)
        (s, f, p) = make("Gone sidecar", .move) { put($0, jx[0], lightroom()) }; press(s, j[0], "p"); try? fm.removeItem(at: p.appendingPathComponent(jx[0])); press(s, j[0], "u")
        ok(has(f, j[0]) && s.problems == 0, "more: a sidecar another app removed does not keep the photo from going home"); close(s)


        // The smaller notes.
        ok(Store.count(1, videos: 1, "dropped ") == "1 dropped video" && Store.count(3, videos: 0) == "3 photos" && Store.count(5, videos: 2, "dropped ") == "5 dropped photos and videos" && Store.TrashAsk(photos: 2, files: 2, bytes: 1, skipped: 0, videos: 2).what == "2 dropped videos", "note: videos are called videos")
        (s, f, p) = make("Read only"); close(s); chmod(f.path, 0o555); s = openAgain(f)
        ok(s.copyOnly && !s.onCameraCard && !s.modeDescription.contains("card"), "note: a folder that is no card is not called one"); settle(s); close(s); chmod(f.path, 0o755)
        (s, f, p) = make("Late aside", rejects: true); press(s, j[0], "x"); let r = URL(fileURLWithPath: f.path + " rejected"); put(r, jx[0], lightroom())
        toTrash(s); undo(s); s.putBack(); settle(s); ok(read(f, jx[0]) == lightroom() && !fm.fileExists(atPath: r.path), "note: a sidecar that arrived in the rejected folder comes home with its photo"); close(s)
    }
}
private extension URL { var mk: URL { try! FileManager.default.createDirectory(at: self, withIntermediateDirectories: true); return self } }
