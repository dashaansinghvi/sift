import AppKit

extension SelfTest {
    /// A new folder of test photos, open and ready to cull.
    static func folder(_ root: URL, _ real: URL, _ names: [String], _ home: URL, _ name: String, _ mode: SendMode = .copy,
                       rejects: Bool = false, prepare: (URL) -> Void = { _ in }) -> (Store, URL) {
        let f = root.appendingPathComponent(name)
        try! FileManager.default.createDirectory(at: f, withIntermediateDirectories: true)
        for n in names { try! FileManager.default.copyItem(at: real.appendingPathComponent(n), to: f.appendingPathComponent(n)) }
        prepare(f)
        UserDefaults.standard.set(true, forKey: "startedOnce")
        let s = Store(home: home); s.askRestored = { _ in true }; open(s, f); if s.stage == .setup { s.start() }
        s.filter = .all; s.setView(.side); s.changeSending(mode: mode, split: SplitBy.none, moveRejects: rejects); settle(s)
        return (s, f)
    }
    /// Everything Sift remembers about each photo, to see exactly which ones a key changed.
    static func facts(_ s: Store) -> [String: String] {
        Dictionary(uniqueKeysWithValues: s.items.map { ($0.id, "\($0.mark.rawValue) \($0.stars) \($0.album ?? "-")") })
    }
    static func changed(_ a: [String: String], _ b: [String: String]) -> Set<String> {
        Set(a.keys).union(b.keys).filter { a[$0] != b[$0] }
    }

