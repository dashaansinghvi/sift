import AppKit
import SwiftUI

/// `Sift --selftest <empty folder> <folder of JPGs> [mounted test card folder] [folder on another test disk]`
enum SelfTest {
    static let on = Bundle.main.bundleIdentifier?.hasPrefix("local.sift.test") == true
    /// What a test build put in its own bin: a folder in the temporary one.
    static var binned: [URL] = []
    static func bin(_ u: URL) throws {
        let to = FileManager.default.temporaryDirectory.appendingPathComponent("sift-test-bin/\(UUID().uuidString)/\(u.lastPathComponent)")
        try FileManager.default.createDirectory(at: to.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.moveItem(at: u, to: to); binned.append(to)
    }
    /// A test build never puts a question, a panel or another app on the screen.
    static func quiet(_ what: String) -> Bool { if on { print("not shown in a test: \(what)") }; return on }
    static var bad = 0
    static func ok(_ c: Bool, _ t: String) { print((c ? "ok    " : "FAIL  ") + t); if !c { bad += 1 } }
    static func spin(_ s: Double) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }
    static func settle(_ s: Store) { repeat { spin(0.05) } while s.pending > 0 }
    static func ls(_ u: URL) -> [String] { ((try? FileManager.default.subpathsOfDirectory(atPath: u.path)) ?? []).filter { !$0.hasSuffix(".DS_Store") }.sorted() }
    static func open(_ s: Store, _ u: URL) { var d = false; s.open(u) { d = true }; while !d { spin(0.02) } }
    static func press(_ s: Store, _ code: UInt16, shift: Bool = false) { _ = s.key(shift ? AppDelegate.digit(code) : "", code: code, cmd: false, shift: shift, alt: false) }
    static func key(_ s: Store, _ char: String, ctrl: Bool = false, cmd: Bool = false, shift: Bool = false) {
        _ = s.key(char, code: 999, cmd: cmd, shift: shift, alt: false, ctrl: ctrl)
    }

