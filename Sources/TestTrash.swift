import AppKit

extension SelfTest {
    /// Name and content of every file under a folder.
    static func bytes(_ u: URL) -> [String: Data] {
        var out: [String: Data] = [:]
        for p in ls(u) { let f = u.appendingPathComponent(p); var d: ObjCBool = false
            if FileManager.default.fileExists(atPath: f.path, isDirectory: &d), !d.boolValue { out[p] = try? Data(contentsOf: f) } }
        return out
    }
    static func wait(_ s: Store) { repeat { spin(0.03) } while s.pending > 0 || s.trashRunning }
    static func close(_ s: Store) { s.closeSession(); while s.stage != .welcome { spin(0.02) } }

    static func trashTests(_ root: URL, _ real: URL, _ names: [String], _ home: URL, disk: URL?) {
        let fm = FileManager.default, bin = root.deletingLastPathComponent().appendingPathComponent("bin")
        let stems = names.map { ($0 as NSString).deletingPathExtension }
        /// RAW, sidecars of three kinds and a second photo with the same name.
        func dress(_ f: URL) {
            for (n, e) in [(0, ".CR3"), (0, ".xmp"), (0, ".CR3.xmp"), (0, "_01.CR3.xmp"), (1, ".NEF"), (1, ".XMP"), (2, ".JPG.xmp"), (3, ".xmp"), (3, ".PNG")] {
                if e == ".PNG" { try! fm.copyItem(at: real.appendingPathComponent(names[n]), to: f.appendingPathComponent(stems[n] + e)) }
                else { try! Data("\(stems[n])\(e) sidecar or raw".utf8).write(to: f.appendingPathComponent(stems[n] + e)) }
            }
        }
        func item(_ s: Store, _ n: Int) -> Item { s.items.first { $0.name == names[n] }! }
        func drop(_ s: Store, _ list: [Item]) { s.setView(.one); for i in list { s.finished = false; s.currentID = i.id; s.decide(.reject) }; settle(s); s.finished = true }
        func own(_ s: Store, _ list: [Item]) -> Set<String> { Set(list.flatMap { $0.files.map(\.lastPathComponent) }) }

        var asks: [Store.TrashAsk] = [], answer = true
        func make(_ name: String, _ mode: SendMode = .copy, rejects: Bool = false) -> (Store, URL) {
            let (s, f) = folder(root, real, names, home, name, mode, rejects: rejects, prepare: dress)
            s.askTrash = { asks.append($0); return answer }
            return (s, f)
        }

        // Whole photos, one question, undo.
        var (s, f) = make("Trash"); let all = bytes(f)
        ok(own(s, [item(s, 0)]) == Set(["", "_01"].map { stems[0] + $0 + ".CR3.xmp" } + [names[0], stems[0] + ".CR3", stems[0] + ".xmp"]),
           "a photo is its JPEG, RAW and every sidecar, darktable's too (\(item(s, 0).files.count) files)")
        let three = [item(s, 0), item(s, 1), item(s, 2)]
        drop(s, three); let gone = own(s, three)
        ok(gone.count == 5 + 3 + 2, "the three photos are \(gone.count) files")
        ok(bytes(f) == all, "dropping photos moves nothing")
        s.finished = false; key(s, "t"); s.trashRejects(); wait(s)
        ok(asks.isEmpty && bytes(f) == all, "while choosing, T does nothing")
        s.finished = true; answer = false; key(s, "t"); wait(s)
        let size = gone.reduce(Int64(0)) { $0 + Int64(all[$1]!.count) }
        ok(asks == [Store.TrashAsk(photos: 3, files: gone.count, bytes: size, skipped: 0)], "T on the finish screen asks once, with the exact count and size (\(asks))")
        ok(bytes(f) == all && s.items.count == 25 && !s.trashRunning, "Cancel moves nothing")
        answer = true; asks = []
        _ = s.key("t", code: 999, cmd: false, shift: false, alt: false, held: true); wait(s); ok(asks.isEmpty, "a held key never asks")
        key(s, "t"); wait(s)
        ok(asks.count == 1 && Set(all.keys).subtracting(bytes(f).keys) == gone && bytes(f).allSatisfy { all[$0.key] == $0.value }, "yes: exactly the files of the dropped photos leave, nothing else changes")
        ok(Set(ls(bin).map { ($0 as NSString).lastPathComponent }).isSuperset(of: gone), "and all of them are in the Trash, none deleted")
        ok(s.items.count == 22 && s.counts[.rejected] == 0 && !s.canTrash && s.finished && s.current != nil, "the list goes on without them")
        key(s, "z", cmd: true); wait(s)
        ok(bytes(f) == all && s.items.count == 25 && three.allSatisfy { $0.mark == .reject } && s.finished, "undo puts every file back, byte for byte, still marked as dropped")
        key(s, "z", cmd: true, shift: true); wait(s); ok(bytes(f) == all && asks.count == 1, "redo never moves files to the Trash without the question")
        key(s, "z", cmd: true); ok(three.last!.mark == .none, "undo goes on to the decisions before it")
        key(s, "z", cmd: true, shift: true)

        // From the picks panel.
        s.finished = false; s.showSend = true; s.trashRejects(); wait(s)
        ok(asks.count == 2 && s.items.count == 22, "the picks panel can do it too, with the same question")
        let left = s.items.first { $0.mark == .none }!; s.setView(.one); s.currentID = left.id; s.decide(.pick); settle(s)
        key(s, "z", cmd: true); settle(s); key(s, "z", cmd: true); wait(s)
        ok(bytes(f) == all && left.mark == .none, "undo steps back through a later pick, then the Trash")

        // Two photos that share a name: the sidecar belongs to one of them.
        let jpg = item(s, 3), png = s.items.first { $0.name == stems[3] + ".PNG" }!
        ok(own(s, [jpg, png]) == [jpg.name, png.name], "IMG.JPG and IMG.PNG with one IMG.xmp: it belongs to neither: \(jpg.files.map(\.lastPathComponent)), \(png.files.map(\.lastPathComponent))")
        for i in s.items { i.mark = .none }
        let bare = png
        drop(s, [bare]); key(s, "t"); wait(s)
        ok(Set(all.keys).subtracting(bytes(f).keys) == [bare.name], "one of them goes without it")
        key(s, "z", cmd: true); wait(s); s.putBack(); settle(s)

        // A sidecar another app writes while the folder is open travels too.
        let late = item(s, 6); drop(s, [late])
        let fresh = f.appendingPathComponent(stems[6] + ".xmp"); try! Data("from another app".utf8).write(to: fresh)
        key(s, "t"); wait(s)
        ok(!fm.fileExists(atPath: fresh.path) && !fm.fileExists(atPath: late.files[0].path), "a sidecar that appeared since goes with its photo")
        key(s, "z", cmd: true); wait(s)
        ok((try? String(contentsOf: fresh, encoding: .utf8)) == "from another app" && fm.fileExists(atPath: f.appendingPathComponent(names[6]).path), "and comes back with it")
        try! fm.removeItem(at: fresh); s.putBack(); settle(s); close(s)

        // Undo when the Trash was emptied, or a name is taken: said out loud, nothing overwritten.
        (s, f) = make("Emptied")
        let two = [item(s, 4), item(s, 5), item(s, 0)]; drop(s, two); key(s, "t"); wait(s)
        for p in ls(bin) where (p as NSString).lastPathComponent == names[4] || (p as NSString).lastPathComponent == stems[0] + ".CR3" { try! fm.removeItem(at: bin.appendingPathComponent(p)) }
        try! Data("a new file".utf8).write(to: f.appendingPathComponent(names[5]))
        key(s, "z", cmd: true); wait(s)
        ok(s.toast?.bad == true && s.toast!.text.contains("3 files could not come back") , "undo says what could not come back (\(s.toast?.text ?? "nothing"))")
        ok((try? String(contentsOf: f.appendingPathComponent(names[5]), encoding: .utf8)) == "a new file", "undo never writes over a file that took the name")
        ok(ls(bin).contains { $0.hasSuffix("/" + names[5]) }, "and that photo is still in the Trash")
        ok(s.items.contains { $0 === two[2] } && !two[2].hasRaw && two[2].files.count == 4 && !s.items.contains { $0 === two[0] || $0 === two[1] }, "what did come back is in the list, the rest is not")
        for _ in 0..<4 { key(s, "z", cmd: true); wait(s) }
        ok(s.items.allSatisfy { $0.mark == .none } && s.items.count == 23 && s.problems == 0, "earlier undos leave the missing photos alone")
        close(s); try! fm.removeItem(at: f.appendingPathComponent(names[5]))

        // One file that cannot go: the whole photo stays.
        (s, f) = make("Refused"); let was = bytes(f), usual = Engine.bin
        drop(s, [item(s, 0), item(s, 4)])
        Engine.bin = { u in
            if u.pathExtension == "CR3" { throw NSError(domain: NSCocoaErrorDomain, code: NSFeatureUnsupportedError) }
            return try usual(u)
        }
        key(s, "t"); wait(s)
        ok(Set(was.keys).subtracting(bytes(f).keys) == [names[4]] && item(s, 0).mark == .reject, "when the RAW cannot go, its JPEG and sidecars come back, the other photo goes")
        ok(s.toast?.bad == true && s.toast!.text.contains("no Trash"), "and the reason is given (\(s.toast?.text ?? "nothing"))")
        key(s, "z", cmd: true); wait(s); ok(bytes(f) == was, "undo brings back the one that went")
        Engine.bin = { _ in throw NSError(domain: NSCocoaErrorDomain, code: NSFeatureUnsupportedError) }
        s.finished = true; key(s, "t"); wait(s)
        ok(bytes(f) == was && s.items.count == 25 && s.counts[.rejected] == 2, "a disk with no Trash: nothing moves and nothing is deleted")
        Engine.bin = usual

        // Files that changed under us.
        let c = item(s, 4); try! fm.removeItem(at: c.files[0]); try! fm.copyItem(at: real.appendingPathComponent(names[9]), to: c.files[0])
        let l = item(s, 7); drop(s, [l]); try! fm.removeItem(at: l.files[0]); try! fm.createSymbolicLink(at: l.files[0], withDestinationURL: real.appendingPathComponent(names[7]))
        s.finished = true; key(s, "t"); wait(s)
        ok(fm.fileExists(atPath: c.files[0].path) && c.mark == .reject, "a different photo under the same name is left alone")
        ok((try? fm.destinationOfSymbolicLink(atPath: l.files[0].path)) != nil && fm.fileExists(atPath: real.appendingPathComponent(names[7]).path), "a link is left alone")
        close(s)

        // Dropped photos that were moved aside, and closing the folder.
        (s, f) = make("Moved", .move, rejects: true); let m0 = bytes(f), aside = URL(fileURLWithPath: f.path + " rejected")
        drop(s, [item(s, 0), item(s, 4)]); ok(ls(aside).count == 6 && ls(f).count == m0.count - 6, "dropped photos moved aside")
        key(s, "t"); wait(s)
        ok(!fm.fileExists(atPath: aside.path) && ls(f).count == m0.count - 6, "they go to the Trash from there, and the empty folder goes")
        key(s, "z", cmd: true); wait(s); ok(ls(aside).count == 6, "undo puts them back there")
        s.putBack(); settle(s); ok(bytes(f) == m0, "and Put everything back takes them home")
        drop(s, [item(s, 0), item(s, 4)]); key(s, "t"); wait(s)
        s.setView(.one); s.finished = false; s.decide(.pick); settle(s); s.putBack(); settle(s)
        ok(s.toast?.text.contains("2 dropped photos are still in the Trash") == true, "Put everything back says what is in the Trash (\(s.toast?.text ?? ""))")
        close(s); s = Store(home: home); s.askTrash = { asks.append($0); return answer }; open(s, f); settle(s)
        ok(s.stage == .cull && s.items.count == 23 && s.toast?.bad != true, "opened again: the photos in the Trash are not called missing")
        close(s)
        // Closing at once waits for the files.
        (s, f) = make("Close Trash"); drop(s, [item(s, 0), item(s, 1)])
        Engine.bin = { u in Thread.sleep(forTimeInterval: 0.05); return try usual(u) }
        s.trashRejects(); while s.items.count == 25 { spin(0.005) }
        ok(s.trashRunning && s.pending > 0, "closing while files are on their way"); key(s, "z", cmd: true)
        ok(s.lastAction == "Files are still on their way", "undo waits for them (\(s.lastAction))")
        close(s); Engine.bin = usual
        s = Store(home: home); open(s, f); ok(s.items.count == 23 && ls(f).filter { $0.hasPrefix(stems[0]) || $0.hasPrefix(stems[1]) }.isEmpty, "Sift waits until both photos are in the Trash whole")
        close(s)

        // Every photo dropped.
        (s, f) = make("Every"); let e0 = bytes(f); drop(s, s.items); key(s, "t"); wait(s)
        ok(ls(f) == [stems[3] + ".xmp"] && s.items.isEmpty && s.finished, "all dropped: only the XMP file two photos shared is left (\(s.toast?.text ?? ""))")
        key(s, "z", cmd: true); wait(s); ok(bytes(f) == e0 && s.items.count == 25, "and undo brings back all \(e0.count) files"); close(s)

        // Never from a card, a locked folder, or behind the screen's back.
        asks = []
        (s, f) = make("Locked"); close(s); let k0 = bytes(f); chmod(f.path, 0o555)
        s = Store(home: home); s.askTrash = { asks.append($0); return true }; open(s, f)
        ok(s.copyOnly && !s.canTrash, "a folder that can only be copied from: not offered")
        drop(s, [s.items[0]]); s.showSend = true; key(s, "t"); s.trashRejects(); wait(s); chmod(f.path, 0o755)
        ok(asks.isEmpty && bytes(f) == k0, "and asking for it anyway does nothing"); close(s)
        let real0 = Engine.protected; Engine.protected = { _ in true }
        (s, f) = make("Card"); let c0 = bytes(f); drop(s, [item(s, 0)]); s.showSend = true; s.finished = true; key(s, "t"); wait(s)
        ok(bytes(f) == c0 && s.items.count == 25 && s.toast?.text.contains("camera card") == true, "the file code refuses a card by itself, whatever the screen thinks (\(s.toast?.text ?? ""))")
        Engine.protected = real0; close(s)
        if let i = CommandLine.arguments.firstIndex(of: "--selftest"), CommandLine.arguments.count > i + 3 {
            let card = URL(fileURLWithPath: CommandLine.arguments[i + 3]), cb = bytes(card)
            let k = Store(home: home); k.askTrash = { asks.append($0); return true }; asks = []; open(k, card); if k.stage == .setup { k.start() }
            drop(k, [k.items[0]]); let offered = k.canTrash; k.showSend = true; k.finished = true; key(k, "t"); k.trashRejects(); wait(k)
            ok(!offered && asks.isEmpty && bytes(card) == cb && Engine.protected(card), "a real mounted card: not offered, not asked, byte for byte the same")
            ok((try? Engine.trash(k.items[0].held)) == nil && bytes(card) == cb, "and the file code refuses it")
            close(k)
        }

        // The real macOS Trash, on a disk of its own so their is not used.
        if let disk {
            var went: [String] = []; Engine.bin = { u in let to = try Engine.systemBin(u); went.append(to?.path ?? "unknown"); return to }
            let f = disk.appendingPathComponent("Shoot"); try! fm.createDirectory(at: f, withIntermediateDirectories: true)
            for n in names.prefix(3) { try! fm.copyItem(at: real.appendingPathComponent(n), to: f.appendingPathComponent(n)) }
            try! Data("raw".utf8).write(to: f.appendingPathComponent(stems[0] + ".CR3"))
            let k = Store(home: home); k.askTrash = { _ in true }; open(k, f); if k.stage == .setup { k.start() }
            let b0 = bytes(f); drop(k, [k.items[0]]); key(k, "t"); wait(k)
            ok(ls(f).count == 2 && k.items.count == 2 && went.count == 2 && went.allSatisfy { $0.contains("/.Trashes/") && fm.fileExists(atPath: $0) },
               "real Trash: JPEG and RAW are in the disk's own Trash (\(went.map { ($0 as NSString).pathComponents.suffix(3).joined(separator: "/") }))")
            key(k, "z", cmd: true); wait(k); ok(bytes(f) == b0 && k.items.count == 3, "real Trash: undo brings both back, byte for byte (\(k.toast?.text ?? ""))")
            close(k); Engine.bin = usual
        }

        // On the real finish screen.
        (s, f) = make("Panel"); drop(s, [item(s, 0)]); s.showSend = false
        ok(s.trashWord == "Move 1 dropped photo to Trash…", "the button says how many (\(s.trashWord))"); close(s)
    }
}
