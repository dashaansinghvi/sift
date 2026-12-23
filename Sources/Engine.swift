import Foundation

/// Sends photos where they belong and brings them back. Rules it never breaks:
/// 1. Nothing is overwritten or deleted (Disk.swift). Move works inside one disk only, as a rename.
/// 2. A copy the user takes back goes to the Bin, and only while it holds the same as its original, to the byte. Anything else stays and the user is told.
/// 3. A file shows up in the destination only when it is complete. 4. A half-done step is rolled back; what could not go back stays written down.
/// 5. A photo travels with the sidecars that are its own and no others (Family.swift).
/// 6. Originals go to the Trash only when the user asks for it and says yes, all files of a photo together, each one checked just before.
enum Engine {
    static var protected: (URL) -> Bool { get { Disk.protected } set { Disk.protected = newValue } }
    static var bin: (URL) throws -> URL? { get { Disk.bin } set { Disk.bin = newValue } }
    static var systemBin: (URL) throws -> URL? { Disk.systemBin }
    static func hasDCIM(_ volume: URL) -> Bool { Disk.hasDCIM(volume) }
    static func sameDisk(_ a: URL, _ b: URL) -> Bool { Disk.sameDisk(a, b) }
    /// For the self-test: called between two files of one photo.
    static var halfway: (() -> Void)?
    static func info(_ path: String) -> Disk.Print? { Disk.look(path) }

    /// One photo while it is being worked on: what the screen gets back.
    struct Settled {
        var sent: Delivery?
        var error: Error? = nil
        var files: [URL]
        var prints: [String: Disk.Print]    // its photos and videos as they were when the folder was opened, by path
        var said: [String] = []             // files that were left where they are, and why
    }

    /// Brings a photo from where it is to where the user wants it. `again`: something was wrong, so look at every file.
    static func settle(files: [URL], prints: [String: Disk.Print] = [:], have: Delivery?, want: Want?, again: Bool = false) -> Settled {
        var s = Settled(sent: have, files: files, prints: prints)
        do {
            if let h = have {
                if let want, h.goes(want) {
                    // Only what is missing goes again, unless the photo itself is.
                    let missing = again ? h.missing(files) : [], main = h.file(files[0])
                    if !again || main != nil && !missing.contains(files[0]) {
                        if !missing.isEmpty { try fill(&s, missing, next: URL(fileURLWithPath: main!.to)) }
                        return s
                    }
                }
                try undo(&s, again: again)
            }
            if let want { try send(&s, want) }
        } catch { s.error = error }
        return s
    }

