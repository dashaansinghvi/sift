import Foundation

/// The file-safety bugs found in 1.0.1 on 23 Dec 2026. Done the way a user would do it: marks, another app that saves, another disk.
extension SelfTest {
    static func safetyTests(_ root: URL, _ real: URL, _ names: [String], _ home: URL) {
        let fm = FileManager.default, j = Array(names.prefix(6)), x = j.map { ($0 as NSString).deletingPathExtension + ".xmp" }, png = (j[3] as NSString).deletingPathExtension + ".PNG"
        let args = CommandLine.arguments, at = args.firstIndex(of: "--selftest")!, disk = args.count > at + 4 ? URL(fileURLWithPath: args[at + 4]) : nil
        func put(_ f: URL, _ n: String, _ d: Data) { try! fm.createDirectory(at: f, withIntermediateDirectories: true); try! d.write(to: f.appendingPathComponent(n)) }
        func put(_ f: URL, _ n: String, _ t: String) { put(f, n, Data(t.utf8)) }
        func has(_ f: URL, _ n: String) -> Bool { fm.fileExists(atPath: f.appendingPathComponent(n).path) }
        func read(_ f: URL, _ n: String) -> Data? { try? Data(contentsOf: f.appendingPathComponent(n)) }
        func text(_ f: URL, _ n: String) -> String? { read(f, n).map { String(decoding: $0, as: UTF8.self) } }
        func all(_ f: URL) -> [String: Data] { Dictionary(uniqueKeysWithValues: ls(f).compactMap { n in read(f, n).map { (n, $0) } }) }
        func date(_ f: URL, _ n: String, _ d: Any) { try! fm.setAttributes([.modificationDate: d], ofItemAtPath: f.appendingPathComponent(n).path) }
        func when(_ f: URL, _ n: String) -> Any { try! fm.attributesOfItem(atPath: f.appendingPathComponent(n).path)[.modificationDate]! }
        func photo(_ k: Int, _ f: URL, _ n: String) { try? fm.removeItem(at: f.appendingPathComponent(n)); try! fm.copyItem(at: real.appendingPathComponent(names[k]), to: f.appendingPathComponent(n)) }
        func make(_ name: String, _ mode: SendMode, rejects: Bool = false, on: URL? = nil, _ dress: (URL) -> Void = { _ in }) -> (Store, URL, URL) {
            let f = (on ?? root).appendingPathComponent(name), p = root.appendingPathComponent(name + " picks")
            try! fm.createDirectory(at: f, withIntermediateDirectories: true); for (k, n) in j.enumerated() { photo(k, f, n) }; dress(f)
            UserDefaults.standard.set(true, forKey: "startedOnce")
            let s = Store(home: home); s.askRestored = { _ in false }; open(s, f); if s.stage == .setup { s.start() }
            s.changeSending(dest: p, mode: mode, split: SplitBy.none, moveRejects: rejects); settle(s); return (s, f, p)
        }
        func mark(_ s: Store, _ n: String, _ m: Mark) { s.setView(.one); s.finished = false; s.currentID = s.items.first { $0.name == n }!.id; m == .none ? s.clearMark() : s.decide(m); settle(s) }
        func close(_ s: Store) { s.closeSession(); while s.stage != .welcome { spin(0.02) } }
        func said(_ s: Store) -> String { s.toast?.text ?? s.problem?.text(destination: root, count: 1) ?? "" }
        let bin = Engine.bin, noTrash: (URL) throws -> Void = { _ in throw NSError(domain: NSCocoaErrorDomain, code: NSFeatureUnsupportedError) }

        // 1. A move to another disk is a copy, and then the original goes to the Trash.
        if let disk {
            var (s, f, p) = make("Two disks", .move, on: disk) { put($0, x[0], "edits") }; let f0 = all(f), two = [j[0]: f0[j[0]]!, x[0]: f0[x[0]]!]
            func inBin() -> [String: Data] { Dictionary(binned.map { ($0.lastPathComponent, (try? Data(contentsOf: $0)) ?? Data()) }, uniquingKeysWith: { a, _ in a }) }
            binned = []; mark(s, j[0], .pick); ok(!has(f, j[0]) && all(p) == two && inBin() == two, "1: a move to another disk puts the originals in the Trash, not away for good \(inBin().keys.sorted())")
            binned = []; mark(s, j[0], .none); ok(all(f) == f0 && ls(p).isEmpty && inBin() == two, "1: the way back does the same \(inBin().keys.sorted())")
            Engine.bin = noTrash; mark(s, j[0], .pick)
            let why = s.problem?.text(destination: p, count: 1) ?? ""
            ok(all(f) == f0 && ls(p).isEmpty && s.problems == 1 && why.contains("no Trash"), "1: a disk without a Trash: the original stays, no copy is left, the user is told (\(why))")
            mark(s, j[0], .none); Engine.bin = bin; mark(s, j[0], .pick); Engine.bin = noTrash; mark(s, j[0], .none); Engine.bin = bin
            ok(all(f) == f0 && all(p) == two && s.problems == 0 && said(s).contains("no Trash"), "1: no Trash on the way back: the photo is home, the copy stays (\(said(s)))"); close(s)
            var lost = 0, hits = 0, touched = 0, kept = 0; let old = Date(timeIntervalSince1970: 1_700_000_000)
            for k in 0..<8 {      // four saved with the old date, so only the bytes tell; four with the same bytes, so only the date tells
                let big = Data(repeating: 7, count: 24 << 20); (s, f, p) = make("Saved \(k)", .move, on: disk) { put($0, j[2], big); date($0, j[2], old) }
                let u = f.appendingPathComponent(j[2]), ready = DispatchSemaphore(value: 0); var hit = false
                func part() -> Int { ((try? fm.contentsOfDirectory(atPath: p.path)) ?? []).filter { $0.hasSuffix(".part") }.compactMap { (try? fm.attributesOfItem(atPath: p.path + "/" + $0))?[.size] as? Int }.max() ?? 0 }
                Thread.detachNewThread { ready.signal(); let end = Date().addingTimeInterval(3)
                    while Date() < end { if part() > 2 << 20 { if k > 3 { try? fm.setAttributes([.modificationDate: Date()], ofItemAtPath: u.path) } else if let h = try? FileHandle(forWritingTo: u) { try? h.write(contentsOf: Data("SAVED".utf8)); try? h.close(); try? fm.setAttributes([.modificationDate: old], ofItemAtPath: u.path) }; hit = part() > 0; return } } }
                ready.wait(); mark(s, j[2], .pick)
                if hit && k > 3 { touched += 1; if has(f, j[2]) && ls(p).isEmpty && (s.problem?.text(destination: p, count: 1) ?? "").contains("changed while") { kept += 1 } }
                if hit && k < 4 { hits += 1; if ![f.appendingPathComponent(j[2]), p.appendingPathComponent(j[2])].contains(where: { (try? Data(contentsOf: $0))?.prefix(5) == Data("SAVED".utf8) }) { lost += 1 } }
                close(s); try? fm.removeItem(at: f); try? fm.removeItem(at: p)
            }
            ok(lost == 0 && hits > 0, "1: another app saves the original while it is being moved: that version is never lost (\(lost) lost of \(hits) tries that hit the moment)")
            ok(kept == touched && touched > 0, "1: an original saved again since the copy began stays, no copy is left, the user is told (\(kept) of \(touched))")
        }

        // 2. Hidden files that are not Sift's.
        for m in [SendMode.copy, .move] {
            let (s, _, p) = make("Part \(m.rawValue)", m, on: disk); put(p, ".\(j[0]).part", "someone else"); mark(s, j[0], .pick)
            ok(text(p, ".\(j[0]).part") == "someone else" && has(p, j[0]), "2: \(m.rawValue): a hidden file called .\(j[0]).part is left alone"); mark(s, j[0], .none); close(s)
        }

        // 3. Only a copy that holds the same as its original goes to the Trash.
        var (s, f, p) = make("Copies", .copy) { put($0, x[0], "edits A"); put($0, x[1], "edits A") }; let c0 = all(f)
        for n in [0, 1, 2, 3] { mark(s, j[n], .pick) }
        put(p, x[0], "edits B"); mark(s, j[0], .none); ok(text(p, x[0]) == "edits B" && !has(p, j[0]), "3: a copied XMP file edited within 2 seconds, same length, stays (\(said(s)))")
        let d1 = when(p, j[1]); var one = read(p, j[1])!; one[one.count - 9] ^= 1; put(p, j[1], one); date(p, j[1], d1); mark(s, j[1], .none)
        ok(read(p, j[1]) == one && !has(p, x[1]), "3: a copy edited by a tool that keeps size and date stays, its unchanged XMP file goes (\(said(s)))")
        let old = read(p, j[2]); photo(5, f, j[2]); mark(s, j[2], .none); ok(read(p, j[2]) == old, "3: the original is another photo by now: the copy, the last one, stays (\(said(s)))")
        binned = []; date(p, j[3], Date()); mark(s, j[3], .none); ok(!has(p, j[3]) && binned.count == 1, "3: a copy that is the same goes to the Trash as before, whatever its date")
        ok(all(f).filter { $0.key != j[2] } == c0.filter { $0.key != j[2] }, "3: and no original changed"); close(s)

        // 4. A sidecar two photos could share.
        for (n, other) in [(j[3], png), (png, j[3])] {
            (s, f, p) = make("Shared \(n)", .move, rejects: true) { photo(3, $0, png); put($0, x[3], "edits") }
            mark(s, n, .pick); ok(!has(f, n) && has(f, other) && text(f, x[3]) == "edits", "4: \(n) moves to the picks, the XMP file it shares with \(other) stays (\(said(s)))")
            mark(s, n, .reject); ok(!has(f, n) && text(f, x[3]) == "edits", "4: the same when \(n) is rejected and moved"); s.putBack(); settle(s); ok(has(f, n) && text(f, x[3]) == "edits" && ls(p).isEmpty, "4: and all is home again"); close(s)
        }
        (s, f, p) = make("Shared later", .move) { put($0, x[3], "edits"); put($0, x[4], "edits") }; photo(3, f, png); mark(s, j[3], .pick); ok(text(f, x[3]) == "edits", "4: also when the second photo appears later")
        mark(s, j[4], .pick); ok(text(p, x[4]) == "edits" && !has(f, x[4]), "4: a sidecar that is the photo's own still moves with it"); close(s)
        (s, f, p) = make("Shared copy", .copy) { photo(3, $0, png); put($0, x[3], "edits") }; mark(s, j[3], .pick); ok(text(p, x[3]) == "edits" && text(f, x[3]) == "edits", "4: Copy still copies it, that moves nothing"); mark(s, j[3], .none); ok(ls(p).isEmpty, "4: and takes the copy back"); close(s)
    }
}