    static func run() {
        // A failing test ends quietly instead of showing "Sift quit unexpectedly".
        for s in [SIGTRAP, SIGILL, SIGABRT, SIGSEGV, SIGBUS] { signal(s) { _ in _exit(99) } }
        setvbuf(stdout, nil, _IOLBF, 0)
        let a = CommandLine.arguments, fm = FileManager.default
        let root = URL(fileURLWithPath: a[a.firstIndex(of: "--selftest")! + 1]).standardizedFileURL
        let real = URL(fileURLWithPath: a[a.firstIndex(of: "--selftest")! + 2])
        guard ls(root).isEmpty else { print("test folder must be empty"); exit(2) }
        let src = root.appendingPathComponent("Trip"), home = root.appendingPathComponent("home")
        try! fm.createDirectory(at: src, withIntermediateDirectories: true)
        let names = try! fm.contentsOfDirectory(atPath: real.path).filter { $0.hasSuffix(".JPG") }.sorted().prefix(24)
        for n in names { try! fm.copyItem(at: real.appendingPathComponent(n), to: src.appendingPathComponent(n)) }
        try! Data("raw".utf8).write(to: src.appendingPathComponent((names.first! as NSString).deletingPathExtension + ".CR3"))
        let before = ls(src)
        let d = URL(fileURLWithPath: root.path + "/Trip picks")
        guard on else { print("build with: ./build.sh test"); exit(2) }
        for k in ["mode", "splitBy", "moveRejects", "startedOnce", "view", "advanceAfterRating"] { UserDefaults.standard.removeObject(forKey: k) }; UserDefaults.standard.set(true, forKey: "firstRunGuideDone")

        var s = Store(home: home); var asked = 0; s.askRestored = { asked = $0; return true }
        open(s, src)
        ok(s.stage == .setup, "new folder asks where picks go")
        ok(s.items.count == 24, "RAW + JPG counted as one photo (\(s.items.count))")
        ok(s.mode == .copy, "copy is the default"); ok(s.dest.path == d.path, "default folder name")
        press(s, 36); ok(s.stage == .cull && s.view == .side, "Enter starts, whole moment on screen"); s.setView(.one)
        let first = s.current!
        press(s, 126); settle(s)
        ok(first.mark == .pick && s.current!.id != first.id, "up picks and moves on")
        ok(ls(d).count == 2, "pick copied with its RAW: \(ls(d))"); ok(ls(src) == before, "originals untouched by copy")
        press(s, 125); settle(s); ok(ls(d).count == 2 && s.counts[.rejected] == 1, "reject copies nothing")
        s.undo(); s.undo(); settle(s)
        ok(ls(d).isEmpty && s.current!.id == first.id && first.mark == .none, "undo twice: folder empty, back at the first photo")

        // moments
        let m = s.items.first { $0.momentCount > 1 }!
        s.finished = false; s.currentID = m.id; press(s, 36); settle(s)
        let mates = s.items.filter { $0.moment == m.moment }
        ok(mates.filter { $0.mark == .pick }.map(\.id) == [m.id] && mates.filter { $0.mark == .reject }.count == m.momentCount - 1, "Enter keeps one of \(m.momentCount)")
        ok(s.finished || s.current!.moment != m.moment, "and lands on the next moment")
        s.undo(); settle(s); ok(mates.allSatisfy { $0.mark == .none }, "one undo restores the whole moment")

        // move mode, switching, splitting
        s.finished = false; s.currentID = first.id; press(s, 126); settle(s)
        s.changeSending(mode: .move); settle(s)
        ok(ls(src).count == before.count - 2 && ls(d).count == 2, "switch to Move re-files earlier picks")
        s.rate(4); s.finished = false; s.currentID = first.id; s.rate(4); s.changeSending(split: .stars); settle(s)
        ok(ls(d).contains("4 stars/\(first.name)"), "sorted by stars: \(ls(d))")
        s.finished = false; s.currentID = first.id; s.rate(2); settle(s); ok(ls(d).contains("2 stars/\(first.name)") && !ls(d).contains("4 stars"), "changing stars moves the file and clears the empty folder")
        s.finished = false; s.currentID = first.id; s.addAlbum("Food/Drinks"); s.changeSending(split: .album); settle(s)
        ok(ls(d).contains("Food-Drinks/\(first.name)"), "album folder")
        s.changeSending(split: .day); settle(s); ok(ls(d).contains(first.name), "one day shoot: no pointless day folder")
        s.changeSending(split: SplitBy.none); settle(s)

        // reopen
        s.saveNow(); let cur = s.currentID; s = Store(home: home); open(s, src); settle(s)
        ok(s.stage == .cull && s.items.count == 24 && s.currentID == cur, "reopen: moved photo still listed, same place")
        ok(s.items.first { $0.id == first.id }!.mark == .pick && s.items.first { $0.id == first.id }!.stars == 2, "marks and stars remembered")

        // rejects folder and full rollback
        s.currentID = s.items.first { $0.mark == .none }!.id; press(s, 125); settle(s)
        s.changeSending(moveRejects: true); settle(s)
        ok(ls(URL(fileURLWithPath: root.path + "/Trip rejected")).count == 1, "rejected moved aside when asked")
        s.changeSending(moveRejects: false); settle(s)
        for i in s.items where i.mark != .none { s.finished = false; s.currentID = i.id; s.clearMark() }; settle(s)
        ok(ls(src) == before, "clearing every mark puts all files back, byte names equal")

        // name clashes and safety
        s.changeSending(mode: .copy); try! fm.createDirectory(at: d, withIntermediateDirectories: true)
        let x = s.items.first { $0.files.count == 1 }!
        let mine = d.appendingPathComponent(x.name); try! Data("someone else's".utf8).write(to: mine)
        s.finished = false; s.currentID = x.id; s.decide(.pick); settle(s)
        ok(try! String(contentsOf: mine, encoding: .utf8) == "someone else's" && ls(d).count == 2, "never overwrites: \(ls(d))")
        s.finished = false; s.currentID = x.id; s.clearMark(); settle(s); ok(ls(d) == [x.name], "unpick removes only our copy")
        try! fm.removeItem(at: mine); try! fm.copyItem(at: x.files[0], to: mine)
        s.finished = false; s.currentID = x.id; s.decide(.pick); settle(s); ok(ls(d).count == 1, "same file already there is not doubled")
        s.finished = false; s.currentID = x.id; s.clearMark(); settle(s); ok(ls(d).count == 1, "and is left alone, it was not ours")
        try! fm.removeItem(at: mine)
        s.finished = false; s.currentID = x.id; s.decide(.pick); settle(s)
        let h = try! FileHandle(forWritingTo: mine); h.seekToEndOfFile(); h.write(Data("edit".utf8)); try! h.close()
        s.finished = false; s.currentID = x.id; s.clearMark(); settle(s); ok(fm.fileExists(atPath: mine.path), "a copy the user edited is never removed")
        s.finished = false; s.currentID = x.id; s.decide(.pick); settle(s); try! fm.removeItem(at: x.files[0]); s.finished = false; s.currentID = x.id; s.clearMark(); settle(s)
        ok(x.problem != nil && s.problems == 1, "original gone: copy kept and the user is told (\(x.problem ?? ""))")

        // no permission
        let locked = root.appendingPathComponent("locked"); try! fm.createDirectory(at: locked, withIntermediateDirectories: true); chmod(locked.path, 0o555)
        let y = s.items.first { $0.mark == .none && $0.files.count == 1 && $0.id != x.id }!
        s.dest = locked; s.finished = false; s.currentID = y.id; s.decide(.pick); settle(s)
        ok(y.problem != nil && y.mark == .pick, "can't write: mark kept, shown as not sent")
        ok(s.bannerProblem != nil && s.hasBanner, "can't write: a banner is up")
        s.dismissedProblem = s.problem
        ok(s.bannerProblem == nil && !s.hasBanner && s.problem != nil && s.problems > 0,
           "Dismiss takes the banner down everywhere, and the photo still counts as not sent")
        chmod(locked.path, 0o755); s.resync(); settle(s); ok(y.problem == nil && fm.fileExists(atPath: locked.appendingPathComponent(y.name).path), "Try again works")

        // filters while deciding
        s.filter = .left; let n = s.visible.count; s.currentID = s.visible[1].id; let after = s.visible[2].id; s.decide(.reject)
        ok(s.visible.count == n - 1 && s.currentID == after, "in Left, a decided photo leaves and the next one is shown")
        s.filter = .all; s.setView(.side); s.finished = false; let g = s.items.first { $0.momentCount > 2 && $0.momentIndex == 0 && $0.mark == .none }
        if let g { s.finished = false; s.currentID = g.id; let c = s.sideItems.count; _ = s.key("x", code: 7, cmd: false, shift: false, alt: false); ok(s.sideItems.count == c - 1 && s.current!.moment == g.moment, "side by side: X drops one frame, \(c) to \(s.sideItems.count)") }
        s.saveNow(); settle(s)

        // whole moments, safe keys
        func fresh(_ name: String, _ m: SendMode, rejects: Bool = false) -> (Store, URL, URL) {
            let f = root.appendingPathComponent(name); try! fm.createDirectory(at: f, withIntermediateDirectories: true)
            for n in names { try! fm.copyItem(at: real.appendingPathComponent(n), to: f.appendingPathComponent(n)) }
            let t = Store(home: home); t.askRestored = { asked = $0; return true }; open(t, f); if t.stage == .setup { t.start() }
            t.filter = .all; t.setView(.side); t.changeSending(mode: m, split: SplitBy.none, moveRejects: rejects); settle(t)
            return (t, f, URL(fileURLWithPath: f.path + " picks"))
        }
        var (t, f, p) = fresh("Two", .move, rejects: true); let all = ls(f)
        ok(t.stage == .cull, "second folder opens with no questions")
        let big = t.items.first { $0.momentCount > 2 && $0.momentIndex == 0 }!, group = t.items.filter { $0.moment == big.moment }
        t.currentID = big.id; press(t, 125); settle(t)
        ok(group.allSatisfy { $0.mark == .reject } && t.current!.moment != big.moment, "down clears the whole moment and moves on")
        t.undo(); settle(t); t.currentID = big.id; press(t, 126)
        ok(big.mark == .pick && t.current!.moment == big.moment && t.current!.id != big.id, "up keeps one and stays in the moment")
        t.currentID = big.id; press(t, 126); ok(big.mark == .pick, "up never takes a pick away")
        press(t, 125); settle(t); ok(big.mark == .pick && group.filter { $0.mark == .reject }.count == group.count - 1, "then down drops the rest")
        let dec = t.counts[.left]!; for _ in 0..<20 { _ = t.key("", code: 125, cmd: false, shift: false, alt: false, held: true); _ = t.key("", code: 36, cmd: false, shift: false, alt: false, held: true) }
        ok(t.counts[.left]! == dec, "a held key decides nothing")
        t.filter = .picked; let np = t.counts[.picked]!; press(t, 36); ok(t.counts[.picked]! == np && t.counts[.left]! == dec, "Enter among the picks changes nothing"); t.finished = false; t.filter = .all

        // put back, in the app and by hand
        ok(ls(f).count < all.count, "files are out"); t.putBack(); settle(t)
        ok(ls(f) == all && t.counts[.left] == all.count, "Put everything back"); t.undo(); settle(t); ok(ls(f).count < all.count && big.mark == .pick, "and one undo reverses it")
        var out = false; t.closeSession(); while !out { spin(0.05); out = t.stage == .welcome }
        for x in ls(p) { try! fm.moveItem(at: p.appendingPathComponent(x), to: f.appendingPathComponent(x)) }
        let rj = URL(fileURLWithPath: f.path + " rejected"); for x in ls(rj) { try! fm.moveItem(at: rj.appendingPathComponent(x), to: f.appendingPathComponent(x)) }
        asked = 0; open(t, f); settle(t); ok(asked == group.count && ls(f) == all && t.counts[.left] == all.count, "put back by hand: asks first (\(asked)), moves nothing")

        // closing while files are on their way, both modes
        for m in [SendMode.move, .copy] {
            (t, f, p) = fresh("Close \(m.rawValue)", m); let c0 = t.current!; press(t, 36); t.closeSession(); while t.stage != .welcome { spin(0.02) }
            open(t, f); settle(t); let c1 = t.items.first { $0.id == c0.id }
            ok(t.items.count == all.count && c1?.mark == .pick, "\(m.rawValue): closing at once loses nothing")
            t.putBack(); settle(t); ok(ls(f) == all && ls(p).isEmpty, "\(m.rawValue): and it can still be taken back")
        }
        // picks folder deleted outside Sift
        press(t, 36); settle(t); t.saveNow(); try! fm.removeItem(at: p); t.closeSession(); while t.stage != .welcome { spin(0.02) }
        open(t, f); settle(t); ok(t.problems == 1 && ls(p).isEmpty, "picks folder deleted: the user is told, nothing is re-sent by itself")
        t.resync(again: true); settle(t); ok(t.problems == 0 && ls(p).count == 1, "Try again sends it")
        // the Mac stopped in the middle of a move: the file is out but not written down
        (t, f, p) = fresh("Crash", .move); let k0 = t.current!; press(t, 36); settle(t); k0.sent = nil; t.saveNow()
        let t2 = Store(home: home); open(t2, f); settle(t2); ok(t2.items.count == all.count && t2.items.first { $0.id == k0.id }?.sent != nil, "after a crash in mid move the photo is found again")

        // a reused card: same name, different photo
        let c2 = root.appendingPathComponent("Card"); try! fm.createDirectory(at: c2, withIntermediateDirectories: true)
        try! fm.copyItem(at: real.appendingPathComponent(names[0]), to: c2.appendingPathComponent("IMG_1.JPG"))
        UserDefaults.standard.set("copy", forKey: "mode"); let k = Store(home: home); open(k, c2); k.decide(.pick); settle(k); k.saveNow()
        try! fm.removeItem(at: c2.appendingPathComponent("IMG_1.JPG")); try! fm.copyItem(at: real.appendingPathComponent(names[5]), to: c2.appendingPathComponent("IMG_1.JPG"))
        let k2 = Store(home: home); open(k2, c2); ok(k2.items[0].mark == .none, "reused card name starts fresh")

        // Rating, filters, and focus checks
        let (review, _, _) = fresh("Review", .copy)
        let start = review.visible[0], next = review.visible[1]
        review.rate(3)
        ok(start.stars == 3 && review.currentID == start.id, "rating stays on the frame by default")
        press(review, 21, shift: true)
        ok(start.stars == 4 && review.currentID == next.id, "Shift+4 rates and advances one frame")
        review.undo()
        ok(start.stars == 3 && review.currentID == start.id, "undo restores the rating and selection")
        review.advanceAfterRating = true
        review.rate(5)
        ok(start.stars == 5 && review.currentID == next.id, "auto-advance also works when enabled")
        review.currentID = start.id
        review.rate(0)
        ok(start.stars == 0 && review.currentID == start.id, "clearing a rating stays on the frame")
        review.rate(5)
        review.minStars = 5
        ok(review.isFiltered && review.visible.map(\.id) == [start.id], "the star filter yields the matching frame")
        review.clearFilters()
        ok(!review.isFiltered && review.visible.count == 24 && review.currentID == start.id, "clear filters keeps the current frame")
        review.advanceAfterRating = false
        press(review, 49)
        ok(review.zoom.mode == .pixels, "Space opens synchronized 100% zoom")
        let small = PhotoZoom.pixels.size(fit: CGSize(width: 700, height: 350), pixels: CGSize(width: 800, height: 400), backingScale: 2)
        let large = PhotoZoom.pixels.size(fit: CGSize(width: 350, height: 350), pixels: CGSize(width: 6000, height: 6000), backingScale: 2)
        ok(small == CGSize(width: 400, height: 200) && large == CGSize(width: 3000, height: 3000), "100% uses each frame's own pixels and the Retina scale")
        press(review, 53)
        ok(review.zoom.mode == .fit, "Escape returns to fit")

        // The key table, in all three views.
        let (table, _, _) = fresh("Table", .copy)
        for v in [ViewMode.one, .side, .grid] {
            table.setView(v); table.filter = .all; table.finished = false
            let f = table.visible.first { $0.momentCount > 2 && $0.momentIndex == 0 && $0.mark == .none && $0.stars == 0 }!
            table.currentID = f.id; key(table, "p")
            ok(f.mark == .pick && table.currentID != f.id, "\(v.rawValue): P picks and moves on")
            table.currentID = f.id; key(table, "u")
            ok(f.mark == .none && table.currentID == f.id, "\(v.rawValue): U clears the mark and stays")
            key(table, "x")
            ok(f.mark == .reject && table.currentID != f.id, "\(v.rawValue): X rejects and moves on")
            table.currentID = f.id; key(table, "3")
            ok(f.stars == 3 && table.currentID == f.id, "\(v.rawValue): 3 rates and stays")
            press(table, 21, shift: true)
            ok(f.stars == 4 && table.currentID != f.id, "\(v.rawValue): Shift+4 rates and moves on")
        }
        table.saveNow(); settle(table)

        // Tiles may glide only inside a moment, and a key never waits for them.
        let (flow, _, _) = fresh("Flow", .copy)
        let lead = flow.items.first { $0.momentCount > 2 && $0.momentIndex == 0 }!
        flow.currentID = lead.id; key(flow, "x")
        ok(flow.compareReflow && flow.current!.moment == lead.moment, "X inside a moment reflows the tiles")
        let at = flow.sideItems.firstIndex { $0.id == flow.currentID }!, wanted = flow.sideItems[at + 1].id
        press(flow, 124)
        ok(!flow.compareReflow && flow.currentID == wanted, "Right during the reflow lands once on the next frame")
        for _ in 0..<lead.momentCount where flow.current!.moment == lead.moment { key(flow, "x") }
        ok(!flow.compareReflow && flow.current!.moment != lead.moment, "X on the last open frame swaps moments with no animation")
        flow.saveNow(); settle(flow)

        // Changes to decisions, navigation, resume and the first-run guide.
        let (keys, keyFolder, keyDest) = fresh("Keys", .copy)
        let selected = keys.current!
        let largerMoment = keys.sideItems.count > 4
        if largerMoment {
            let firstPage = Array(keys.sidePage)
            ok(firstPage.count == 4 && keys.sideRemaining > 0, "compare shows at most four tiles")
            for _ in 0..<4 { press(keys, 124) }
            ok(keys.current?.id != firstPage.last?.id && keys.sidePage.first?.id == firstPage[1].id,
               "the fifth frame pages compare by one")
            keys.currentID = selected.id
        }
        let keepBefore = keys.counts[.picked]
        key(keys, "g"); press(keys, 36)
        ok(keys.view == .one && keys.currentID == selected.id && keys.counts[.picked] == keepBefore,
           "Return in All opens One without changing marks")
        key(keys, "p"); settle(keys)
        ok(selected.mark == .pick && keys.deliveredCount == 1 && ls(keyDest) == [selected.name],
           "One: P picks and queues an actual copy")
        ok(keys.toast?.reveal == true && keys.toast?.text.contains(keyDest.lastPathComponent) == true,
           "the first successful pick identifies its folder and offers Show")
        key(keys, "p", ctrl: true)
        ok(keys.filter == .picked && keys.visible.map(\.id) == [selected.id], "Control-P filters to picks without changing marks")
        key(keys, "3", ctrl: true)
        ok(keys.minStars == 3 && keys.visible.isEmpty, "Control-3 applies a minimum rating")
        key(keys, "0", ctrl: true)
        ok(!keys.isFiltered, "Control-0 clears every filter")
        key(keys, "z", cmd: true); settle(keys)
        ok(selected.mark == .none && ls(keyDest).isEmpty && keys.currentID == selected.id && keys.lastAction.hasPrefix("Undone"),
           "undo restores marks, files and selection, and shows the result")
        key(keys, "z", cmd: true, shift: true); settle(keys)
        ok(selected.mark == .pick && ls(keyDest) == [selected.name], "redo resends the pick")
        keys.currentID = selected.id
        key(keys, "x"); key(keys, "z", cmd: true, shift: true); settle(keys)
        ok(keys.lastAction == "Nothing to redo" && selected.mark == .reject, "a new decision clears redo")
        key(keys, "c"); keys.showHelp = true; keys.currentID = selected.id
        let undecided = keys.counts[.left]!
        press(keys, 125); settle(keys)
        ok(!keys.showHelp && keys.counts[.left]! < undecided, "Down closes help and applies the decision")
        keys.closeSession()
        while keys.stage != .welcome { spin(0.02) }
        for _ in keys.cards { press(keys, 125) }
        press(keys, 36)
        while keys.stage == .scanning { spin(0.02) }
        ok(keys.stage == .cull && keys.source.path == keyFolder.path, "Welcome Return resumes the most recent unfinished folder (\(keys.stage), \(keys.source.lastPathComponent))")
        keys.showGuide()
        let beforeGuide = keys.counts[.left]!
        key(keys, "p")
        ok(keys.guideStep == 1 && keys.counts[.left] == beforeGuide, "the guide blocks unrelated mark keys")
        press(keys, 124); press(keys, 126)
        ok(keys.guideStep == 2 && keys.counts[.left] == beforeGuide, "only Down and Return apply a decision on guide step two")
        press(keys, 36)
        ok(keys.guideStep == 3 && keys.counts[.left]! < beforeGuide, "guide practice applies Return")
        press(keys, 53); settle(keys)
        ok(keys.guideStep == nil && UserDefaults.standard.bool(forKey: "firstRunGuideDone"), "Escape skips the guide and remembers it")
        key(keys, "e"); key(keys, "w")
        ok(keys.view == .one && keys.tools.clipping, "E opens One and W switches exposure marks")
        key(keys, "g")
        keys.gridSizeIndex = 2
        key(keys, "-", cmd: true); key(keys, "-"); key(keys, "-")
        ok(keys.gridSize == 120, "grid size adjusts and clamps at 120 pt")
        for _ in 0..<6 { key(keys, "=") }
        ok(keys.gridSize == 320 && Store(home: home).gridSize == 320, "grid size clamps at 320 pt and persists")
        keys.open(keyFolder)
        press(keys, 53)
        spin(0.4)
        ok(keys.stage == .welcome && !keys.scanVisible, "Escape invalidates the scan result and returns to Welcome")
        let lockedIn = root.appendingPathComponent("Cannot read")
        try! fm.createDirectory(at: lockedIn, withIntermediateDirectories: true)
        chmod(lockedIn.path, 0o000)
        open(keys, lockedIn)
        chmod(lockedIn.path, 0o755)
        ok(keys.stage == .welcome && keys.problem == .unreadable, "unreadable input returns to Welcome with the permission banner")

        // First run: app commands stay usable, → and ⏎ each mean one thing, and the first-pick toast waits.
        UserDefaults.standard.set(false, forKey: "firstRunGuideDone")
        let (guide, _, _) = fresh("Guide", .copy)
        if guide.guideStep == nil { guide.showGuide() }
        let open0 = guide.counts[.left]!
        func command(_ c: String) -> Bool { guide.key(c, code: 999, cmd: true, shift: false, alt: false) }
        for step in 1...3 {
            ok(guide.guideStep == step && !command("q") && !command("w") && !command("o"),
               "guide card \(step): ⌘Q, ⌘W and ⌘O are passed on to the app")
            if step == 1 {
                press(guide, 36)
                ok(guide.guideStep == 1 && guide.counts[.left] == open0, "guide card 1: Return does nothing, Right is Next")
                press(guide, 124)
            } else if step == 2 {
                let was = guide.currentID
                press(guide, 124)
                ok(guide.guideStep == 2 && guide.currentID != was && guide.counts[.left] == open0,
                   "guide card 2: Right moves to the next photo and marks nothing")
                press(guide, 123); ok(guide.currentID == was, "guide card 2: Left moves back")
                press(guide, 36); settle(guide)
            }
        }
        ok(guide.guideStep == 3 && guide.deliveredCount == 1 && guide.toast?.reveal != true,
           "the first pick is copied under the guide and its toast waits")
        _ = command("z")
        ok(guide.counts[.picked] == 1, "undo does nothing under the guide")
        press(guide, 36); ok(guide.guideStep == 3, "guide card 3: a second Return does not close the guide")
        spin(0.2); press(guide, 124)
        ok(guide.guideStep == nil && guide.toast?.reveal == true && guide.toast?.text.hasPrefix("First pick copied to") == true,
           "the first-pick toast, with Show, appears when the guide closes (\(guide.toast?.text ?? "none"))")

        // The picture swaps on the key itself. These read the photos on the real cull screen with no time in between.
        let (glow, _, _) = fresh("Glow", .copy)
        glow.setView(.one); glow.finished = false
        let screen = Screen(glow)
        func shows(_ ids: [String]) -> Bool { Set(screen.photos.compactMap { $0.item?.id }) == Set(ids) }
        /// The one photo on stage, and whether the status line is talking about that same photo.
        func agrees(_ shown: Item?) -> Bool { shown.map { $0 === glow.current && glow.position(of: $0) == glow.positionText } ?? false }
        let g0 = glow.visible[0]; glow.currentID = g0.id; spin(0.5)
        ok(shows([g0.id]), "One: the stage shows the current photo")
        var pulse = glow.pulseID
        press(glow, 126)
        let g1 = screen.photos.first?.item
        ok(screen.photos.count == 1 && g1 !== g0 && agrees(g1), "One: the next photo is on stage in the same frame as the key")
        ok(screen.photos.first?.hasPicture == true, "One: it arrives with its picture, not blank")
        ok(glow.pulseID != pulse && glow.pulseMark == .pick && glow.chipMark == .pick && glow.decidedIDs == [g0.id],
           "One: the pick pulses on the status line and chip; the new photo is not flagged")
        press(glow, 125)
        let g2 = screen.photos.first?.item
        ok(g0.mark == .pick && g1?.mark == .reject && g2 !== g1 && g2?.mark == Mark.none,
           "a second key at once acts on the photo that was on stage")
        ok(agrees(g2) && glow.pulseMark == .reject, "the status line and the stage agree after it")
        press(glow, 124)
        ok(agrees(screen.photos.first?.item), "they agree after Right too")

        glow.setView(.side)
        let lead2 = glow.items.first { $0.momentCount > 2 && $0.momentIndex == 0 && $0.moment > glow.items[1].moment && $0.mark == Mark.none }!
        glow.currentID = lead2.id; settle(glow); spin(0.5)
        ok(shows(glow.sidePage.map(\.id)), "Moment: the stage shows this moment's tiles")
        pulse = glow.pulseID; key(glow, "x")
        let onX = glow.current!
        ok(onX !== lead2 && onX.moment == lead2.moment && screen.photos.contains { $0.item === onX } && glow.positionText == glow.position(of: onX)
           && glow.decidedIDs == [lead2.id] && glow.pulseID == pulse && glow.chipMark == nil,
           "Moment: X moves the ring at once; the rejected tile leaves with its own red edge, no status pulse")
        key(glow, "x")
        ok(onX.mark == .reject && glow.current !== onX, "Moment: a second X at once rejects the ringed photo")
        spin(0.5)
        ok(shows(glow.sidePage.map(\.id)), "Moment: the rejected tiles are gone once they have faded")
        let kept = glow.current!; pulse = glow.pulseID
        press(glow, 36)
        ok(kept.mark == .pick && glow.current?.moment != kept.moment && shows(glow.sidePage.map(\.id)) && glow.positionText == glow.current.map(glow.position),
           "Moment: Return puts the next moment on stage in the same frame")
        ok(glow.pulseID != pulse && glow.pulseMark == .pick && glow.chipMark == .pick, "Moment: Return pulses green off the new photos")
        let stays = glow.current!; pulse = glow.pulseID
        press(glow, 126)
        ok(stays.mark == .pick && glow.current?.moment == stays.moment && glow.decidedIDs == [stays.id] && glow.pulseID == pulse && glow.chipMark == nil
           && screen.photos.contains { $0.item === stays }, "Moment: Up flashes the photo it keeps, which stays on stage")
        press(glow, 125)
        ok(glow.current?.moment != stays.moment && glow.pulseID != pulse && glow.chipMark == .reject && shows(glow.sidePage.map(\.id)),
           "Moment: Down swaps moments at once and pulses red off the new photos")
        key(glow, "z", cmd: true)
        ok(glow.chipMark == nil, "Undo clears the chip badge")
        screen.window.contentView = nil
        settle(glow)

        // Finish: showing the picks is the default, editing elsewhere never is.
        ok(glow.finishAction == .left(glow.counts[.left]!), "with photos left, Return on the finish screen goes through them")
        for i in glow.items where i.mark == .none { glow.finished = false; glow.currentID = i.id; glow.decide(.reject) }
        settle(glow)
        ok(glow.finishAction == .show, "all decided with picks: Return shows them in Finder")
        for i in glow.items where i.mark == .pick { glow.finished = false; glow.currentID = i.id; glow.decide(.reject) }
        settle(glow)
        ok(glow.finishAction == .done, "all decided with no picks: Return is Done")
        glow.finished = true; press(glow, 36)
        while glow.stage != .welcome { spin(0.02) }
        ok(true, "Done returns to Welcome")

        // A moment of one photo is not "these".
        let single = root.appendingPathComponent("Single"); try! fm.createDirectory(at: single, withIntermediateDirectories: true)
        try! fm.copyItem(at: real.appendingPathComponent(names[0]), to: single.appendingPathComponent("IMG_1.JPG"))
        let one = Store(home: home); open(one, single); if one.stage == .setup { one.start() }
        one.setView(.side)
        ok(one.loneMoment && one.downWord == "Reject" && one.enterWord == "Keep", "one-photo moment: the words are Reject and Keep")
        press(one, 36); settle(one)
        ok(one.lastAction == "Kept 1 photo", "one-photo moment: the chip says Kept 1 photo (\(one.lastAction))")
        ok(one.downWord == "Next", "a kept lone photo is not offered for rejection by Down")
        one.closeSession(); while one.stage != .welcome { spin(0.02) }

        if let index = a.firstIndex(of: "--selftest"), a.indices.contains(index + 3) {
            let card = URL(fileURLWithPath: a[index + 3])
            let originals = ls(card)
            let originalBytes = originals.compactMap { try? Data(contentsOf: card.appendingPathComponent($0)) }
            let defaults = UserDefaults.standard
            defaults.set("move", forKey: "mode")
            defaults.set(true, forKey: "moveRejects")
            let cardStore = Store(home: home)
            if let firstVolume = cardStore.cards.first, firstVolume.appendingPathComponent("DCIM").path == card.path {
                press(cardStore, 36)
                while cardStore.stage == .scanning { spin(0.02) }
                ok(cardStore.source.path == card.standardizedFileURL.path, "the camera card takes Return ahead of recents")
            } else { open(cardStore, card) }
            ok(cardStore.dest.lastPathComponent == "Picks" &&
               cardStore.dest.deletingLastPathComponent().lastPathComponent.hasPrefix("Shoot "),
               "new card setup chooses the named shoot’s Picks folder")
            ok(Store.shootDestination("Weekend", pictures: root)?.path == root.appendingPathComponent("Weekend/Picks").path,
               "shoot name sets the nested picks path without touching Pictures")
            if cardStore.stage == .setup { cardStore.start() }
            let dest = root.appendingPathComponent("Card Copies")
            cardStore.changeSending(dest: dest, mode: .move, moveRejects: true)
            ok(cardStore.copyOnly && cardStore.mode == .copy && !cardStore.moveRejects, "a mounted DCIM card overrides move settings")
            ok(defaults.string(forKey: "mode") == "move" && defaults.bool(forKey: "moveRejects"), "the card leaves folder preferences alone")
            if let pick = cardStore.current, cardStore.items.count >= 2 {
                cardStore.setView(.one)
                cardStore.decide(.pick)
                cardStore.decide(.reject)
                settle(cardStore)
                ok(pick.sent?.mode == .copy && ls(dest) == [pick.name] && ls(card) == originals, "pick copies off the card and reject leaves the original")
                cardStore.undo(); cardStore.undo(); settle(cardStore)
                ok(ls(dest).isEmpty && ls(card) == originals, "undo removes the copied pick and all card originals remain")
                ok(originalBytes == originals.compactMap { try? Data(contentsOf: card.appendingPathComponent($0)) },
                   "the read-only card is byte-identical after copy and undo")
            } else {
                ok(false, "the test card must have at least two files")
            }
        }
        safetyTests(root.appendingPathComponent("safety"), real, Array(names), home)
        print(bad == 0 ? "ALL PASSED" : "\(bad) FAILED"); exit(bad == 0 ? 0 : 1)
    }
}