    private static func send(_ s: inout Settled, _ w: Want) throws {
        let media = Family.media(s.files), dir = URL(fileURLWithPath: w.folder), home = media[0].deletingLastPathComponent()
        if w.mode == .move, !Disk.sameDisk(home, dir) { throw Disk.OtherDisk() }
        try Disk.folder(dir)
        let near = try clear(media), family = near.sidecars(of: media.map(\.lastPathComponent)), own = family.own.map { home.appendingPathComponent($0) }
        let files = media + own
        // One shared suffix keeps a RAW and its JPG under the same name.
        let stem = Family.stem(media[0].lastPathComponent)
        var n = 1, names: [String] = [], adopt: Set<Int> = []
        while true {
            names = files.map { f in
                let name = f.lastPathComponent
                // The number goes after the shared name, so "IMG_1.CR3.xmp" still belongs to its photo.
                return n == 1 ? name : renamed(name, stem, "\(stem) \(n)") ?? "\(Family.stem(name)) \(n).\(f.pathExtension)"
            }
            adopt = []
            var clash = false
            for (i, name) in names.enumerated() {
                let t = dir.appendingPathComponent(name).path
                guard Disk.there(t) else { continue }
                if w.mode == .copy, Disk.same(t, files[i].path) { adopt.insert(i) } else { clash = true; break }
            }
            // A moved photo must not land next to someone else's sidecar, or it would take that along later.
            if !clash, w.mode == .move {
                let ours = Array(names.prefix(media.count)), near = Family(folder: dir, stem: Family.stem(names[0]), adding: ours), there = near.sidecars(of: ours)
                clash = !there.own.isEmpty || !there.shared.isEmpty || !own.isEmpty && !near.rivals(of: ours, Array(names.dropFirst(media.count))).isEmpty
            }
            if !clash { break }
            n += 1
        }
        var done: [SentFile] = []
        do {
            for (i, src) in files.enumerated() {
                let to = dir.appendingPathComponent(names[i]); if i > 0 { halfway?() }
                guard let before = Disk.look(src.path) else { throw EngineError(text: "\(src.lastPathComponent) is not where it was") }
                if adopt.contains(i) {} else if w.mode == .move { try Disk.rename(src, to: to) } else { try deliver(src, to) }
                done.append(sent(src, to, before, s, adopted: adopt.contains(i), odd: i < media.count))
            }
        } catch {
            guard !done.isEmpty else { s.sent = nil; throw error }
            s.sent = Delivery(mode: w.mode, folder: w.folder, files: done)
            do { try undo(&s) } catch let e {
                // The way back is closed too: what is out stays written down, and the user hears both reasons.
                throw EngineError(text: "\(Problem(error).text(destination: dir, count: 1)) \(e.localizedDescription)")
            }
            throw error
        }
        s.sent = Delivery(mode: w.mode, folder: w.folder, files: done, time: w.mode == .copy ? Date().timeIntervalSince1970 : nil)
        s.files = files
        for x in family.shared { s.said.append("\(x) \(w.mode == .copy ? "was not copied" : "stays where it is"): \(near.why(x))") }
    }
    /// What is known about the names around these photos. Stops when the folder has one of their names twice.
    private static func clear(_ media: [URL]) throws -> Family {
        let f = Family.of(media); if let n = f.twice(media.map(\.lastPathComponent)) { throw Disk.mixed(n) }; return f
    }
    /// The name a file gets when its photo goes from the name `a` to `b`: "IMG_1.CR3.xmp" goes along from "IMG_1" to "IMG_1 2", and back the same way.
    /// Whatever its capitals and accents are, it keeps them. Nil when it does not have the name of the photo. The only place that makes such a name.
    static func renamed(_ n: String, _ a: String, _ b: String) -> String? {
        let l = Family.low(a), m = Family.low(b); guard Family.low(n).hasPrefix(l) else { return nil }
        let rest = String(n.dropFirst(a.count))
        if m.hasPrefix(l) { return String(n.prefix(a.count)) + String(b.dropFirst(a.count)) + rest }
        return (l.hasPrefix(m) ? String(n.prefix(b.count)) : b) + rest
    }
    private static func deliver(_ src: URL, _ to: URL) throws { _ = try Disk.place(Disk.copy(src, into: to.deletingLastPathComponent(), name: to.lastPathComponent), as: to) }
    private static func sent(_ src: URL, _ to: URL, _ before: Disk.Print, _ s: Settled, adopted: Bool, odd media: Bool) -> SentFile {
        let after = Disk.look(to.path) ?? before
        return SentFile(from: src.path, to: to.path, size: after.size, mtime: after.mtime, adopted: adopted,
                        changed: media && s.prints[src.path] != before ? true : nil)
    }
    /// Only some files of a photo are missing in the picks: those go again, next to the ones that are there and under the same name.
    private static func fill(_ s: inout Settled, _ missing: [URL], next: URL) throws {
        let base = Family.stem(next.lastPathComponent), stem = Family.stem(s.files[0].lastPathComponent), copy = s.sent!.mode == .copy
        _ = try clear(Family.media(missing))
        for u in missing {
            let n = u.lastPathComponent, to = next.deletingLastPathComponent().appendingPathComponent(renamed(n, stem, base) ?? n), old = s.sent!.file(u)
            var new: SentFile?
            if let before = Disk.look(u.path) {
                let adopt = copy && Disk.there(to.path) && Disk.same(to.path, u.path)
                if !adopt { if copy { try deliver(u, to) } else { try Disk.rename(u, to: to) } }
                new = sent(u, to, before, s, adopted: adopt, odd: !Family.isSidecar(n))
            } else { s.said.append("\(to.lastPathComponent) is no longer where \(Brand.name) put it"); s.files.removeAll { $0 == u } }     // the user has been told, it is not ours any more
            s.sent!.files.removeAll { $0 == old }; if let new { s.sent!.files.append(new) }
        }
    }

