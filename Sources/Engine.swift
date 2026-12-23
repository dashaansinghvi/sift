import Foundation

struct EngineError: LocalizedError { let text: String; var errorDescription: String? { text } }

/// The only code that touches files. Rules it never breaks:
/// 1. Nothing is ever overwritten. 2. Nothing is deleted but a copy made in the same step: a copy the user takes back goes to the Bin,
///    and only while it holds the same as the original. An original that moved to another disk goes to the Bin of the old one.
/// 3. A file shows up in the destination only when it is complete. 4. A half-done step is rolled back.
/// 5. A sidecar that could belong to a second photo never moves. What was left where it is, is said.
enum Engine {
    static let fm = FileManager.default
    /// Puts a file in the Bin. A test build has a bin of its own and can not reach the real one.
    static var bin: (URL) throws -> Void = SelfTest.on ? SelfTest.bin : { try FileManager.default.trashItem(at: $0, resultingItemURL: nil) }

    static func info(_ path: String) -> (size: Int64, mtime: Double)? {
        guard let a = try? fm.attributesOfItem(atPath: path) else { return nil }
        return ((a[.size] as? NSNumber)?.int64Value ?? 0, (a[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0)
    }

    /// Brings one item from where it is to where it should be. Returns the new state, the error if it stopped part way, and what was left behind.
    static func reconcile(files: [URL], have: Delivery?, want: Want?) -> (Delivery?, Error?, [String]) {
        if let h = have, let w = want, h.mode == w.mode, h.folder == w.folder { return (have, nil, []) }
        if have == nil && want == nil { return (nil, nil, []) }
        var left: [String] = []
        do { if let h = have { left = try undo(h) } } catch { return (have, error, []) }
        guard let w = want else { return (nil, nil, left) }
        let own = w.mode == .move ? own(files) : files
        for f in files where !own.contains(f) { left.append("\(f.lastPathComponent) stays where it is: another photo has the same name") }
        do { return (try send(own, w), nil, left) } catch { return (nil, error, left) }
    }

    /// The files without a sidecar that could also belong to another photo: IMG_1.xmp next to IMG_1.JPG and IMG_1.PNG.
    static func own(_ files: [URL]) -> [URL] {
        func side(_ u: URL) -> Bool { FileTypes.sidecar.contains(u.pathExtension.lowercased()) }
        guard files.contains(where: side), let names = try? fm.contentsOfDirectory(atPath: files[0].deletingLastPathComponent().path) else { return files }
        let mine = Set(files.map(\.lastPathComponent)), stem = files[0].deletingPathExtension().lastPathComponent.lowercased()
        let other = names.contains { n in
            let u = URL(fileURLWithPath: n), e = u.pathExtension.lowercased()
            return u.deletingPathExtension().lastPathComponent.lowercased() == stem && !mine.contains(n) && (FileTypes.photo.contains(e) || FileTypes.raw.contains(e) || FileTypes.video.contains(e))
        }
        return other ? files.filter { !side($0) } : files
    }

    /// The same to the last byte. In big pieces: FileManager's own compare takes twenty times as long. A read that fails is a no.
    static func same(_ a: String, _ b: String) -> Bool {
        guard let n = info(a)?.size, n == info(b)?.size, let x = FileHandle(forReadingAtPath: a), let y = FileHandle(forReadingAtPath: b) else { return false }
        var seen: Int64 = 0, end = false
        while !end {
            let equal = autoreleasepool { () -> Bool in
                guard let p = try? x.read(upToCount: 4 << 20) ?? Data(), let q = try? y.read(upToCount: 4 << 20) ?? Data() else { return false }
                seen += Int64(p.count); end = p.isEmpty; return p == q
            }
            if !equal { return false }
        }
        return seen == n
    }

    /// A copy under a hidden name no other file has, then its real name. `exact` compares every byte.
    private static func copy(_ src: URL, to: URL, exact: Bool) throws {
        let part = to.deletingLastPathComponent().appendingPathComponent(".sift-\(UUID().uuidString).part")
        do {
            let before = info(src.path)
            try fm.copyItem(at: src, to: part)
            guard info(part.path)?.size == before?.size, !exact || same(part.path, src.path) else { throw EngineError(text: "\(src.lastPathComponent) did not copy fully") }
            try fm.moveItem(at: part, to: to)
        } catch { try? fm.removeItem(at: part); throw error }
    }
    /// A move between two disks: an exact copy, then the original goes to the Bin, if nobody has changed it since the copy began.
    private static func carry(_ src: URL, to: URL) throws {
        let before = info(src.path)
        try copy(src, to: to, exact: true)
        do {
            guard let a = before, let b = info(src.path), a == b else { throw EngineError(text: "\(src.lastPathComponent) was changed while it was being moved, so it stayed. Try again") }
            try bin(src)
        } catch {
            if fm.fileExists(atPath: src.path) { try? fm.removeItem(at: to) }     // the copy made a moment ago, never the last one left
            throw error
        }
    }
    private static func noTrash(_ e: Error) -> Bool { (e as NSError).domain == NSCocoaErrorDomain && (e as NSError).code == NSFeatureUnsupportedError }

    static func send(_ files: [URL], _ w: Want) throws -> Delivery {
        let dir = URL(fileURLWithPath: w.folder)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        // One shared suffix keeps a RAW and its JPG under the same name.
        var n = 1, names: [String] = [], adopt: Set<Int> = []
        while true {
            names = files.map { n == 1 ? $0.lastPathComponent : "\($0.deletingPathExtension().lastPathComponent) \(n).\($0.pathExtension)" }
            adopt = []
            var clash = false
            for (i, name) in names.enumerated() {
                let t = dir.appendingPathComponent(name).path
                guard fm.fileExists(atPath: t) else { continue }
                if w.mode == .copy, info(t)?.size == info(files[i].path)?.size, fm.contentsEqual(atPath: t, andPath: files[i].path) { adopt.insert(i) }
                else { clash = true; break }
            }
            if !clash { break }
            n += 1
        }
        var done: [SentFile] = []
        do {
            for (i, src) in files.enumerated() {
                let to = dir.appendingPathComponent(names[i])
                guard let before = info(src.path) else { throw EngineError(text: "\(src.lastPathComponent) is not where it was") }
                if !adopt.contains(i) {
                    if w.mode == .move && sameVolume(src, dir) {
                        try fm.moveItem(at: src, to: to)
                    } else if w.mode == .copy {
                        try copy(src, to: to, exact: false)
                    } else {
                        do { try carry(src, to: to) }
                        catch let e where noTrash(e) { throw EngineError(text: "\(src.lastPathComponent) stayed: its disk has no Trash. Use Copy instead.") }
                    }
                }
                let after = info(to.path) ?? before
                done.append(SentFile(from: src.path, to: to.path, size: after.size, mtime: after.mtime, adopted: adopt.contains(i)))
            }
        } catch {
            if !done.isEmpty { _ = try? undo(Delivery(mode: w.mode, folder: w.folder, files: done)) }
            throw error
        }
        return Delivery(mode: w.mode, folder: w.folder, files: done)
    }

    /// Takes a delivery back. Returns what it left where it is, and why.
    static func undo(_ d: Delivery) throws -> [String] {
        var left: [String] = []; let word = URL(fileURLWithPath: d.folder).lastPathComponent
        // Check everything first so we never stop half way.
        for f in d.files {
            let name = URL(fileURLWithPath: f.to).lastPathComponent
            switch d.mode {
            case .copy:
                if fm.fileExists(atPath: f.to), !f.adopted, !fm.fileExists(atPath: f.from) {
                    throw EngineError(text: "The original of \(name) is gone, so its copy stays")
                }
            case .move:
                if fm.fileExists(atPath: f.to) {
                    if fm.fileExists(atPath: f.from) { throw EngineError(text: "\(name) can't go back: that name is taken in the first folder") }
                } else if !fm.fileExists(atPath: f.from) { throw EngineError(text: "\(name) was moved or renamed outside Sift") }
            }
        }
        for f in d.files {
            let to = URL(fileURLWithPath: f.to), from = URL(fileURLWithPath: f.from)
            switch d.mode {
            case .copy:
                guard !f.adopted, fm.fileExists(atPath: f.to) else { continue }
                // Not the same as the original, to the byte: edited since, or the only one left. It stays.
                guard same(f.to, f.from) else { left.append("\(to.lastPathComponent) stays in \(word): it is not the same as the original any more"); continue }
                try bin(to)
            case .move:
                guard fm.fileExists(atPath: f.to) else { continue }
                try fm.createDirectory(at: from.deletingLastPathComponent(), withIntermediateDirectories: true)
                if sameVolume(to, from.deletingLastPathComponent()) { try fm.moveItem(at: to, to: from) }
                else {
                    do { try carry(to, to: from) }
                    catch let e where noTrash(e) { try copy(to, to: from, exact: true); left.append("\(to.lastPathComponent) is back, and a copy stays in \(word): that disk has no Trash") }
                }
            }
        }
        rmdir(d.folder) // only succeeds when the folder is empty
        return left
    }

    static func sameVolume(_ a: URL, _ b: URL) -> Bool {
        let x = try? a.resourceValues(forKeys: [.volumeIdentifierKey]).volumeIdentifier as? NSObject
        let y = try? b.resourceValues(forKeys: [.volumeIdentifierKey]).volumeIdentifier as? NSObject
        return x != nil && x == y
    }
}
