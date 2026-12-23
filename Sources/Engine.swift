import Foundation

struct EngineError: LocalizedError { let text: String; var errorDescription: String? { text } }

/// The only code that touches files. Rules it never breaks:
/// 1. Nothing is ever overwritten. 2. Move works inside one disk only, as a rename: the system never copies and deletes for us.
/// 3. Nothing is deleted but our own hidden half copy. A copy the user takes back goes to the Bin, and only while it holds the same as the original.
/// 4. A file shows up in the destination only when it is complete. 5. A half-done step is rolled back; what could not go back stays written down.
/// 6. A sidecar that could belong to a second photo never moves. What was left where it is, is said.
enum Engine {
    static let fm = FileManager.default
    /// Puts a file in the Bin. A test build has a bin of its own and can not reach the real one.
    static var bin: (URL) throws -> Void = SelfTest.on ? SelfTest.bin : { try FileManager.default.trashItem(at: $0, resultingItemURL: nil) }
    /// For the self-test: called between two files of one photo.
    static var halfway: (() -> Void)?
    struct OtherDisk: LocalizedError { var errorDescription: String? { "Move works only on the same disk. Use Copy." } }

    /// Never follows a link, like everything here: a link is copied, moved and compared as a link.
    static func info(_ path: String) -> (size: Int64, mtime: Double)? {
        guard let a = try? fm.attributesOfItem(atPath: path) else { return nil }
        return ((a[.size] as? NSNumber)?.int64Value ?? 0, (a[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0)
    }
    static func there(_ path: String) -> Bool { var s = stat(); return lstat(path, &s) == 0 }
    /// `a` was made after `b` got its place here.
    static func made(_ a: String, after b: String) -> Bool {
        var x = stat(), y = stat()
        return lstat(a, &x) == 0 && lstat(b, &y) == 0 && (x.st_birthtimespec.tv_sec, x.st_birthtimespec.tv_nsec) > (y.st_ctimespec.tv_sec, y.st_ctimespec.tv_nsec)
    }

    /// Brings one item from where it is to where it should be. Returns the new state, the error if it stopped part way, and what was left behind.
    /// `known`: the other photos and videos this folder had under the same name. `again`: something was wrong, so look at every file.
    static func reconcile(files: [URL], known: Set<String> = [], have: Delivery?, want: Want?, again: Bool = false) -> (Delivery?, Error?, [String]) {
        var left: [String] = []
        let own = want?.mode == .move ? own(files, known.union(namesakes(files))) : files
        if let h = have {
            if let w = want, h.mode == w.mode, h.folder == w.folder {
                let missing = again ? h.missing(own) : []
                if missing.isEmpty { return (h, nil, []) }
                if let main = h.file(files[0]), !missing.contains(files[0]) { return fill(h, missing, next: URL(fileURLWithPath: main.to)) }
            }
            let u = undo(h, again: again); left = u.left
            if let e = u.error { return (u.rest, e, left) }
        }
        guard let w = want else { return (nil, nil, left) }
        let s = send(own, w); left += s.left
        if s.error == nil { for f in files where !own.contains(f) { left.append("\(f.lastPathComponent) stays where it is: another photo has the same name") } }
        return (s.now, s.error, left)
    }

    static func stem(_ path: String) -> String { (path as NSString).deletingPathExtension.lowercased() }
    static func isMedia(_ path: String) -> Bool {
        let e = (path as NSString).pathExtension.lowercased()
        return FileTypes.photo.contains(e) || FileTypes.raw.contains(e) || FileTypes.video.contains(e) || FileTypes.unsupported.contains(e)
    }
    static func isSidecar(_ u: URL) -> Bool { FileTypes.sidecar.contains(u.pathExtension.lowercased()) }
    /// What is in the folder under the same name right now, for a photo that came later.
    private static func namesakes(_ files: [URL]) -> [String] {
        guard files.contains(where: isSidecar) else { return [] }
        let dir = files[0].deletingLastPathComponent().path, s = stem(files[0].path)
        return ((try? fm.contentsOfDirectory(atPath: dir)) ?? []).map { dir + "/" + $0 }.filter { isMedia($0) && stem($0) == s }
    }
    /// The files without a sidecar that could also belong to another photo: IMG_1.xmp when there is an IMG_1.JPG and an IMG_1.PNG.
    static func own(_ files: [URL], _ known: Set<String>) -> [URL] {
        guard files.contains(where: isSidecar) else { return files }
        let mine = files.map(\.path)
        return known.allSatisfy { k in mine.contains(k) || mine.contains { sameFile(k, $0) } } ? files : files.filter { !isSidecar($0) }
    }
    /// One file under two spellings: the same file on the same disk, or names this disk does not tell apart.
    static func sameFile(_ a: String, _ b: String) -> Bool {
        if a == b { return true }
        var x = stat(), y = stat()
        if lstat(a, &x) == 0, lstat(b, &y) == 0 { if x.st_dev != y.st_dev || x.st_ino != y.st_ino { return false }; if x.st_nlink == 1 { return true } }
        return a.lowercased() == b.lowercased() && pathconf((b as NSString).deletingLastPathComponent, _PC_CASE_SENSITIVE) == 0
    }

    /// The same to the last byte. In big pieces: FileManager's own compare takes twenty times as long. A read that fails is a no.
    static func same(_ a: String, _ b: String) -> Bool {
        let la = try? fm.destinationOfSymbolicLink(atPath: a), lb = try? fm.destinationOfSymbolicLink(atPath: b)
        if la != nil || lb != nil { return la == lb }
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

    // MARK: one file

    private static func locked(_ u: URL) -> Bool { var s = stat(); return lstat(u.path, &s) == 0 && s.st_flags & UInt32(UF_IMMUTABLE | SF_IMMUTABLE) != 0 }
    /// Why a file can not leave its folder, if that is the reason.
    private static func stuck(_ u: URL) -> EngineError? {
        let n = u.lastPathComponent, d = u.deletingLastPathComponent()
        if locked(u) { return EngineError(text: "\(n) is locked, so it stays in \(d.lastPathComponent). Unlock it in Finder, then try again.") }
        return fm.isWritableFile(atPath: d.path) ? nil : EngineError(text: "Sift can't change the folder \(d.lastPathComponent), so \(n) stays there.")
    }
    /// Gives a file another place on the same disk, in one step with the system. Fails when the name is taken or on another disk, also behind a link.
    private static func rename(_ a: URL, to b: URL) throws {
        if renamex_np(a.path, b.path, UInt32(RENAME_EXCL)) == 0 { return }
        var e = errno
        if e == ENOTSUP || e == EINVAL {    // ExFAT and some network disks: take the free name with an empty file first, then put the photo on it
            let h = Darwin.open(b.path, O_CREAT | O_EXCL | O_WRONLY, 0o644); e = errno
            if h >= 0 {
                var mine = stat(), now = stat(); fstat(h, &mine); Darwin.close(h)
                func empty() -> Bool { lstat(b.path, &now) == 0 && now.st_ino == mine.st_ino && now.st_size == 0 }
                if empty() { if Darwin.rename(a.path, b.path) == 0 { return }; e = errno } else { e = EEXIST }
                if empty() { unlink(b.path) }
            }
        }
        if e == EXDEV { throw OtherDisk() }
        if e == EEXIST { throw EngineError(text: "\(b.lastPathComponent) is already in \(b.deletingLastPathComponent().lastPathComponent)") }
        if [EPERM, EACCES, EROFS].contains(e), let s = stuck(a) { throw s }
        throw NSError(domain: NSPOSIXErrorDomain, code: Int(e))
    }
    /// A copy under a hidden name no other file has, then its real name. `exact` compares every byte.
    private static func copy(_ src: URL, to: URL, exact: Bool) throws {
        let part = to.deletingLastPathComponent().appendingPathComponent(".sift-\(UUID().uuidString).part")
        /// Our own copy only: a lock or "may not be deleted" that came along with the photo.
        func free() { var s = stat(); if lstat(part.path, &s) == 0 { lchflags(part.path, s.st_flags & ~UInt32(UF_IMMUTABLE | UF_APPEND)) }; if let none = acl_init(0) { acl_set_link_np(part.path, ACL_TYPE_EXTENDED, none); acl_free(UnsafeMutableRawPointer(none)) } }
        do {
            let before = info(src.path)
            do { try fm.copyItem(at: src, to: part) }
            catch where !fm.isReadableFile(atPath: src.path) { throw EngineError(text: "Sift can't read \(src.lastPathComponent)") }
            guard info(part.path)?.size == before?.size, !exact || same(part.path, src.path) else { throw EngineError(text: "\(src.lastPathComponent) did not copy fully") }
            do { try rename(part, to: to) } catch { free(); try rename(part, to: to) }
        } catch let e as NSError {
            free(); try? fm.removeItem(at: part)
            var i = e.userInfo; i[NSLocalizedDescriptionKey] = e.localizedDescription.replacingOccurrences(of: part.lastPathComponent, with: src.lastPathComponent)
            throw NSError(domain: e.domain, code: e.code, userInfo: i)
        }
    }

    // MARK: all files of a photo

    static func send(_ files: [URL], _ w: Want) -> (now: Delivery?, error: Error?, left: [String]) {
        let dir = URL(fileURLWithPath: w.folder); var done: [SentFile] = []
        do {
            if w.mode == .move, !sameDisk(files[0].deletingLastPathComponent(), dir) { throw OtherDisk() }
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
            // One shared suffix keeps a RAW and its JPG under the same name.
            var n = 1, names: [String] = [], adopt: Set<Int> = []
            while true {
                names = files.map { n == 1 ? $0.lastPathComponent : "\($0.deletingPathExtension().lastPathComponent) \(n).\($0.pathExtension)" }
                adopt = []
                var clash = false
                for (i, name) in names.enumerated() {
                    let t = dir.appendingPathComponent(name).path
                    guard there(t) else { continue }
                    if w.mode == .copy, info(t)?.size == info(files[i].path)?.size, same(t, files[i].path) { adopt.insert(i) }
                    else { clash = true; break }
                }
                if !clash { break }
                n += 1
            }
            for (i, src) in files.enumerated() {
                let to = dir.appendingPathComponent(names[i]); if i > 0 { halfway?() }
                guard let before = info(src.path) else { throw EngineError(text: "\(src.lastPathComponent) is not where it was") }
                if !adopt.contains(i) { if w.mode == .move { try rename(src, to: to) } else { try copy(src, to: to, exact: false) } }
                let after = info(to.path) ?? before
                done.append(SentFile(from: src.path, to: to.path, size: after.size, mtime: after.mtime, adopted: adopt.contains(i)))
            }
        } catch {
            guard !done.isEmpty else { return (nil, error, []) }
            let u = undo(Delivery(mode: w.mode, folder: w.folder, files: done))
            guard let e = u.error else { return (nil, error, u.left) }
            // The way back is closed too: what is out stays written down, and the user hears both reasons.
            return (u.rest, EngineError(text: "\(Problem(error).text(destination: dir, count: 1)) \(e.localizedDescription)"), u.left)
        }
        return (Delivery(mode: w.mode, folder: w.folder, files: done), nil, [])
    }

    /// Only some files of a photo are missing in the picks: those go again, next to the ones that are there and under the same name.
    private static func fill(_ h: Delivery, _ missing: [URL], next: URL) -> (Delivery?, Error?, [String]) {
        var d = h, left: [String] = []
        do {
            for u in missing {
                let to = next.deletingPathExtension().appendingPathExtension(u.pathExtension), old = d.file(u)
                var sent: SentFile?
                if there(u.path) {
                    let adopt = d.mode == .copy && there(to.path) && same(to.path, u.path)
                    if !adopt { if d.mode == .move { try rename(u, to: to) } else { try copy(u, to: to, exact: false) } }
                    let i = info(to.path) ?? (0, 0); sent = SentFile(from: u.path, to: to.path, size: i.size, mtime: i.mtime, adopted: adopt)
                } else { left.append("\(to.lastPathComponent) is no longer where Sift put it") }       // the user has been told, it is not ours any more
                d.files.removeAll { $0 == old }; if let sent { d.files.append(sent) }
            }
        } catch { return (d, error, left) }
        return (d, nil, left)
    }

    /// Takes a delivery back. Returns the files that are still out if it stopped, why, and what it left where it is.
    static func undo(_ d: Delivery, again: Bool = false) -> (rest: Delivery?, error: Error?, left: [String]) {
        var left: [String] = [], rest = d.files, home: Set<String> = []; let word = URL(fileURLWithPath: d.folder).lastPathComponent
        func name(_ f: SentFile) -> String { URL(fileURLWithPath: f.to).lastPathComponent }
        do {
            // Check everything first so we never stop half way.
            for f in d.files {
                switch d.mode {
                case .copy:
                    if there(f.to), !f.adopted, !there(f.from) { throw EngineError(text: "The original of \(name(f)) is gone, so its copy stays") }
                case .move where there(f.from):
                    if there(f.to), !same(f.to, f.from) { throw EngineError(text: "\(name(f)) can't go back: that name is taken in the first folder") }
                    home.insert(f.to)
                case .move where !there(f.to):
                    guard again else { throw EngineError(text: "\(name(f)) was moved or renamed outside Sift") }
                    left.append("\(name(f)) is no longer where Sift put it"); home.insert(f.to)      // the user has been told, it is not ours any more
                case .move: break
                }
            }
            for f in d.files {
                let to = URL(fileURLWithPath: f.to), from = URL(fileURLWithPath: f.from)
                if d.mode == .copy {
                    if !f.adopted, there(f.to) {
                        // Not the same as the original, to the byte: edited since, or the only one left. It stays.
                        if !same(f.to, f.from) { left.append("\(name(f)) stays in \(word): " + (fm.isReadableFile(atPath: f.from) ? "it is not the same as the original any more" : "Sift can't read the original")) }
                        else {
                            do { try bin(to) }
                            catch let e as NSError where e.domain == NSCocoaErrorDomain && e.code == NSFeatureUnsupportedError { left.append("\(name(f)) stays in \(word): that disk has no Trash") }
                            catch { throw stuck(to) ?? error }
                        }
                    }
                } else if !home.contains(f.to) {
                    let back = from.deletingLastPathComponent()
                    do {
                        try fm.createDirectory(at: back, withIntermediateDirectories: true)
                        do { try rename(to, to: from) }
                        catch is OtherDisk {    // moved by Sift 1.0.1. Nothing is deleted there.
                            try copy(to, to: from, exact: true); left.append("\(name(f)) is back, and a copy stays in \(word) on the other disk")
                        }
                    } catch {
                        switch Problem(error) {
                        case .full: throw EngineError(text: "Not enough space on \(Store.volumeName(back)), so \(name(f)) stays in \(word).")
                        case .unwritable: throw EngineError(text: "Sift can't write to \(back.lastPathComponent), so \(name(f)) stays in \(word).")
                        default: throw error
                        }
                    }
                }
                rest.removeFirst()
            }
        } catch { return (Delivery(mode: d.mode, folder: d.folder, files: rest), error, left) }
        rmdir(d.folder) // only succeeds when the folder is empty
        return (nil, nil, left)
    }

    /// The disk a folder is on, or would be on once it is made. Follows links: what counts is where the files end up.
    static func sameDisk(_ a: URL, _ b: URL) -> Bool {
        func disk(_ u: URL) -> dev_t {
            var s = stat(), p = u.path
            while stat(p, &s) != 0, p != "/" { p = (p as NSString).deletingLastPathComponent }
            return s.st_dev
        }
        return disk(a) == disk(b)
    }
}