    /// Takes a delivery back. When it stops, `s.sent` holds what is still out.
    /// `again`: the user has been told that a file is nowhere, so it is let go.
    private static func undo(_ s: inout Settled, again: Bool = false) throws {
        guard let d = s.sent, let main = d.files.first else { return }
        let folder = URL(fileURLWithPath: d.folder), word = folder.lastPathComponent
        func name(_ p: String) -> String { (p as NSString).lastPathComponent }
        func done(_ f: SentFile) { s.sent!.files.removeAll { $0 == f } }
        switch d.mode {
        case .copy:
            // Check everything first so we never stop half way.
            for f in d.files where !f.adopted && !Family.isSidecar(f.to) && Disk.there(f.to) && !Disk.there(f.from) {
                throw EngineError(text: "The original of \(name(f.to)) is gone, so its copy stays")
            }
            for f in d.files {
                if !f.adopted, let now = Disk.look(f.to) {
                    if Disk.same(f.to, f.from) {
                        do { try Disk.trash(URL(fileURLWithPath: f.to), looking: now, link: true) }
                        catch where Disk.noTrash(error) { s.said.append("\(name(f.to)) stays in \(word): that disk has no Trash") }
                    } else {
                        s.said.append("\(name(f.to)) stays in \(word): " + (!Disk.there(f.from) ? "its original is gone" : !Disk.readable(f.from) ? "\(Brand.name) can't read the original" : "it is not the same as the original any more"))
                    }
                }
                done(f)
            }
        case .move:
            var home: Set<String> = []
            for f in d.files {
                if Disk.there(f.from) {
                    if Disk.there(f.to), !Disk.same(f.to, f.from) { throw EngineError(text: "\(name(f.to)) can't go back: that name is taken in the first folder") }
                    home.insert(f.to.exact)
                } else if !Disk.there(f.to) {
                    if !Family.isSidecar(f.to) {
                        guard again else { throw EngineError(text: "\(name(f.to)) was moved or renamed outside \(Brand.name)") }
                        s.said.append("\(name(f.to)) is no longer where \(Brand.name) put it")
                    }
                    home.insert(f.to.exact)       // nowhere: it is not ours any more
                }
            }
            // Sidecars other apps have put next to it since go home too, when they can only be its own.
            var all = d.files
            let media = d.files.filter { !Family.isSidecar($0.to) }.map { URL(fileURLWithPath: $0.to) }, family = try clear(media), near = family.sidecars(of: media.map(\.lastPathComponent))
            for x in near.own {
                let to = folder.appendingPathComponent(x).path
                guard !all.contains(where: { $0.to.exact == to.exact }), let from = homeName(x, main), let i = Disk.look(to) else { continue }
                if Disk.there(from) { s.said.append("\(x) stays in \(word): that name is taken in the first folder"); continue }
                all.append(SentFile(from: from, to: to, size: i.size, mtime: i.mtime, adopted: false))
            }
            for f in all {
                let to = URL(fileURLWithPath: f.to), from = URL(fileURLWithPath: f.from), back = from.deletingLastPathComponent()
                guard !home.contains(f.to.exact), let now = Disk.look(f.to) else { done(f); continue }
                let still = f.changed != true && now == Disk.Print(size: f.size, mtime: f.mtime)
                if Family.isSidecar(f.to), !still, near.shared.contains(name(f.to)) { s.said.append("\(name(f.to)) stays in \(word): \(family.why(name(f.to)))"); done(f); continue }
                do {
                    try Disk.folder(back)
                    do { try Disk.rename(to, to: from) }
                    catch is Disk.OtherDisk {     // moved by an older version. Nothing is deleted there.
                        _ = try Disk.place(Disk.copy(to, into: back, name: from.lastPathComponent, exact: true), as: from)
                        s.said.append("\(name(f.to)) is back, and a copy stays in \(word) on the other disk")
                    }
                } catch {
                    switch Problem(error) {
                    case .full: throw EngineError(text: "Not enough space on \(Store.volumeName(back)), so \(name(f.to)) stays in \(word).")
                    case .unwritable: throw EngineError(text: "\(Brand.name) can't write to \(back.lastPathComponent), so \(name(f.to)) stays in \(word).")
                    default: throw error
                    }
                }
                done(f)
                if !Family.isSidecar(f.to) { s.prints[f.from] = still ? Disk.look(f.from) : .changed }
                else if !s.files.contains(where: { $0.path.exact == f.from.exact }) { s.files.append(from) }
            }
        }
        s.sent = nil
        Disk.prune(d.folder)
    }
    /// The name a file next to a moved photo would have at home: "IMG_1 2.xmp" there is "IMG_1.xmp" here.
    static func homeName(_ n: String, _ main: SentFile) -> String? {
        let from = URL(fileURLWithPath: main.from), a = Family.stem((main.to as NSString).lastPathComponent)
        return renamed(n, a, Family.stem(from.lastPathComponent)).map { from.deletingLastPathComponent().appendingPathComponent($0).path }
    }