    static func compareTests(_ root: URL, _ real: URL, _ names: [String], _ home: URL) {
        let (s, _) = folder(root, real, names, home, "Compare")
        let groups = Dictionary(grouping: s.items, by: \.moment).values.filter { $0.count > 1 }
            .map { $0.sorted { $0.momentIndex < $1.momentIndex } }.sorted { $0[0].moment < $1[0].moment }
        guard groups.count >= 2 else { ok(false, "compare: the test photos need two moments of two or more"); return }
        /// Up to four photos, no two next to each other in one moment when there is a choice.
        let mixed = (groups.map { $0[0] } + groups.map { $0[1] })
        func choose(_ n: Int) -> [Item] {
            s.setView(.grid); s.gridClick(s.visible[0], add: false, range: false)
            let l = Array(mixed.prefix(n))
            s.gridClick(l[0], add: false, range: false)
            for i in l.dropFirst() { s.gridClick(i, add: true, range: false) }
            key(s, "c"); return l
        }

        // How it opens and closes.
        var l = choose(3)
        ok(s.view == .side && Set(s.sideItems.map(\.id)) == Set(l.map(\.id)) && Set(l.map(\.moment)).count > 1,
           "compare: three photos from different moments are side by side")
        press(s, 53)
        ok(s.view == .grid && s.compare == nil && s.counts[.left] == s.items.count, "compare: Esc goes back to All, nothing marked")
        for i in s.visible.prefix(6) { s.gridClick(i, add: true, range: false) }
        ok(s.chosen.count == Compare.limit, "compare: at most four photos")
        press(s, 53); ok(s.chosen.isEmpty && s.view == .grid, "compare: Esc first clears the marked photos")
        s.gridClick(s.visible[2], add: false, range: false); s.gridClick(s.visible[4], add: false, range: true)
        ok(s.chosen == s.visible[2...4].map(\.id), "compare: Shift-click marks the photos in between")
        s.gridClick(s.visible[0], add: false, range: false); ok(s.chosen.isEmpty, "compare: a plain click clears them")
        key(s, "v"); press(s, 124); press(s, 124); key(s, "v"); key(s, "c")
        ok(s.sideItems.map(\.id) == [s.visible[0].id, s.visible[2].id], "compare: V and C do it from the keyboard")
        key(s, "c"); ok(s.compare == nil && s.view == .side, "compare: C goes on to the moment, as always")

        // One photo pinned.
        let a = groups[0][0], b = groups[1][0]
        s.finished = false; s.currentID = a.id; key(s, "v")
        ok(s.compare?.pinnedID == a.id && s.sideItems.count == 2 && s.currentID != a.id, "pin: V keeps the photo and brings in the next")
        key(s, "z"); while s.current!.moment == a.moment { press(s, 124) }
        ok(s.sideItems.first === a && s.zoom.mode == .pixels, "pin: Right crosses into other moments, the pinned photo and the zoom stay")
        ok(s.current === b, "pin: and passes every photo in order")
        press(s, 123); ok(s.current!.moment == a.moment, "pin: Left goes back"); press(s, 53); press(s, 124)
        var was = facts(s); press(s, 125)
        ok(changed(was, facts(s)) == [b.id] && b.mark == .reject && s.sideItems.first === a && s.current !== b, "pin: Down drops the one in focus and brings in the next")
        key(s, "z", cmd: true); ok(b.mark == .none && s.current === b && s.sideItems.first === a, "pin: undo brings the same pair back")
        was = facts(s); press(s, 36)
        ok(changed(was, facts(s)) == [a.id, b.id] && b.mark == .pick && a.mark == .reject && s.compare?.pinnedID == b.id, "pin: Return keeps the better one, which is now the pinned photo")
        key(s, "z", cmd: true)
        s.currentID = a.id; was = facts(s); press(s, 36)
        ok(changed(was, facts(s)) == [a.id, b.id] && a.mark == .pick && b.mark == .reject && s.compare?.pinnedID == a.id, "pin: Return on the pinned photo keeps it")
        key(s, "z", cmd: true); key(s, "v")
        ok(s.compare == nil && s.view == .side, "pin: V again stops")
        s.filter = .left; s.currentID = a.id; key(s, "v"); let c0 = s.current!; press(s, 126)
        ok(c0.mark == .pick && s.current === c0 && s.sideItems.count == 2, "pin: Up keeps the photo on screen even when the filter drops it")
        let k = s.items.filter { $0.mark == .none && $0 !== a }.sorted { $0.meta.date < $1.meta.date }.first { $0.meta.date >= c0.meta.date }!
        press(s, 124); ok(s.current === k, "pin: and Right goes on from there")
        s.filter = .all; ok(s.compare == nil, "a new filter ends comparing")
        s.putBack(); settle(s)

        // Return in a comparison never reaches the frames that are not shown.
        l = choose(2); s.currentID = l[1].id; was = facts(s); press(s, 36)
        ok(changed(was, facts(s)) == Set(l.map(\.id)) && l[1].mark == .pick && l[0].mark == .reject && s.view == .grid,
           "compare: Return keeps one of the shown photos and rejects only the others shown")
        ok(s.items.filter { i in l.contains { $0.moment == i.moment && $0 !== i } && !l.contains { $0 === i } }.allSatisfy { $0.mark == .none },
           "compare: the other frames of those moments are untouched")
        key(s, "z", cmd: true); ok(s.compare == .chosen(s.sideItems.map(\.id)) && Set(s.sideItems.map(\.id)) == Set(l.map(\.id)) && facts(s) == was, "compare: one undo, same photos on screen")
        s.endCompare()
        l = choose(4); key(s, "x"); ok(s.sideItems.count == 3 && s.compare != nil, "compare: X takes one photo out")
        was = facts(s); let three = Set(s.sideItems.map(\.id)); press(s, 126); press(s, 125)
        ok(changed(was, facts(s)) == three && s.counts[.picked] == 1 && s.counts[.rejected] == 3, "compare: Up keeps one, Down drops the rest of the shown ones")
        s.putBack(); settle(s)

        // Every key, from every place, with and without earlier marks: only photos that were on screen may change.
        struct Press { let name: String; let go: (Store) -> Void }
        var keys: [Press] = [("Down", 125), ("Up", 126), ("Return", 36), ("Enter", 76), ("Backspace", 51), ("Delete", 117), ("Left", 123), ("Right", 124), ("Space", 49), ("Tab", 48), ("Esc", 53)]
            .map { p in Press(name: p.0) { press($0, UInt16(p.1)) } }
        keys += [123, 124, 125, 126, 36, 18, 21, 23].map { c in Press(name: "Shift+\(c)") { press($0, UInt16(c), shift: true) } }
        keys += "abcdeghijklmnopqrstuvwxyz0123456789,.-=/".map { c in Press(name: String(c)) { key($0, String(c)) } }
        keys += "0123auvpx".map { c in Press(name: "Control+\(c)") { key($0, String(c), ctrl: true) } }
        keys += (1...3).map { n in Press(name: "Option+\(n)") { _ = $0.key("\(n)", code: 999, cmd: false, shift: false, alt: true) } }
        s.addAlbum("One"); s.addAlbum("Two"); s.undo(); s.undo()
        var tried = 0, wrong: [String] = []
        for marked in [false, true] {
            if marked { for (n, i) in s.items.enumerated() where n % 3 != 0 { s.endCompare(); s.setView(.one); s.finished = false; s.currentID = i.id; s.decide(n % 3 == 1 ? .pick : .reject) } }
            for n in [0, 2, 3, 4] { for spot in 0..<max(2, n) { for p in keys {
                s.showHelp = false; s.finished = false; s.clearFilters()
                if n == 0 { s.setView(.side); s.currentID = mixed[1].id; key(s, "v"); if s.compare == nil { continue }; if spot == 0 { s.currentID = mixed[1].id } }
                else { l = choose(n); s.currentID = s.sideItems[spot].id }
                let shown = Set(s.sidePage.map(\.id)), was = facts(s), at = s.currentID!
                p.go(s); tried += 1
                let now = facts(s), hit = changed(was, now)
                if !hit.isSubset(of: shown) { wrong.append("\(p.name) with \(n) photos changed \(hit.subtracting(shown).count) unseen") }
                if !hit.isEmpty {
                    s.showHelp = false; key(s, "z", cmd: true)
                    if facts(s) != was { wrong.append("undo of \(p.name)") }
                    if !hit.isSubset(of: Set(s.sidePage.map(\.id))) || s.currentID != at { wrong.append("undo of \(p.name) is not on screen") }
                }
            } } }
        }
        ok(tried > 1000 && wrong.isEmpty, "compare: \(tried) key presses, no photo that is not on screen ever changes \(Array(Set(wrong)).prefix(5))")

        // The same with thousands of keys in a row, undo and view changes among them.
        var seed: UInt64 = 20261222
        func roll(_ n: Int) -> Int { seed = seed &* 6364136223846793005 &+ 1442695040888963407; return Int((seed >> 33) % UInt64(n)) }
        wrong = []; var inside = 0
        for _ in 0..<4000 {
            s.showHelp = false; if s.finished { s.finished = false }
            if s.compare == nil {
                s.clearFilters()
                if roll(2) == 0 { s.setView(.side); s.currentID = s.visible[roll(s.visible.count)].id; key(s, "v") }
                else { s.setView(.grid); s.gridClick(s.visible[roll(s.visible.count)], add: false, range: false)
                       for _ in 0...roll(4) { s.gridClick(s.visible[roll(s.visible.count)], add: true, range: false) }; key(s, "c") }
            }
            let on = s.compare != nil, shown = Set(s.sidePage.map(\.id)), was = facts(s)
            let undo = roll(9) == 0
            if undo { key(s, "z", cmd: true, shift: roll(3) == 0) } else { keys[roll(keys.count)].go(s) }
            let hit = changed(was, facts(s))
            if on { inside += 1 }
            if on, !undo, !hit.isSubset(of: shown) { wrong.append("key") }
            if s.compare != nil {
                let tiles = Set(s.sidePage.map(\.id))
                if undo, !hit.isSubset(of: tiles) { wrong.append("undo off screen") }
                if s.view != .side || !tiles.contains(s.currentID ?? "") || tiles.count != s.sideItems.count { wrong.append("focus off screen") }
            }
        }
        settle(s)
        ok(inside > 2000 && wrong.isEmpty, "compare: \(inside) random keys in a row, still only what is on screen \(Set(wrong))")
        ok(s.items.filter { $0.mark == .pick }.count == ls(URL(fileURLWithPath: s.source.path + " picks")).count, "compare: and the picks folder matches the marks")
        s.closeSession(); while s.stage != .welcome { spin(0.02) }

        // With files really moving.
        let (m, f) = folder(root, real, names, home, "Compare Move", .move, rejects: true)
        let g2 = Dictionary(grouping: m.items, by: \.moment).values.filter { $0.count > 1 }.map { $0.sorted { $0.id < $1.id } }.sorted { $0[0].id < $1[0].id }
        let all = ls(f), pair = [g2[0][0], g2[1][0]]
        m.setView(.grid); m.gridClick(pair[0], add: false, range: false); m.gridClick(pair[1], add: true, range: false); key(m, "c")
        m.currentID = pair[0].id; press(m, 36); settle(m)
        ok(Set(all).subtracting(ls(f)) == Set(pair.map(\.name)) && ls(URL(fileURLWithPath: f.path + " picks")) == [pair[0].name]
           && ls(URL(fileURLWithPath: f.path + " rejected")) == [pair[1].name], "compare in Move: only the two shown files leave the folder")
        key(m, "z", cmd: true); settle(m); ok(ls(f) == all, "compare in Move: undo brings both back")
        m.setView(.grid); m.gridClick(pair[0], add: false, range: false); m.gridClick(pair[1], add: true, range: false); key(m, "c")
        press(m, 125); settle(m)
        ok(Set(all).subtracting(ls(f)) == Set(pair.map(\.name)), "compare in Move: Down moves only the two shown files")
        m.closeSession(); while m.stage != .welcome { spin(0.02) }

        // On the real cull screen.
        let (e, _) = folder(root, real, names, home, "Compare Screen")
        e.setView(.side); let first = e.visible[0]; e.currentID = first.id
        let screen = Screen(e); spin(0.3)
        key(e, "v")
        ok(screen.photos.count == 2 && screen.photos.contains { $0.item === first } && screen.photos.contains { $0.item === e.current },
           "pin: both photos are on stage in the same frame as the key")
        let old = e.current!; press(e, 125)
        ok(old.mark == .reject && screen.photos.contains { $0.item === e.current } && !screen.photos.contains { $0.item === old } && e.chipMark == .reject,
           "pin: Down swaps the next photo in at once")
        screen.window.contentView = nil
        e.closeSession(); while e.stage != .welcome { spin(0.02) }
    }
}
