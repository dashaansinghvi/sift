import Combine
import Foundation

/// "All done." is a promise: nothing left, every photo where it should be, no file on its way, no problem. And what is saved while files move.
extension SelfTest {
    /// Worked out here from the photos and the disk alone, not from what the finish screen reads.
    static func reallyDone(_ s: Store) -> Bool {
        s.pending == 0 && !s.trashRunning && s.items.allSatisfy { i in
            if i.problem != nil || i.mark == .none { return i.problem == nil && i.mark != .none }
            guard let w = s.want(i) else { return i.sent == nil }
            guard let d = i.sent, d.mode == w.mode, d.folder == w.folder else { return false }
            return d.files.allSatisfy { Disk.there($0.to) } && Family.media(i.files).allSatisfy { u in d.files.contains { $0.from == u.path } }
        }
    }
    static func honest(_ s: Store) -> Bool { s.finishTitle != "All done." || reallyDone(s) }

    static func finishTests(_ root: URL, _ real: URL, _ names: [String], _ home: URL) {
        let fm = FileManager.default, j = Array(names.prefix(4)), raw = j.map { ($0 as NSString).deletingPathExtension + ".CR3" }, bin = Engine.bin
        func put(_ f: URL, _ n: String, _ t: String) { try! Data(t.utf8).write(to: f.appendingPathComponent(n)) }
        func ready(_ s: Store) { s.askTrash = { _ in true }; s.askRestored = { _ in false } }
        func make(_ name: String, _ mode: SendMode = .copy, rejects: Bool = false) -> (Store, URL, URL, URL) {
            let (s, f) = folder(root, real, j, home, name, mode, rejects: rejects) { put($0, raw[0], "raw one"); put($0, raw[1], "raw two") }; ready(s)
            return (s, f, URL(fileURLWithPath: f.path + " picks"), URL(fileURLWithPath: f.path + " rejected"))
        }
        func press(_ s: Store, _ n: String, _ k: String) { s.setView(.one); s.finished = false; s.currentID = s.items.first { $0.name == n }!.id; key(s, k) }
        func all(_ s: Store, _ keys: [String]) { for (n, k) in zip(j, keys) { press(s, n, k) }; settle(s); s.finished = true }
        /// Every title from now until all is quiet, each checked against the disk.
        func watch(_ s: Store, _ what: String, _ has: String, end: String, _ go: () -> Void) {
            var seen: [String] = [], wrong: [String] = [], told = 0
            func note() { let t = s.finishTitle; if seen.last != t { seen.append(t) }; if !honest(s) { wrong.append(t) } }
            let c = s.objectWillChange.sink { told += 1 }
            go(); note(); while s.pending > 0 || s.trashRunning { spin(0.01); note() }
            let before = told; spin(0.05); note(); c.cancel()
            ok(wrong.isEmpty && seen.contains { $0.contains(has) }, "finish, \(what): the title says so while it runs \(seen)")
            ok(seen.last == end && before > 0, "finish, \(what): and \(end) when it is over, by itself (\(s.finishTitle))")
        }
        func slowBin(_ d: Double) { Engine.bin = { u in Thread.sleep(forTimeInterval: d); return try bin(u) } }

        // The four of the check.
        var (s, f, p, r) = make("RAW gone"); all(s, ["p", "x", "x", "x"]); ok(s.finishTitle == "All done." && reallyDone(s), "finish: all decided and copied is All done (\(s.finishTitle))")
        try! fm.removeItem(at: p.appendingPathComponent(raw[0]))
        ok(s.finishTitle == "1 pick not copied yet.", "finish: the RAW of a pick is gone from the picks folder (\(s.finishTitle))"); _ = s.key("r", code: 15, cmd: true, shift: false, alt: false); settle(s)
        ok(s.finishTitle == "All done." && ls(p) == [raw[0], j[0]].sorted(), "finish: ⌘R copies it again and it is All done (\(s.finishTitle))"); close(s)

        for (mode, word) in [(SendMode.copy, "copied"), (.move, "moved")] {
            (s, f, p, r) = make("From Finder \(word)", mode); s.testTransferDelay = 0; all(s, ["p", "p", "x", "x"]); s.saveNow(); close(s)
            for n in ls(p) { if mode == .move { try! fm.moveItem(at: p.appendingPathComponent(n), to: f.appendingPathComponent(n)) } else { try! fm.removeItem(at: p.appendingPathComponent(n)) } }
            // the user chose, and Sift was stopped before the files went: the session knows the marks only.
            let u = try! fm.contentsOfDirectory(at: home.appendingPathComponent("sessions"), includingPropertiesForKeys: nil).first { (try? JSONDecoder().decode(SessionFile.self, from: Data(contentsOf: $0)))?.source == f.path }!
            var o = try! JSONDecoder().decode(SessionFile.self, from: Data(contentsOf: u)); for k in o.records.keys { o.records[k]!.sent = nil }
            try! JSONEncoder().encode(o).write(to: u)
            s = Store(home: home); ready(s); var d = false; s.open(f, reconcileOnOpen: false) { d = true }; while !d { spin(0.02) }; settle(s); s.finished = true
            ok(s.counts[.left] == 0 && s.finishTitle == "2 picks not \(word) yet.", "finish: opened from Finder, two picks not \(word) (\(s.finishTitle))")
            _ = s.key("r", code: 15, cmd: true, shift: false, alt: false); settle(s); ok(s.finishTitle == "All done." && ls(p).count == 4, "finish: ⌘R sends them (\(s.finishTitle), \(ls(p).count) files)"); close(s)
        }
        (s, f, p, r) = make("Dropped move", .move, rejects: true); s.testTransferDelay = 0.08
        watch(s, "dropped photos move", "dropped photo", end: "All done.") { for n in j { press(s, n, "x") }; s.finished = true }
        try! fm.moveItem(at: r.appendingPathComponent(raw[0]), to: f.appendingPathComponent(raw[0])); ok(s.finishTitle == "1 dropped photo not moved yet.", "finish: the RAW of a dropped photo is not with it (\(s.finishTitle))"); _ = s.key("r", code: 15, cmd: true, shift: false, alt: false); settle(s); ok(s.finishTitle == "All done.", "finish: ⌘R moves it too (\(s.finishTitle))")
        s.putBack(); close(s)

        (s, f, p, r) = make("Trash runs"); all(s, ["p", "x", "x", "x"]); slowBin(0.05)
        watch(s, "the Trash", "to the Trash", end: "All done.") { key(s, "t") }
        watch(s, "undo of the Trash", "back", end: "All done.") { key(s, "z", cmd: true); s.finished = true }; Engine.bin = bin
        // The question itself: nothing has moved yet, and after Cancel it is as it was.
        var during = ""; s.askTrash = { _ in during = s.finishTitle; return false }
        watch(s, "Cancel", "3 dropped photos", end: "All done.") { key(s, "t") }; ok(during != "All done." && !during.contains("oving"), "finish: while the question is up nothing is claimed (\(during))"); close(s)

        // The other states.
        (s, f, p, r) = make("States"); ok(s.finishTitle == "End of the list.", "finish: photos left (\(s.finishTitle))"); s.testTransferDelay = 0.08
        watch(s, "picks being copied", "Copying ", end: "All done.") { for n in j { press(s, n, "p") }; s.finished = true }
        watch(s, "a pick taken back", "back", end: "End of the list.") { press(s, j[1], "u"); s.finished = true }
        press(s, j[1], "p"); settle(s)
        watch(s, "a pick dropped", "back", end: "All done.") { press(s, j[1], "x"); s.finished = true }
        watch(s, "from Copy to Move", "Moving ", end: "All done.") { s.changeSending(mode: .move) }
        watch(s, "dropped photos too", "dropped photo", end: "All done.") { s.changeSending(moveRejects: true); s.finished = true }
        s.testTransferDelay = 0; chmod(p.path, 0o555); press(s, j[0], "u"); settle(s); s.finished = true; chmod(p.path, 0o755); ok(s.finishTitle.contains("not put back.") && s.problems == 1, "finish: a problem (\(s.finishTitle))"); s.resync(again: true); settle(s); close(s)

        // A long batch does not hold back what is saved. Whatever is moved is in the saved session about a second later.
        (s, f, p, r) = make("Long", .move); let photos = 45
        for n in 0..<photos { try! fm.copyItem(at: real.appendingPathComponent(names[0]), to: f.appendingPathComponent("L\(n).JPG")); put(f, "L\(n).CR3", "raw \(n)") }
        s.saveNow(); close(s); s = Store(home: home); ready(s); open(s, f); settle(s)
        func saved() -> Int { try! fm.contentsOfDirectory(at: home.appendingPathComponent("sessions"), includingPropertiesForKeys: nil).compactMap { try? JSONDecoder().decode(SessionFile.self, from: Data(contentsOf: $0)) }.first { $0.source == f.path }?.records.values.filter { $0.sent?.mode == .move }.count ?? 0 }
        s.testTransferDelay = 0.06; var behind = 0, looks = 0, trail: [(Double, Int)] = []; let t0 = Date()
        for i in s.items { i.mark = .pick; s.sync(i) }; s.recompute()
        while s.pending > 0 { spin(0.1); let now = Date().timeIntervalSince(t0), out = s.items.filter { $0.sent != nil }.count; trail.append((now, out)); let due = trail.last { $0.0 < now - 1.2 }?.1 ?? 0; looks += 1; behind = max(behind, due - saved()) }
        ok(looks > 10 && behind <= 0, "save: during a batch of \(photos) every photo moved is in the saved session about a second later (\(behind) behind, \(looks) looks)"); s.testTransferDelay = 0; close(s)
        // The Trash: written down before the first file goes.
        func session() -> SessionFile? { try! fm.contentsOfDirectory(at: home.appendingPathComponent("sessions"), includingPropertiesForKeys: nil).compactMap { try? JSONDecoder().decode(SessionFile.self, from: Data(contentsOf: $0)) }.first { $0.source == f.path } }
        (s, f, p, r) = make("Trash saved"); all(s, ["x", "x", "x", "p"]); slowBin(0.2); key(s, "t"); while s.pending == 0 { spin(0.01) }; let early = session()?.records.values.filter { $0.trashed == true }.count ?? 0; wait(s); Engine.bin = bin; ok(early == 3, "save: what goes to the Trash is written down before it goes (\(early))"); close(s)
        // Copy to Move, stopped dead: what the session said before the first file moved is that it is Move now.
        (s, f, p, r) = make("Switch"); all(s, ["p", "p", "p", "p"]); s.testTransferDelay = 0.2; s.changeSending(mode: .move); spin(0.1)
        let now = session(); ok(now?.mode == .move, "save: Move is written down before the first file moves (\(now.map { "\($0.mode)" } ?? "nothing saved"))"); settle(s)
        // The same stop, a moment before the next save: moved on the disk, still a copy in the session.
        s.saveNow(); close(s); let u = try! fm.contentsOfDirectory(at: home.appendingPathComponent("sessions"), includingPropertiesForKeys: nil).first { (try? JSONDecoder().decode(SessionFile.self, from: Data(contentsOf: $0)))?.source == f.path }!
        var o = try! JSONDecoder().decode(SessionFile.self, from: Data(contentsOf: u)); for k in o.records.keys { o.records[k]!.sent!.mode = .copy; o.records[k]!.sent!.time = 1 }; try! JSONEncoder().encode(o).write(to: u)
        s = Store(home: home); ready(s); open(s, f); settle(s); ok(s.items.count == 4 && s.problems == 0 && s.deliveredCount == 4, "save: moved but not yet written down: found again (\(s.items.count) photos, \(s.problems) problems)"); s.putBack(); settle(s); ok(ls(f).count == 6 && ls(p).isEmpty, "save: and all of it goes home \(ls(f))"); close(s)
    }
}