    // MARK: the Trash

    /// A file and how it has to look when its turn comes.
    struct Held: Equatable { var url: URL, print: Disk.Print }

    /// The photo's own files, and the sidecars that are there now and can only be its own.
    static func bundle(_ media: [Held]) -> [Held] {
        guard let m = media.first else { return [] }
        let dir = m.url.deletingLastPathComponent(), urls = media.map(\.url)
        return media + Family.of(urls).sidecars(of: urls.map(\.lastPathComponent)).own.compactMap { n in
            let u = dir.appendingPathComponent(n); return Disk.look(u.path).map { Held(url: u, print: $0) }
        }
    }
    /// Puts all files of one photo in the Trash, or none of them. There is no other way out: nothing here deletes for good.
    static func trash(_ files: [Held]) throws -> [Binned] {
        for f in files {
            try Disk.door(f.url)
            guard let i = Disk.look(f.url.path) else { throw EngineError(text: "\(f.url.lastPathComponent) is not where it was") }
            guard Disk.plain(f.url.path) else { throw EngineError(text: "\(f.url.lastPathComponent) is a link, so it was left alone") }
            if let s = Disk.stuck(f.url) { throw s }
            if i != f.print { throw EngineError(text: "\(f.url.lastPathComponent) has changed since \(Brand.name) opened this folder") }
        }
        let media = Family.media(files.map(\.url)), own = try clear(media).sidecars(of: media.map(\.lastPathComponent)).own
        for f in files where Family.isSidecar(f.url.lastPathComponent) && !own.contains(f.url.lastPathComponent) {
            throw EngineError(text: "\(f.url.lastPathComponent) could belong to another photo by now")
        }
        var done: [Binned] = []
        for f in files {
            do { done.append(try Disk.trash(f.url, looking: f.print)) }
            catch {
                let stuck = untrash(done, whole: true).left
                throw EngineError(text: "\(f.url.lastPathComponent) can't go to the Trash: \(Disk.noTrash(error) ? "this disk has no Trash" : error.localizedDescription)"
                    + (stuck.isEmpty ? "" : ". Still in the Trash: \(stuck.map(\.name).joined(separator: ", "))"))
            }
        }
        return done
    }
    /// Takes files back out of the Trash, each to its old place. Never over another file, and never a different file with the same name.
    /// A sidecar comes back only with its photo, and not next to a stranger that has its photo's name now. `whole`: a step is being rolled back.
    static func untrash(_ files: [Binned], whole: Bool = false) -> (back: [Binned], left: [(name: String, why: String)]) {
        var back: [Binned] = [], left: [(String, String)] = []
        let side = files.filter { Family.isSidecar($0.from) }, media = files.filter { !Family.isSidecar($0.from) }
        for f in media + side {
            let from = URL(fileURLWithPath: f.from), name = from.lastPathComponent
            guard let to = f.to, let now = Disk.look(to), now.size == f.size, abs(now.mtime - f.mtime) < 0.001 else { left.append((name, "is not in the Trash any more")); continue }
            if Disk.there(f.from) { left.append((name, "is still in the Trash: its old name is taken")); continue }
            if !whole, Family.isSidecar(name) {
                let here = Set(back.map { ($0.from as NSString).lastPathComponent.exact }), dir = from.deletingLastPathComponent()
                if here.isEmpty { left.append((name, "is still in the Trash: its photo is not back")); continue }
                // A file of this same photo that could not come back is no other photo.
                let away = Set(media.filter { !Disk.there($0.from) }.map { ($0.from as NSString).lastPathComponent.exact })
                if Family(folder: dir, stem: nil).owners(of: name).contains(where: { !here.contains($0.exact) && !away.contains($0.exact) }) { left.append((name, "is still in the Trash: another photo has its name now")); continue }
            }
            do {
                try Disk.folder(from.deletingLastPathComponent())
                try Disk.rename(URL(fileURLWithPath: to), to: from)
                back.append(f)
            } catch { left.append((name, "is still in the Trash: \(error is Disk.OtherDisk ? "use Put Back there" : error.localizedDescription)")) }
        }
        return (back, left)
    }
    /// Takes away a folder Sift made for rejects once it is empty.
    static func dropIfEmpty(_ folder: String) { Disk.prune(folder) }
}
