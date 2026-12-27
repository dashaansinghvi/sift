import AppKit
import SwiftUI

/// Every way Sift has been seen to die, or to seem to, one test each. SIFT_CASE=strip runs one alone: with the old code that one ends the test itself.
extension SelfTest {
    static func crashTests(_ root: URL, _ real: URL, _ names: [String], _ home: URL) {
        let fm = FileManager.default, only = ProcessInfo.processInfo.environment["SIFT_CASE"]
        func test(_ name: String, _ go: (URL) -> Void) { if only == nil || only == name { let d = root.appendingPathComponent(name); try! fm.createDirectory(at: d, withIntermediateDirectories: true); go(d) } }
        func part(_ what: String) -> Bool { ProcessInfo.processInfo.environment["SIFT_ONLY"].map { what.hasPrefix($0) } ?? true }
        func shoot(_ dir: URL, _ moments: [Int]) -> URL {
            var t = Stress.start, k = 0; try! fm.createDirectory(at: dir, withIntermediateDirectories: true)
            for n in moments { for _ in 0..<n { try! Stress.jpeg(date: t).write(to: dir.appendingPathComponent(String(format: "IMG_%04d.JPG", k))); k += 1; t += 1 }; t += 30 }
            return dir
        }
        func ready(_ name: String, _ f: URL) -> Store { let s = Store(home: home.appendingPathComponent(name)); s.askTrash = { _ in true }; s.askRestored = { _ in false }; open(s, f); if s.stage == .setup { s.start() }; return s }
        func look(_ t: Double = 0.03) { let e = Date().addingTimeInterval(t); repeat { Stress.draw(); Stress.spin(0.004) } while Date() < e }

        // The strip asked the list for a neighbour that was no longer there. It takes a folder longer than the strip and two keys so close together
        // that the second one comes before the strip has scrolled for the first, as when Sift is busy for a moment.
        test("strip") { d in
            func mark(_ s: Store, _ r: Range<Int>, _ m: Mark) { for i in s.visible[r] { i.mark = m }; s.recompute() }
            for (what, one, two) in [
                ("C from All, then Left, with most of the folder decided", { (s: Store) in mark(s, 0..<90, .reject); s.setView(.grid); look(); key(s, "c") }, { (s: Store) in key(s, "u", ctrl: true) }),
                ("Tab for the bars, then Kept, with one photo kept near the end", { s in mark(s, 110..<111, .pick); s.barsHidden = true; look(); press(s, 48) }, { s in key(s, "p", ctrl: true) }),
                ("Left, then ⏎ until nothing is left", { s in mark(s, 40..<118, .reject); s.currentID = s.visible.last!.id; look(); key(s, "u", ctrl: true) }, { s in for i in s.visible.dropLast() { i.mark = .reject }; s.currentID = s.visible.last!.id; press(s, 36) }),
                ("Dropped, then All, then Kept", { s in mark(s, 60..<118, .reject); mark(s, 118..<119, .pick); look(); key(s, "x", ctrl: true); look(); key(s, "a", ctrl: true) }, { s in key(s, "p", ctrl: true) }),
                ("Left, then everything else", { s in mark(s, 0..<30, .pick); look(); key(s, "p", ctrl: true); look(); key(s, "u", ctrl: true) }, { s in key(s, "5", ctrl: true); s.currentID = nil }),
                ("the folder closed while the strip comes in", { s in s.setView(.grid); look(); key(s, "c") }, { s in s.closeSession() })
            ] as [(String, (Store) -> Void, (Store) -> Void)] where part(what) {
                let f = shoot(d.appendingPathComponent(UUID().uuidString), Array(repeating: 3, count: 40)); var left = 0
                // Whether the second key wins that race is up to the moment, so each is tried eight times.
                for k in 0..<8 {
                    let s = ready(UUID().uuidString, f); s.barsHidden = false; s.setView(.side); Stress.show(s); look(0.01)
                    one(s); Stress.draw(); if k % 2 == 1 { RunLoop.main.perform { two(s) } } else { two(s) }
                    Stress.spin(0.02); look(0.03); settle(s); left = s.visible.count; s.closeSession(); look(0.01); Stress.window.contentView = nil
                }
                ok(true, "strip: still here after \(what) (\(left) shown)")
            }
        }
        // Camera data no camera should write, but some files have: 0 seconds, no number at all, far too much.
        test("info") { d in
            for (k, v) in [(0, 1), (0, 0), (1, 0), (UInt32.max, 1), (1, UInt32.max)].enumerated() {
                let u = d.appendingPathComponent("ODD_\(k).JPG"); try! Stress.jpeg(exposure: v, f: v, focal: v).write(to: u)
                let m = Scanner.scan(d, skip: []) { _, _ in }.items.first { $0.name == u.lastPathComponent }!
                let (l, _) = InfoModel.read(u, .photo, [u], m.meta), shutter = l.first { $0.id == "Shutter" }?.value
                ok(l.contains { $0.id == "Size" } && m.cameraData.count >= 1 && (v.0 != 0 && v.1 != 0) == (shutter != nil), "info: a shutter time of \(v.0)/\(v.1) can be looked at (\(shutter ?? "not shown"))")
            }
        }
        // Manual lenses can report zero for either or both lens values.
        test("lens") { d in
            let u = d.appendingPathComponent("LENS.JPG")
            try! Stress.jpeg().write(to: u)
            for (f, focal, aperture, length) in [
                (0.0 as Double?, 0.0 as Double?, nil as String?, nil as String?),
                (0.0, 50.0, nil, "50 mm"),
                (2.8, 0.0, "f/2.8", nil),
                (2.8, 50.0, "f/2.8", "50 mm"),
                (nil, nil, nil, nil)
            ] {
                var m = Meta(date: Date()); m.f = f; m.focal = focal
                let item = Item(id: "lens", files: [u], kind: .photo, meta: m, stamp: "")
                let (lines, _) = InfoModel.read(u, .photo, [u], m)
                let camera = item.cameraData
                ok(camera.filter { $0.hasPrefix("f/") } == [aperture].compactMap { $0 }
                   && camera.filter { $0.hasSuffix(" mm") } == [length].compactMap { $0 },
                   "lens: camera line for \(String(describing: f)) and \(String(describing: focal))")
                ok(lines.first { $0.id == "Aperture" }?.value == aperture
                   && lines.first { $0.id == "Focal length" }?.value == length,
                   "lens: info rows for \(String(describing: f)) and \(String(describing: focal))")
            }
        }
        // Exposure, focus and histogram read the pixels of a drawing: it has to live until the last one is read.
        test("pixels") { d in
            let img = CGImageSourceCreateImageAtIndex(CGImageSourceCreateWithData(Stress.jpeg(1800, 1200) as CFData, nil)!, 0, nil)!
            let first = Pixels.histogram(img)!; var same = true
            DispatchQueue.concurrentPerform(iterations: 40) { _ in
                let h = Pixels.histogram(img)!, o = Pixels.make(img, true, true)
                if h.r != first.r || h.b != first.b || o == nil { same = false }
            }
            ok(same, "pixels: the same picture gives the same histogram forty times, on many threads")
        }
        // A saved session with a photo that has no file, or a delivery of nothing: a disk error or another app can do that.
        test("session") { d in
            let f = shoot(d.appendingPathComponent("Shoot"), [2, 2, 2]), h = home.appendingPathComponent("session")
            var s = ready("session", f); for _ in 0..<2 { press(s, 36) }; settle(s); s.saveNow(); s.closeSession(); look()
            let u = try! fm.contentsOfDirectory(at: h.appendingPathComponent("sessions"), includingPropertiesForKeys: nil)[0], good = try! Data(contentsOf: u)
            for (what, wrong) in [("a photo without files", { (o: inout SessionFile) in let k = o.records.keys.sorted()[0]; o.records[k]!.files = [] }),
                                  ("a photo that is not here and has no files", { o in var r = o.records.values.first!; r.files = []; o.records["gone.JPG"] = r }),
                                  ("a photo that is only a sidecar", { o in let k = o.records.keys.sorted()[0]; o.records[k]!.files = ["/x/IMG.xmp"] }),
                                  ("a move of no files", { o in for k in o.records.keys { o.records[k]!.sent = Delivery(mode: .move, folder: f.path + " picks", files: []) } })] as [(String, (inout SessionFile) -> Void)] {
                var o = try! JSONDecoder().decode(SessionFile.self, from: good); wrong(&o); try! JSONEncoder().encode(o).write(to: u)
                s = ready("session", f); settle(s)
                ok(s.stage == .cull && s.items.count == 6 && s.items.filter { $0.mark != .none }.count >= 3, "session, \(what): the folder opens, with the other marks (\(s.items.filter { $0.mark != .none }.count) of 4)")
                s.closeSession(); look()
            }
            var rated = try! JSONDecoder().decode(SessionFile.self, from: good)
            let ids = rated.records.keys.sorted()
            for (id, stars) in zip(ids, [-5, 3, 99]) { rated.records[id]!.stars = stars }
            try! JSONEncoder().encode(rated).write(to: u)
            s = ready("session", f); settle(s)
            let stars = Dictionary(uniqueKeysWithValues: s.items.map { ($0.id, $0.stars) })
            ok(stars[ids[0]] == 0 && stars[ids[1]] == 3 && stars[ids[2]] == 5, "session: stars stay in range without changing a valid rating")
            s.closeSession(); look()
            for (what, data) in [("cut off", good.prefix(good.count / 2)), ("empty", Data())] {
                try! data.write(to: u); s = Store(home: h); s.askRestored = { _ in false }; open(s, f); ok(s.items.count == 6, "session, \(what): the folder opens"); s.closeSession(); look()
            }
        }
        // Sift is stopped without being quit. The next start brings the folder back, and a folder that is the reason is not opened again and again.
        test("rescue") { d in
            let f = shoot(d.appendingPathComponent("Shoot"), [2, 2, 2]), h = home.appendingPathComponent("rescue"), trust = Store.trust; Store.trust = 0.3; defer { Store.trust = trust }
            func start(_ wait: Double = 0) -> Store { let s = Store(home: h); s.askRestored = { _ in ok(false, "rescue: no question at the start"); return false }; var done = false; s.rescue { done = true }; while !done { spin(0.02) }; if wait > 0 { spin(wait) }; return s }
            var s = start(); ok(s.stage == .welcome && s.toast == nil, "rescue: the first start says nothing")
            ok(Store.rescueMessage("Camera Card", saved: false) == "Sift stopped unexpectedly. This is Camera Card.", "rescue: the card name is shown at setup")
            UserDefaults.standard.set(false, forKey: "startedOnce")
            open(s, f); let fresh = ls(d)
            let setup = start()
            ok(setup.stage == .setup && setup.toast?.text == "Sift stopped unexpectedly. This is Shoot." && ls(d) == fresh, "rescue: setup has no saved session (\(setup.toast?.text ?? "nothing"))")
            setup.quitting()
            s = ready("rescue", f); s.setView(.one); press(s, 126); press(s, 126); settle(s); s.saveNow(); let at = s.currentID, was = ls(d)
            // From here on `s` is left as it is, as if the app had been stopped.
            var n = start(0.6)
            ok(n.stage == .cull && n.source.path == f.path && n.currentID == at && n.counts[.picked] == 2, "rescue: after a stop the folder is back at the same photo, with its 2 picks (\(n.stage), \(n.counts[.picked] ?? -1))")
            ok(n.toast?.text == "Sift stopped unexpectedly. This is Shoot as it was last saved." && ls(d) == was, "rescue: one line says so, and no file has moved (\(n.toast?.text ?? "nothing"))")
            n = start(); ok(n.stage == .cull, "rescue: stopped again much later, it comes back again")
            n = start(); ok(n.stage == .welcome && n.toast?.text == "Sift stopped unexpectedly while it opened Shoot.", "rescue: stopped at once after coming back, it is only named (\(n.toast?.text ?? "nothing"))")
            n = start(); ok(n.stage == .welcome && n.toast == nil, "rescue: and that is said once")
            n = ready("rescue", f); n.quitting(); n = start(); ok(n.stage == .welcome && n.toast == nil, "rescue: after a normal quit nothing is said or opened")
            n = ready("rescue", f); n.closeSession(); look(); n = start(); ok(n.stage == .welcome && n.toast == nil, "rescue: nor after the folder was closed")
            n = ready("rescue", f); let away = d.appendingPathComponent("Away"); try! fm.moveItem(at: f, to: away)
            n = start(); ok(n.stage == .welcome && n.toast?.text == "Sift stopped unexpectedly. Shoot is not there now.", "rescue: the folder is gone or its disk is out (\(n.toast?.text ?? "nothing"))"); try! fm.moveItem(at: away, to: f)
            // Stopped while it was opening: the note is there, but not settled.
            n = Store(home: h); n.open(f); let m = start(); ok(m.stage == .welcome && m.toast?.text.contains("while it opened") == true, "rescue: a folder that stops Sift while it opens is not opened by itself"); while n.stage == .scanning { spin(0.02) }; n.quitting()
            // Another folder is opened from Finder at the start: that one counts.
            n = ready("rescue", f); let g = shoot(d.appendingPathComponent("Other"), [1, 1]); let k = Store(home: h); k.askRestored = { _ in false }; k.open(g); k.rescue(); while k.stage == .scanning { spin(0.02) }
            ok(k.source.path == g.path && k.toast?.text.contains("stopped") != true, "rescue: a folder opened from Finder at the start comes first, and nothing is said about a stop (\(k.toast?.text ?? "nothing"))"); k.quitting()
            // Stopped before a pick was sent: it comes back as a pick, but Sift copies nothing by itself.
            let late = shoot(d.appendingPathComponent("Late"), [2, 2]); n = ready("rescue", late); n.visible[1].mark = .pick; n.recompute(); n.saveNow(); let before = ls(d)
            let m2 = start(0.6); settle(m2); ok(m2.stage == .cull && m2.source.path == late.path && m2.counts[.picked] == 1 && ls(d) == before, "rescue: a pick that was not sent yet is still a pick, and nothing is copied by itself"); m2.quitting()
            // The app itself: what it does at the start and at a quit.
            n = ready("rescue", f); setenv("SIFT_HOME", h.path, 1); _ = NSApplication.shared; _ = NSApp.setActivationPolicy(.prohibited)
            let app = AppDelegate(), x = Notification(name: Notification.Name("test")); app.applicationDidFinishLaunching(x)
            while app.store.stage != .cull { spin(0.02) }; ok(app.store.source.path == f.path && app.store.toast != nil, "rescue: the app asks for it when it starts")
            ok(app.applicationShouldTerminate(NSApp) == .terminateNow, "rescue: a quit goes through"); app.applicationWillTerminate(x)
            n = start(); ok(n.stage == .welcome && n.toast == nil, "rescue: and after it nothing is brought back")
        }
        // The window must not wait for a video file. A pipe stands in for a card that is slow to answer.
        test("video") { d in
            try! Stress.jpeg().write(to: d.appendingPathComponent("IMG_1.JPG")); let u = d.appendingPathComponent("SLOW.mov"), v = VideoModel(); v.muted = true
            if let c = ProcessInfo.processInfo.environment["SIFT_VIDEO"] { try! fm.copyItem(at: URL(fileURLWithPath: c), to: u) } else { try! Data("no video".utf8).write(to: u) }
            let i = Item(id: "SLOW.mov", files: [u], kind: .video, meta: Meta(date: Date()), stamp: ""); var worst = 0.0
            for k in 0..<20 { let t = Date(); v.show(Item(id: "\(k)", files: i.files, kind: .video, meta: i.meta, stamp: "")); worst = max(worst, k == 0 ? 0 : Date().timeIntervalSince(t)); spin(0.02) }; v.stop()
            ok(worst < 0.1, String(format: "video: switching videos holds the window for %.1f ms at most", worst * 1000))
        }
        // Whole pictures, on a Mac with 4 GB: 17 million dots are 68 MB each.
        test("memory") { d in
            guard let big = ProcessInfo.processInfo.environment["SIFT_BIG"] else { return }
            let l = Loader(memory: 4 << 30); var got = 0
            let all = (0..<6).map { k -> Item in let u = d.appendingPathComponent("B\(k).jpg"); try! fm.copyItem(at: URL(fileURLWithPath: big), to: u); return Item(id: "B\(k)", files: [u], kind: .photo, meta: Meta(date: Date()), stamp: "") }
            for i in all { l.load(i, .full) { if $0 != nil { got += 1 } } }; while got < 6 { spin(0.05) }
            let held = all.compactMap { l.cached($0, .full) }.reduce(0) { $0 + $1.bytesPerRow * $1.height } >> 20
            ok(got == 6 && held <= 256 && held > 0, "memory: six whole pictures were shown, \(held) MB of them are held on to")
        }
        // The files for the Trash are counted while the user already opens the next folder. For the thread checker: swiftc -sanitize=thread.
        test("threads") { d in
            let a = shoot(d.appendingPathComponent("A"), [3, 3, 3, 3]), b = shoot(d.appendingPathComponent("B"), [2, 2]), s = ready("threads", a); s.askTrash = { _ in false }
            for _ in 0..<12 {
                while s.items.count != 12 { open(s, a) }; for i in s.items { i.mark = .reject }; s.recompute(); s.finished = true; s.trashRejects()
                open(s, b); if s.stage == .setup { s.start() }; Stress.spin(0.002)
            }
            settle(s); ok(s.items.count == 4 && s.stage == .cull, "threads: twelve times to another folder while the Trash was being asked for")
        }
    }
}
