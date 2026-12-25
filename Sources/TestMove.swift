import Foundation

/// The file rules of 1.0.2, each with the bug that made it. Found on 23 Dec 2026. Done the way the user would do it: marks, another app that saves, another disk.
extension SelfTest {
    static func moveTests(_ root: URL, _ real: URL, _ names: [String], _ home: URL) {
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
        func photo(_ k: Int, _ f: URL, _ n: String) { try! fm.createDirectory(at: f, withIntermediateDirectories: true); try? fm.removeItem(at: f.appendingPathComponent(n)); try! fm.copyItem(at: real.appendingPathComponent(names[k]), to: f.appendingPathComponent(n)) }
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
        func reconcile(files: [URL], have: Delivery?, want: Want?) -> (Delivery?, Error?) {
            let s = Engine.settle(files: files, have: have, want: want); return (s.sent, s.error)
        }
        let bin = Engine.bin, noTrash: (URL) throws -> URL? = { _ in throw NSError(domain: NSCocoaErrorDomain, code: NSFeatureUnsupportedError) }

        // 1. Move works inside one disk only. To another disk nothing moves and nothing is deleted.
        let only = "Move works only on the same disk. Use Copy."
        func why(_ s: Store) -> String { s.problem?.text(destination: s.dest, count: s.problems) ?? "" }
        func give(_ s: Store, _ n: String, _ d: Delivery?) { s.items.first { $0.name == n }!.sent = d }
        func away(_ f: URL, _ n: String, _ p: URL) -> SentFile {      // the way 1.0.1 left it: the file on the other disk, the original gone
            let to = p.appendingPathComponent(n); try! fm.createDirectory(at: p, withIntermediateDirectories: true); try! fm.copyItem(at: f.appendingPathComponent(n), to: to); try! fm.removeItem(at: f.appendingPathComponent(n))
            let a = try! fm.attributesOfItem(atPath: to.path); return SentFile(from: f.path + "/" + n, to: to.path, size: (a[.size] as! NSNumber).int64Value, mtime: (a[.modificationDate] as! Date).timeIntervalSince1970, adopted: false)
        }
        if let disk {
            binned = []
            var (s, f, p) = make("One disk", .copy) { put($0, x[0], "edits") }; let f0 = all(f), far = disk.appendingPathComponent("far")
            s.changeSending(dest: far); s.changeSending(mode: .move); settle(s)
            ok(s.mode == .copy && s.dest == far && s.toast?.text == only, "1: picks folder on another disk: Move is refused and the user is told (\(said(s)))")
            s.changeSending(dest: p); s.changeSending(mode: .move); s.changeSending(dest: far); settle(s)
            ok(s.mode == .move && s.dest == p && s.toast?.text == only, "1: in Move, a folder on another disk is refused and the user is told (\(said(s)))")
            for (n, d) in [("folder", far), ("link", root.appendingPathComponent("far link"))] {
                try! fm.createDirectory(at: far, withIntermediateDirectories: true); if n == "link" { try! fm.createSymbolicLink(at: d, withDestinationURL: far) }
                s.dest = d; mark(s, j[0], .pick); ok(all(f) == f0 && ls(far).isEmpty && why(s) == only && s.problems == 1, "1: the engine refuses it too, \(n) on another disk (\(why(s)))"); mark(s, j[0], .none)
                s.dest = p; s.changeSending(dest: d); settle(s); ok(s.dest == p, "1: and so does the choice of that \(n)"); s.dest = p
            }
            mark(s, j[0], .pick); let moved = [j[0]: f0[j[0]]!, x[0]: f0[x[0]]!]; ok(all(p) == moved && !has(f, j[0]) && !has(f, x[0]), "1: on the same disk Move works"); mark(s, j[0], .none); ok(all(f) == f0 && ls(p).isEmpty, "1: and back"); close(s)
            UserDefaults.standard.set("move", forKey: "mode"); let e = disk.appendingPathComponent("Outside"); try! fm.createDirectory(at: e, withIntermediateDirectories: true); photo(0, e, j[0])
            s = Store(home: home); open(s, e); ok(s.mode == .copy && UserDefaults.standard.string(forKey: "mode") == "move", "1: a new folder on another disk than its picks starts in Copy, their own choice is kept"); close(s); UserDefaults.standard.removeObject(forKey: "mode")

            // A session of 1.0.1 that moved to another disk, with its RAW.
            (s, f, p) = make("Old session", .move) { put($0, (j[0] as NSString).deletingPathExtension + ".CR3", "raw"); put($0, x[1], "edits") }; let g0 = all(f), cr = (j[0] as NSString).deletingPathExtension + ".CR3", q = disk.appendingPathComponent("Old picks")
            s.dest = q; for (n, l) in [(j[0], [j[0], cr]), (j[1], [j[1], x[1]])] { let d = Delivery(mode: .move, folder: q.path, files: l.map { away(f, $0, q) }), i = s.items.first { $0.name == n }!; i.mark = .pick; i.sent = d }
            s.saveNow(); let out = all(q); close(s); s = Store(home: home); s.askRestored = { _ in false }; open(s, f); settle(s)
            ok(s.problems == 0 && s.items.filter { $0.mark == .pick }.count == 2 && all(q) == out, "1: a session of 1.0.1 with files on another disk opens, nothing moves")
            s.putBack(); settle(s); ok(all(f) == g0 && all(q) == out && s.problems == 0 && said(s).contains("a copy stays in Old picks"), "1: Put everything back copies them home, the other disk keeps its copy, the user is told (\(said(s)))")
            ok(binned.isEmpty, "1: nothing of this went to the Trash"); close(s)

            // The same with the first disk full: the photo fits, its RAW does not.
            let big = Data(repeating: 7, count: 12 << 20), full = disk.appendingPathComponent("filler")
            (s, f, p) = make("Full", .copy, on: disk) { put($0, cr, big) }; let b0 = all(f); s.changeSending(dest: p); let i = s.items.first { $0.name == j[0] }!
            i.mark = .pick; i.sent = Delivery(mode: .move, folder: p.path, files: [away(f, j[0], p), away(f, cr, p)])
            fm.createFile(atPath: full.path, contents: nil); let h = FileHandle(forWritingAtPath: full.path)!; func room() -> Int { ((try? fm.attributesOfFileSystem(forPath: disk.path))?[.systemFreeSize] as? NSNumber)?.intValue ?? 0 }
            while room() > 9 << 20 { h.write(Data(count: 1 << 20)); try? h.synchronize() }
            mark(s, j[0], .none); ok(has(f, j[0]) && !has(f, cr) && all(p)[cr] == big && s.problems == 1 && why(s).contains("Not enough space on \(Store.volumeName(disk))") && why(s).contains(cr), "6: no room at home for the RAW: the user is told which file and which disk (\(why(s)))")
            s.resync(again: true); settle(s); ok(s.problems == 1 && has(p, cr) && ls(f).allSatisfy { !$0.contains(".part") }, "6: Try again: the RAW still counts, no half file"); try? h.close(); try! fm.removeItem(at: full)
            s.resync(again: true); settle(s); ok(all(f) == b0 && s.problems == 0, "6: with room again, Try again brings it home (\(why(s)))"); close(s); try? fm.removeItem(at: f)
        }
        let card = Engine.protected; Engine.protected = { _ in false }      // the test card stands in for a plain FAT or ExFAT disk
        for v in args.count > at + 3 ? [URL(fileURLWithPath: args[at + 3])] : [] {
            let d = v.appendingPathComponent("rename test"), a = d.appendingPathComponent("a.jpg"), to = d.appendingPathComponent("to"); put(d, "a.jpg", "one"); put(to, "a.jpg", "two")
            let r = reconcile(files: [a], have: nil, want: Want(mode: .move, folder: to.path)); ok(text(to, "a.jpg") == "two" && text(to, "a 2.jpg") == "one" && !has(d, "a.jpg"), "1: Move on a FAT disk never overwrites")
            _ = reconcile(files: [a], have: r.0, want: nil); ok(text(d, "a.jpg") == "one" && ls(to) == ["a.jpg"], "1: and back")
            let g = d.appendingPathComponent("gone.jpg"), n = reconcile(files: [a, g], have: nil, want: Want(mode: .move, folder: d.appendingPathComponent("t2").path)); ok(n.0 == nil && n.1 != nil && text(d, "a.jpg") == "one" && ls(d.appendingPathComponent("t2")).isEmpty, "1: a second file that is gone: the first is back, no empty file is left \(ls(d))")
            let c = reconcile(files: [a], have: nil, want: Want(mode: .copy, folder: d.appendingPathComponent("t3").path)); ok(c.1 == nil && ls(d.appendingPathComponent("t3")) == ["a.jpg"], "1: Copy works there too"); try? fm.removeItem(at: d)
        }

        Engine.protected = card

        // 2. Hidden files that are not Sift's.
        for m in [SendMode.copy, .move] {
            let (s, _, p) = make("Part \(m.rawValue)", m); put(p, ".\(j[0]).part", "their own"); mark(s, j[0], .pick)
            ok(text(p, ".\(j[0]).part") == "their own" && has(p, j[0]), "2: \(m.rawValue): a hidden file called .\(j[0]).part is left alone"); mark(s, j[0], .none); close(s)
        }

        // 3. Only a copy that holds the same as its original goes to the Trash.
        var (s, f, p) = make("Copies", .copy) { put($0, x[0], "edits A"); put($0, x[1], "edits A") }; let c0 = all(f)
        for n in [0, 1, 2, 3] { mark(s, j[n], .pick) }
        put(p, x[0], "edits B"); mark(s, j[0], .none); ok(text(p, x[0]) == "edits B" && !has(p, j[0]), "3: a copied XMP file edited within 2 seconds, same length, stays (\(said(s)))")
        let d1 = when(p, j[1]); var one = read(p, j[1])!; one[one.count - 9] ^= 1; put(p, j[1], one); date(p, j[1], d1); mark(s, j[1], .none)
        ok(read(p, j[1]) == one && !has(p, x[1]), "3: a copy edited by a tool that keeps size and date stays, its unchanged XMP file goes (\(said(s)))")
        let old = read(p, j[2]); photo(5, f, j[2]); mark(s, j[2], .none); ok(read(p, j[2]) == old, "3: the original is another photo by now: the copy, the last one, stays (\(said(s)))")
        binned = []; date(p, j[3], Date()); mark(s, j[3], .none); ok(!has(p, j[3]) && binned.count == 1, "3: a copy that is the same goes to the Trash as before, whatever its date")
        mark(s, j[4], .pick); Engine.bin = noTrash; mark(s, j[4], .none); Engine.bin = bin; ok(has(p, j[4]) && s.problems == 0 && said(s).contains("no Trash"), "3: a picks disk without a Trash: the copy stays and the user is told (\(said(s)))")
        ok(all(f).filter { $0.key != j[2] } == c0.filter { $0.key != j[2] }, "3: and no original changed"); mark(s, j[0], .pick); chmod(f.path + "/" + j[0], 0); mark(s, j[0], .none); chmod(f.path + "/" + j[0], 0o644); ok(said(s).contains("can't read the original") && ls(p).contains { $0.hasPrefix((j[0] as NSString).deletingPathExtension) && $0.hasSuffix(".JPG") }, "3: an original that can't be read: the copy stays (\(said(s)))"); close(s)

        // 4. A sidecar two photos could share.
        for (n, other) in [(j[3], png), (png, j[3])] {
            (s, f, p) = make("Shared \(n)", .move, rejects: true) { photo(3, $0, png); put($0, x[3], "edits") }
            mark(s, n, .pick); ok(!has(f, n) && has(f, other) && text(f, x[3]) == "edits", "4: \(n) moves to the picks, the XMP file it shares with \(other) stays (\(said(s)))")
            mark(s, n, .reject); ok(!has(f, n) && text(f, x[3]) == "edits", "4: the same when \(n) is rejected and moved"); s.putBack(); settle(s); ok(has(f, n) && text(f, x[3]) == "edits" && ls(p).isEmpty, "4: and all is home again"); close(s)
        }
        (s, f, p) = make("Shared later", .move) { put($0, x[3], "edits"); put($0, x[4], "edits") }; photo(3, f, png); mark(s, j[3], .pick); ok(text(f, x[3]) == "edits", "4: also when the second photo appears later")
        mark(s, j[4], .pick); ok(text(p, x[4]) == "edits" && !has(f, x[4]), "4: a sidecar that is the photo's own still moves with it"); close(s)
        (s, f, p) = make("Shared copy", .copy) { photo(3, $0, png); put($0, x[3], "edits") }; mark(s, j[3], .pick); ok(ls(p) == [j[3]] && text(f, x[3]) == "edits" && said(s) == "\(x[3]) was not copied: another photo has the same name.", "4: Copy leaves it at home too, and says so (\(said(s)))"); mark(s, j[3], .none); ok(ls(p).isEmpty && text(f, x[3]) == "edits", "4: and takes the copy back"); close(s)
        // 4, second round: which photos share it is known from the whole folder, not from what is left in it.
        func trio(_ name: String, _ others: [String], _ side: String = x[3], rejects: Bool = true) -> (Store, URL, URL) { make(name, .move, rejects: rejects) { for o in others { photo(3, $0, o) }; put($0, side, "edits") } }
        let stem = (j[3] as NSString).deletingPathExtension
        (s, f, p) = trio("Shared order", [png]); mark(s, png, .pick); mark(s, j[3], .reject); ok(!has(f, png) && !has(f, j[3]) && text(f, x[3]) == "edits", "4: the shared XMP stays when both photos go, one after the other")
        s.saveNow(); close(s); s = Store(home: home); open(s, f); settle(s); mark(s, j[3], .pick); ok(text(f, x[3]) == "edits" && s.problems == 0, "4: also after the folder is opened again"); close(s)
        (s, f, p) = trio("Shared AAE", [stem + ".MOV"], stem + ".AAE"); mark(s, stem + ".MOV", .pick); mark(s, j[3], .pick); ok(text(f, stem + ".AAE") == "edits" && has(p, j[3]) && has(p, stem + ".MOV"), "4: a photo, a video and their AAE"); close(s)
        (s, f, p) = trio("Shared Enter", [stem + ".BMP", stem + ".CR3"]); s.setView(.side); s.finished = false; let kept = s.items.first { $0.name == j[3] }!
        for i in s.items where i.name.hasPrefix(stem) { i.moment = kept.moment }; s.currentID = kept.id; s.keepOnly(); settle(s); ok(text(f, x[3]) == "edits" && has(p, j[3]) && !has(f, stem + ".BMP"), "4: one Enter for the whole moment"); close(s)
        (s, f, p) = trio("Shared AVI", [stem + ".AVI"]); try? fm.moveItem(at: f.appendingPathComponent(stem + ".AVI"), to: root.appendingPathComponent("away.AVI")); mark(s, j[3], .pick); ok(text(f, x[3]) == "edits" && has(p, j[3]), "4: a video this Mac can't play counts too"); close(s)
        (s, f, p) = trio("Shared crash", [png]); mark(s, j[3], .pick); mark(s, png, .pick); give(s, j[3], nil); s.saveNow(); let n0 = s.items.count; close(s)
        s = Store(home: home); s.askRestored = { _ in false }; open(s, f); settle(s); ok(s.items.count == n0 && s.items.first { $0.name == j[3] }?.sent != nil && s.problems == 0 && text(f, x[3]) == "edits", "4: after a crash the photo is found again, the XMP still stays (\(s.items.count) of \(n0))"); close(s)
        (s, f, p) = trio("Shared refused", [png]); chflags(f.appendingPathComponent(j[3]).path, UInt32(UF_IMMUTABLE)); s.toast = nil; mark(s, j[3], .pick); ok(has(f, j[3]) && s.problems == 1 && !(s.toast?.text ?? "").contains("stays where it is"), "4: nothing is said about the XMP when the photo did not move (\(said(s)))")
        ok(why(s).contains("locked"), "5: a locked photo that can't move: the user is told why (\(why(s)))"); chflags(f.appendingPathComponent(j[3]).path, 0); s.resync(again: true); settle(s); ok(has(p, j[3]) && s.problems == 0, "5: unlocked, Try again moves it"); close(s)

        // Links, second round: a link is copied, compared and taken back as a link.
        for rel in [false, true] {
            (s, f, p) = make("Links \(rel)", .copy) { photo(4, $0.appendingPathComponent("real"), "SYM.JPG"); try! fm.createSymbolicLink(atPath: $0.path + "/SYM.JPG", withDestinationPath: rel ? "real/SYM.JPG" : $0.path + "/real/SYM.JPG") }
            func link(_ d: URL) -> String? { try? fm.destinationOfSymbolicLink(atPath: d.path + "/SYM.JPG") }
            let l0 = link(f), i = s.items.first { $0.id == "SYM.JPG" }!; func go(_ m: Mark) { s.setView(.one); s.finished = false; s.currentID = i.id; m == .none ? s.clearMark() : s.decide(m); settle(s) }
            binned = []; go(.pick); ok(link(p) == l0 && l0 != nil && s.problems == 0, "3b: a link\(rel ? " with a short path" : "") is copied (\(why(s)))"); go(.none); ok(link(p) == nil && link(f) == l0 && binned.count == 1 && s.problems == 0, "3b: and its copy goes to the Trash again (\(said(s)))")
            s.changeSending(mode: .move); go(.pick); ok(link(p) == l0 && link(f) == nil, "3b: it moves"); go(.none); ok(link(p) == nil && link(f) == l0 && s.problems == 0, "3b: and comes back (\(why(s)))"); close(s)
        }

        // 5. A locked photo. Never a hidden file left behind.
        func hidden(_ d: URL) -> [String] { ls(d).filter { ($0 as NSString).lastPathComponent.hasPrefix(".") } }
        func flags(_ u: URL) -> UInt32 { var z = stat(); return lstat(u.path, &z) == 0 ? z.st_flags & UInt32(UF_IMMUTABLE) : 9 }
        (s, f, p) = make("Locked", .copy); let lock = f.appendingPathComponent(j[0]); chflags(lock.path, UInt32(UF_IMMUTABLE)); let l0 = all(f)
        mark(s, j[0], .pick); ok(read(p, j[0]) == l0[j[0]] && hidden(p).isEmpty && s.problems == 0 && flags(lock) != 0, "5: a locked photo is copied, the original stays locked (\(why(s)))")
        mark(s, j[0], .none); ok(ls(p).isEmpty && s.problems == 0, "5: and its copy can be taken back (\(why(s)))"); chflags(lock.path, 0)
        chmod(f.appendingPathComponent(j[1]).path, 0); mark(s, j[1], .pick); ok(hidden(p).isEmpty && s.problems == 1 && why(s).contains("read \(j[1])"), "5: a photo that can't be read: the user is told that (\(why(s)))"); chmod(f.appendingPathComponent(j[1]).path, 0o644); mark(s, j[1], .none)
        let acl = Process(); acl.executableURL = URL(fileURLWithPath: "/bin/chmod"); acl.arguments = ["+a", "everyone deny delete", f.appendingPathComponent(j[2]).path]; try! acl.run(); acl.waitUntilExit()
        mark(s, j[2], .pick); ok(has(p, j[2]) && hidden(p).isEmpty && s.problems == 0, "5: the same with a photo that may not be deleted (\(why(s)))"); close(s); let no = Process(); no.executableURL = acl.executableURL; no.arguments = ["-N", f.appendingPathComponent(j[2]).path]; try! no.run(); no.waitUntilExit()
        (s, f, p) = make("Fixed folder", .move) { photo(4, $0.appendingPathComponent("sub"), "SUB.JPG") }; let sub = f.appendingPathComponent("sub"); chmod(sub.path, 0o555)
        mark(s, "SUB.JPG", .pick); ok(has(sub, "SUB.JPG") && why(s).contains("folder sub"), "5: a photo folder that can't change is named, not the picks folder (\(why(s)))"); chmod(sub.path, 0o755); close(s)

        // 6. A step that stops half way, forward and back.
        let raw = (j[0] as NSString).deletingPathExtension + ".CR3"
        for m in [SendMode.move, .copy] {
            (s, f, p) = make("Half \(m.rawValue)", m) { put($0, raw, "raw") }; let h0 = all(f); mark(s, j[0], .pick)
            chflags(p.appendingPathComponent(raw).path, UInt32(UF_IMMUTABLE)); if m == .copy { Engine.bin = { u in if u.lastPathComponent == raw { throw NSError(domain: NSPOSIXErrorDomain, code: Int(EPERM)) }; return try bin(u) } }
            mark(s, j[0], .none); ok(has(p, raw) && s.problems == 1 && why(s).contains(raw) && why(s).contains("locked"), "6: \(m.rawValue): the RAW can't go back: the user is told which file and why (\(why(s)))")
            s.resync(again: true); settle(s); ok(s.problems == 1 && has(p, raw), "6: \(m.rawValue): Try again looks at every file, the RAW still counts")
            if m == .move { ok(s.items.first { $0.name == j[0] }!.url.path == f.path + "/" + j[0], "6: and the photo is shown from where it is") }
            s.saveNow(); close(s); s = Store(home: home); s.askRestored = { _ in false }; var d = false; s.open(f, reconcileOnOpen: false) { d = true }; while !d { spin(0.02) }
            if m == .move { ok(s.problems == 1, "6: also after the folder is opened again (\(why(s)))") }
            chflags(p.appendingPathComponent(raw).path, 0); Engine.bin = bin; s.resync(again: true); settle(s); ok(all(f) == h0 && ls(p).isEmpty && s.problems == 0, "6: \(m.rawValue): once it can, Try again finishes it \(ls(p)) \(why(s))"); close(s)
        }
        // Another app takes the name of a locked RAW while its JPG is copied.
        (s, f, p) = make("Taken", .copy) { put($0, raw, "raw") }; chflags(f.appendingPathComponent(raw).path, UInt32(UF_IMMUTABLE)); Engine.halfway = { put(p, raw, "their own") }; mark(s, j[0], .pick); Engine.halfway = nil
        ok(ls(p) == [raw] && text(p, raw) == "their own" && s.problems == 1 && why(s).contains("already"), "5: a copy that fails at the last moment leaves no hidden file and overwrites nothing \(ls(p)) (\(why(s)))"); chflags(f.appendingPathComponent(raw).path, 0); close(s)
        // The RAW is locked at home, and the way back of the JPG is closed while it goes.
        (s, f, p) = make("Roll back", .move) { photo(4, $0.appendingPathComponent("sub"), "RB.JPG"); put($0.appendingPathComponent("sub"), "RB.CR3", "raw") }; let rb = f.appendingPathComponent("sub"), r0 = all(f)
        chflags(rb.appendingPathComponent("RB.CR3").path, UInt32(UF_IMMUTABLE))
        Engine.halfway = { if has(p, "RB.JPG") { put(rb, "RB.JPG", "another photo") } }
        mark(s, "RB.JPG", .pick); Engine.halfway = nil; ok(has(p, "RB.JPG") && s.problems == 1 && why(s).contains("RB.CR3") && why(s).contains("RB.JPG"), "6: a roll-back that fails is said, with the reason of both (\(why(s)))")
        ok(s.items.first { $0.name == "RB.JPG" }?.sent?.files.map(\.to) == [p.path + "/RB.JPG"], "6: and Sift still knows where the photo is")
        chflags(rb.appendingPathComponent("RB.CR3").path, 0); s.resync(again: true); settle(s); ok(s.problems == 0 && has(p, "RB.JPG") && has(p, "RB.CR3") && text(rb, "RB.JPG") == "another photo", "6: Try again finishes the move and never overwrites (\(why(s)))")
        s.putBack(); settle(s); ok(s.problems == 1 && text(rb, "RB.JPG") == "another photo" && has(p, "RB.JPG"), "6: nor does the way home (\(why(s)))"); try? fm.removeItem(at: rb.appendingPathComponent("RB.JPG")); s.resync(again: true); settle(s); ok(all(f) == r0, "6: and all goes home"); close(s)
        // The Mac stopped between a JPG and its RAW.
        (s, f, p) = make("Half crash", .move) { put($0, raw, "raw") }; let k0 = all(f), count = s.items.count; mark(s, j[0], .pick); give(s, j[0], nil); s.saveNow(); close(s); try! fm.moveItem(at: p.appendingPathComponent(raw), to: f.appendingPathComponent(raw))
        s = Store(home: home); s.askRestored = { _ in false }; open(s, f); settle(s); ok(s.items.count == count && s.problems == 1 && why(s).contains(raw), "6: a crash between a JPG and its RAW is seen and counted (\(s.items.count) of \(count), \(why(s)))")
        s.resync(again: true); settle(s); ok(s.problems == 0 && has(p, raw) && has(p, j[0]), "6: Try again finishes it"); s.putBack(); settle(s); ok(all(f) == k0 && ls(p).isEmpty, "6: and all goes home"); close(s)
        // the user threw a moved pick away themselves: Try again lets go of it.
        (s, f, p) = make("Gone", .move); mark(s, j[0], .pick); try! fm.removeItem(at: p.appendingPathComponent(j[0])); mark(s, j[0], .none); ok(s.problems == 1, "6: a moved photo that is nowhere is a problem (\(why(s)))"); s.resync(again: true); settle(s); ok(s.problems == 0, "6: and Try again does not get stuck on it"); close(s)

        // 7. The same photo in other capitals is not another photo. Two photos that differ only in capitals are, on a disk that tells them apart.
        func again(_ s: Store, _ f: URL, restored: Bool = false) -> Store { s.saveNow(); close(s); let t = Store(home: home); t.askRestored = { _ in restored }; open(t, f); settle(t); return t }
        func rename(_ f: URL, _ a: String, _ b: String) { precondition(Darwin.rename(f.path + "/" + a, f.path + "/" + b) == 0) }
        let base = (j[0] as NSString).deletingPathExtension, low = base.lowercased(), cased = ProcessInfo.processInfo.environment["SIFT_CASED"].map { URL(fileURLWithPath: $0) }
        func plain(_ d: URL) -> [String] { ls(d).map { $0.lowercased() }.sorted() }
        for (what, renames) in [("the ending", [(j[0], base + ".jpg")]), ("the name", [(j[0], low + ".jpg"), (x[0], low + ".xmp"), (raw, low + ".cr3")]), ("the RAW", [(raw, base + ".cr3")]), ("the XMP", [(x[0], base + ".XMP")])] {
            for later in [false, true] {
                (s, f, p) = make("Capitals \(what) \(later)", .move) { put($0, x[0], "edits"); put($0, raw, "raw") }; s.setView(.one); s.finished = false; s.currentID = s.items.first { $0.name == j[0] }!.id; s.rate(3)
                if later { s.saveNow(); close(s) }; for (a, b) in renames { rename(f, a, b) }; if later { s = Store(home: home); open(s, f); settle(s) }
                s.toast = nil; mark(s, s.items.first { $0.name.lowercased() == j[0].lowercased() }!.name, .pick)
                ok(plain(p) == [low + ".cr3", low + ".jpg", low + ".xmp"] && s.problems == 0 && !said(s).contains("stays"), "7: other capitals in \(what), \(later ? "between two sessions" : "while Sift is open"): the XMP goes with its photo \(ls(p)) (\(said(s)))")
                s = again(s, f); ok(s.problems == 0 && s.deliveredCount == 1 && s.items.count == j.count, "7: and after reopening nothing is wrong (\(s.items.count) items, \(why(s)))")
                s.putBack(); settle(s); ok(ls(p).isEmpty && plain(f).contains(low + ".xmp") && s.problems == 0, "7: and all goes home"); close(s)
            }
        }
        if let cased {
            (s, f, p) = make("Two by capitals", .move, on: cased) { photo(1, $0, base + ".jpg"); put($0, x[0], "edits") }; s.changeSending(dest: cased.appendingPathComponent("two picks"), mode: .move); mark(s, base + ".jpg", .pick); mark(s, j[0], .pick)
            ok(text(f, x[0]) == "edits" && !has(f, j[0]) && !has(f, base + ".jpg"), "7: two photos that differ only in capitals share the XMP, it stays (\(said(s)))"); close(s)
            (s, f, p) = make("Renamed there", .move, on: cased) { put($0, x[0], "edits") }; let q = cased.appendingPathComponent("renamed picks"); s.changeSending(dest: q, mode: .move); s.setView(.one); s.finished = false; s.currentID = s.items.first { $0.name == j[0] }!.id; s.rate(3); s.saveNow(); close(s)
            rename(f, j[0], base + ".jpg"); s = Store(home: home); open(s, f); settle(s); mark(s, base + ".jpg", .pick); ok(ls(q) == [base + ".jpg", x[0]], "7: on such a disk the old name of the same photo does not count either \(ls(q)) (\(said(s)))"); close(s)
        }

        // 8. Delivered means every file of the photo is there: in the count, on Done, after reopening, and for Try again.
        func cmdR(_ s: Store) -> Bool { let used = s.key("r", code: 15, cmd: true, shift: false, alt: false); settle(s); return used }
        func short(_ s: Store, _ what: String, _ file: String = raw) { ok(s.problems == 1 && s.deliveredCount == 0 && why(s).contains(file), "8: \(what): one problem, not delivered, the file is named (\(s.problems), \(s.deliveredCount), \(why(s)))") }
        func whole(_ s: Store, _ p: URL, _ want: [String], _ what: String) { ok(cmdR(s) && ls(p) == want && s.problems == 0 && s.deliveredCount == 1, "8: \(what): ⌘R sends the missing file \(ls(p)) (\(s.problems), \(s.deliveredCount), \(why(s)))"); ok(!cmdR(s), "8: and then ⌘R has nothing left to do") }
        let both = [raw, j[0]]
        // The way back of the JPG was closed while its RAW could not be read.
        (s, f, p) = make("Copy half", .copy) { put($0, raw, "raw") }; var e0 = all(f); chmod(f.path + "/" + raw, 0); Engine.bin = { _ in throw NSError(domain: NSPOSIXErrorDomain, code: Int(EPERM)) }
        mark(s, j[0], .pick); Engine.bin = bin; chmod(f.path + "/" + raw, 0o644); ok(ls(p) == [j[0]] && s.problems == 1 && s.deliveredCount == 0, "8: a copy that stopped half way counts as a problem (\(why(s)))")
        s = again(s, f); short(s, "a half copy, after reopening"); whole(s, p, both, "a half copy"); s.putBack(); settle(s); ok(ls(p).isEmpty && all(f) == e0, "8: and all goes back"); close(s)
        for m in [SendMode.copy, .move] {
            // Only the RAW or the XMP is gone from the picks: deleted there, or dragged home.
            for file in [raw, x[0]] {
                (s, f, p) = make("Lost \(m.rawValue) \(file)", m) { put($0, raw, "raw"); put($0, x[0], "edits") }; e0 = all(f); let n = s.items.count, three = [raw, j[0], x[0]]; mark(s, j[0], .pick); ok(s.deliveredCount == 1, "8: \(m.rawValue): delivered")
                if m == .copy { try! fm.removeItem(at: p.appendingPathComponent(file)) } else { try! fm.moveItem(at: p.appendingPathComponent(file), to: f.appendingPathComponent(file)) }
                ok(s.deliveredCount == 0, "8: \(m.rawValue): \(file) gone from the picks while Sift is open: not delivered any more")
                s = again(s, f); ok(s.items.count == n, "8: \(m.rawValue): still \(n) photos in the list (\(s.items.count))"); short(s, "\(m.rawValue), \(file) gone, after reopening", file); whole(s, p, three, "\(m.rawValue), \(file) gone")
                s = again(s, f); ok(s.problems == 0 && s.deliveredCount == 1, "8: and that is written down"); s.putBack(); settle(s); ok(ls(p).isEmpty && all(f) == e0 && s.problems == 0, "8: and all goes back (\(why(s)))"); close(s)
            }
        }
        // The same without reopening.
        for m in [SendMode.copy, .move] {
            (s, f, p) = make("Lost open \(m.rawValue)", m) { put($0, raw, "raw") }; mark(s, j[0], .pick); if m == .copy { try! fm.removeItem(at: p.appendingPathComponent(raw)) } else { try! fm.moveItem(at: p.appendingPathComponent(raw), to: f.appendingPathComponent(raw)) }
            whole(s, p, both, "\(m.rawValue), RAW gone while Sift is open"); close(s)
        }
        // Their edited JPG in the picks is not doubled and not touched when the RAW is sent again, also under a " 2" name.
        (s, f, p) = make("Edited pair", .copy) { put($0, raw, "raw") }; put(p, j[0], "someone else"); mark(s, j[0], .pick); let two = base + " 2.JPG", tworaw = base + " 2.CR3"; put(p, two, "their edit"); try! fm.removeItem(at: p.appendingPathComponent(tworaw)); s = again(s, f)
        short(s, "the RAW of an edited pick gone"); whole(s, p, [tworaw, two, j[0]], "an edited pick"); ok(text(p, two) == "their edit" && text(p, j[0]) == "someone else" && text(p, tworaw) == "raw", "8: their edit is untouched, the RAW has the matching name"); close(s)
        // The RAW never went, and another file has its name by now.
        (s, f, p) = make("Name gone", .copy) { put($0, raw, "raw") }; mark(s, j[0], .pick); s.items.first { $0.name == j[0] }!.sent!.files.removeAll { $0.from.hasSuffix(raw) }; put(p, raw, "strange"); s = again(s, f); _ = cmdR(s)
        ok(text(p, raw) == "strange" && has(p, j[0]) && s.problems == 1 && s.deliveredCount == 0 && why(s).contains("already"), "8: a file with the RAW's name is not overwritten (\(why(s)))"); close(s)
        // Moved, and the user threw the RAW away in the picks: the user is told once, Try again lets go of it.
        (s, f, p) = make("RAW thrown away", .move) { put($0, raw, "raw") }; mark(s, j[0], .pick); try! fm.removeItem(at: p.appendingPathComponent(raw)); s = again(s, f); short(s, "a moved RAW that is nowhere"); s.toast = nil; ok(cmdR(s) && ls(p) == [j[0]] && !has(f, j[0]) && s.problems == 0 && s.deliveredCount == 1 && said(s).contains(raw), "8: Try again lets go of it and says so (\(said(s)))")
        s = again(s, f); ok(s.problems == 0 && s.deliveredCount == 1, "8: and does not ask again"); s.putBack(); settle(s); ok(has(f, j[0]) && s.problems == 0, "8: and the photo goes home (\(why(s)))"); close(s)
        // Rejects are moved too.
        (s, f, p) = make("Reject half", .move, rejects: true) { put($0, raw, "raw") }; mark(s, j[0], .reject); let rj = URL(fileURLWithPath: f.path + " rejected"); ok(ls(rj) == both, "8: a reject moves with its RAW"); try! fm.moveItem(at: rj.appendingPathComponent(raw), to: f.appendingPathComponent(raw)); s = again(s, f)
        ok(s.problems == 1 && why(s).contains(raw), "8: a reject without its RAW counts too (\(why(s)))"); ok(cmdR(s) && ls(rj) == both && s.problems == 0, "8: and ⌘R finishes it"); close(s)
        // Lightroom writes an XMP next to the original after the copy was made: that is not a delivery gone wrong. One that was there before is.
        (s, f, p) = make("New XMP", .copy); mark(s, j[0], .pick); spin(1.1); put(f, x[0], "new"); s = again(s, f); ok(s.problems == 0 && s.deliveredCount == 1, "8: an XMP file made after the copy is no problem (\(why(s)))"); s = again(s, f); ok(s.problems == 0 && s.deliveredCount == 1, "8: also the next time (\(why(s)))"); close(s)
        (s, f, p) = make("Old XMP", .copy) { put($0, x[0], "edits") }; spin(1.1); mark(s, j[0], .pick); let it = s.items.first { $0.name == j[0] }!; it.sent!.files.removeAll { $0.from.hasSuffix(".xmp") }; try! fm.removeItem(at: p.appendingPathComponent(x[0])); s = again(s, f); short(s, "an XMP that never went", x[0]); whole(s, p, [j[0], x[0]], "an XMP that never went"); close(s)
        // Opened from Finder nothing is sent by itself, but the count is true. And a copy that could not be taken back is still told.
        (s, f, p) = make("From Finder", .copy) { put($0, raw, "raw") }; mark(s, j[0], .pick); Engine.bin = { u in if u.lastPathComponent == raw { throw NSError(domain: NSPOSIXErrorDomain, code: Int(EPERM)) }; return try bin(u) }; mark(s, j[0], .none); Engine.bin = bin; s.saveNow(); close(s)
        s = Store(home: home); var up = false; s.open(f, reconcileOnOpen: false) { up = true }; while !up { spin(0.02) }; ok(s.problems == 1 && why(s).contains(raw) && has(p, raw), "8: a copy that is still there after unpicking is told, also when opened from Finder (\(why(s)))"); ok(cmdR(s) && ls(p).isEmpty && s.problems == 0, "8: and ⌘R takes it back"); close(s)
        // Two files that went their own way: the words fit.
        (s, f, p) = make("Two gone", .move) { put($0, raw, "raw"); put($0, x[0], "e") }; mark(s, j[0], .pick); for n in [raw, x[0]] { try! fm.removeItem(at: p.appendingPathComponent(n)) }; s = again(s, f); s.toast = nil; _ = cmdR(s); ok(said(s).contains("no longer where Sift put it") && !said(s).contains("stayed") && said(s).contains("1 more file"), "8: two files that are nowhere (\(said(s)))"); close(s)
        if let disk { let l = root.appendingPathComponent("disk link"); try! fm.createSymbolicLink(at: l, withDestinationURL: disk); ok(Problem.full.text(destination: l, count: 1).contains(Store.volumeName(disk)) && Store.volumeName(l) == Store.volumeName(disk) && Store.volumeName(l) != Store.volumeName(root), "8: a full disk behind a folder link has its own name (\(Problem.full.text(destination: l, count: 1)))") }
    }
}