/// The real cull screen in a window that is never shown, so a test can ask which photos are on stage.
final class Screen {
    let window: NSWindow
    init(_ s: Store) {
        _ = NSApplication.shared
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1200, height: 800), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: Cull().environmentObject(s))
    }
    /// Laid out now, with no run loop turn and so no timer in between.
    var photos: [PhotoNSView] {
        window.contentView?.layoutSubtreeIfNeeded()
        func find(_ v: NSView) -> [PhotoNSView] { (v as? PhotoNSView).map { [$0] } ?? v.subviews.flatMap(find) }
        return window.contentView.map(find) ?? []
    }
}

/// Test only: SIFT_SCRIPT="open:/path;wait:1;key:126;shot:/tmp/a.png" drives the real window and saves pictures of it.
enum Shot {
    static func runIfAsked(_ s: Store) {
        guard let t = ProcessInfo.processInfo.environment["SIFT_SCRIPT"] else { return }
        var steps = t.split(separator: ";").map(String.init)
        let test = Bundle.main.bundleIdentifier == "local.sift.test"
        let clock = ProcessInfo.processInfo.systemUptime
        func next() {
            guard !steps.isEmpty else { return }
            let p = steps.removeFirst().split(separator: ":", maxSplits: 1).map(String.init), v = p.count > 1 ? p[1] : ""
            var gap = 0.05
            switch p[0] {
            case "open": let a = Date(); s.open(URL(fileURLWithPath: v)) { print(String(format: "opened in %.1f s", Date().timeIntervalSince(a))); fflush(stdout); DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { next() } }; return
            case "scan": if test { s.open(URL(fileURLWithPath: v)) }
            case "wait": gap = Double(v) ?? 1
            case "code": _ = s.key("", code: UInt16(v)!, cmd: false, shift: false, alt: false)
            case "key": _ = s.key(v, code: 999, cmd: false, shift: false, alt: false)
            case "cmd": SelfTest.key(s, v, cmd: true)
            case "ctrl": SelfTest.key(s, v, ctrl: true)
            case "shift": _ = s.key("", code: UInt16(v)!, cmd: false, shift: true, alt: false)
            case "dest": if test { s.changeSending(dest: URL(fileURLWithPath: v)) }
            case "slow": if test { s.testTransferDelay = Double(v) ?? 0 }
            case "holdflash": if test { s.testHold = Double(v) }
            case "dismiss": if test { s.dismissedProblem = s.problem }
            case "wake": s.wake(6)
            case "onboarding": s.showGuide()
            case "retry": s.resync(again: true)
            case "state":
                print("state", s.stage, s.currentID ?? "-", s.items.count, s.counts[.picked] ?? 0, s.deliveredCount, s.pending, s.problem as Any)
                fflush(stdout)
            case "cache":
                let list = Array(s.sidePage)
                print("cache", list.filter { Loader.shared.cached($0, .screen) != nil }.count, "of", list.count)
                fflush(stdout)
            case "cast": print(String(format: "cast %.3f %@", ProcessInfo.processInfo.systemUptime - clock, v)); fflush(stdout)
            case "fullsize":
                if test, let w = NSApp.windows.first, let display = w.screen {
                    w.setFrame(display.frame, display: true)
                }
            case "fullscreen":
                NSApp.windows.first?.toggleFullScreen(nil)
                gap = 1.2
            case "windowframe":
                if let w = NSApp.windows.first, let display = w.screen {
                    print("frame", w.frame, "screen", display.frame, "visible", display.visibleFrame)
                    fflush(stdout)
                }
            case "advance": s.advanceAfterRating = v == "on"
            case "minstars": s.minStars = Int(v) ?? 0
            case "album": s.addAlbum(v)
            case "split": s.changeSending(split: SplitBy(rawValue: v))
            case "filter": s.filter = Filter(rawValue: v)!
            case "section": s.section = SectionBy(rawValue: v)!
            case "size": let z = v.split(separator: "x").map { Double($0)! }; NSApp.windows.first?.setContentSize(NSSize(width: z[0], height: z[1])); gap = 0.4
            case "id": print("window", NSApp.windows.first?.windowNumber ?? 0); fflush(stdout)
            case "snap": print("snap", v); fflush(stdout); gap = 1.6
            case "snapquick": print("snap", v); fflush(stdout); gap = 0.12
            case "guide": s.tools.guide = Guide(rawValue: v)!
            case "crop": s.tools.crop = CropFrame(rawValue: v)!
            case "send": s.showSend = true; DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { print("pop", NSApp.windows.map { $0.windowNumber }.max() ?? 0); fflush(stdout) }; gap = 4
            case "end": s.finished = true
            case "home": s.closeSession()
            case "hit":
                // is our own button under this point (from the top left), or does the title bar swallow the click?
                let z = v.split(separator: "x").map { Double($0)! }, w = NSApp.windows.first!, f = w.contentView!.superview!
                let h = f.hitTest(NSPoint(x: z[0], y: f.bounds.height - z[1])); print("hit", v, h.map { String(describing: type(of: $0)) } ?? "nil"); fflush(stdout)
            case "goto": s.currentID = s.visible.first { $0.name == v }?.id ?? s.currentID
            case "time":
                // how long a key press takes to show the sharp picture
                var t: [Double] = []
                func one(_ n: Int) {
                    if n == 0 {
                        t.sort()
                        print(String(format: "next photo ms (%d steps): median %.2f, p95 %.2f, worst %.2f", t.count, t[t.count / 2], t[Int(ceil(Double(t.count) * 0.95)) - 1], t.last!))
                        fflush(stdout); next(); return
                    }
                    let a = Date()
                    if s.currentIndex == s.visible.count - 1 { s.currentID = s.visible.first?.id }
                    s.go(1)
                    func poll() {
                        let delay = Date().timeIntervalSince(a)
                        if delay >= 2 || s.current.map({ Loader.shared.cached($0, .screen) != nil }) == true {
                            t.append(delay * 1000)
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { one(n - 1) }
                        } else { DispatchQueue.main.asyncAfter(deadline: .now() + 0.002) { poll() } }
                    }
                    poll()
                }
                one(Int(v) ?? 40); return
            case "quit": NSApp.terminate(nil)
            case "post":
                // a real key press through the app's own event loop, menus included: post:cmd+q:12
                let part = v.split(separator: ":").map(String.init)
                if test, part.count == 2, let code = UInt16(part[1]), let w = NSApp.windows.first {
                    let cmd = part[0].hasPrefix("cmd+"), ch = cmd ? String(part[0].dropFirst(4)) : part[0]
                    w.makeKey()
                    if let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: cmd ? .command : [],
                                                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber,
                                                context: nil, characters: ch, charactersIgnoringModifiers: ch,
                                                isARepeat: false, keyCode: code) { NSApp.postEvent(e, atStart: false) }
                }
                gap = 0.5
            default: break
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + gap) { next() }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { next() }
    }
}
