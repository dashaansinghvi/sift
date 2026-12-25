import Foundation

struct EngineError: LocalizedError { let text: String; var errorDescription: String? { text } }

/// The one door to the disk. No other file in the app may create, write, move or delete anything (./build.sh test checks that).
/// 1. Whatever is on a camera card or a locked disk is refused, first of all and for every kind of change.
/// 2. Nothing is ever overwritten. A file whose name another file on that disk answers to as well is left alone.
/// 3. Nothing is deleted for good, except a file this very step has made (`Made`), and only while it still is that file.
/// 4. A file goes to the Trash only while it still looks the way the caller says it should.
enum Disk {
    private static let fm = FileManager.default

    /// How a file looked: enough to see that it was replaced or changed.
    struct Print: Codable, Equatable {
        var size: Int64, mtime: Double
        static let changed = Print(size: -1, mtime: 0)      // matches no file
    }
    /// Proof that a file was made here, a moment ago. Only this file can hand one out.
    struct Made { let url: URL; fileprivate let id: [UInt64] }

    // MARK: looking

    /// Never follows a link.
    static func look(_ path: String) -> Print? {
        // Asked for every file of every photo, so straight from the system. The time is rounded just as Date does it: saved sessions compare it exactly.
        var s = stat(); guard lstat(path, &s) == 0 else { return nil }
        let t = Double(s.st_mtimespec.tv_sec) - Date.timeIntervalBetween1970AndReferenceDate + 1e-9 * Double(s.st_mtimespec.tv_nsec)
        return Print(size: Int64(s.st_size), mtime: Date(timeIntervalSinceReferenceDate: t).timeIntervalSince1970)
    }
    static func there(_ path: String) -> Bool { var s = stat(); return lstat(path, &s) == 0 }
    static func plain(_ path: String) -> Bool { var s = stat(); return lstat(path, &s) == 0 && s.st_mode & S_IFMT == S_IFREG }
    private static func id(_ path: String) -> [UInt64]? {
        var s = stat(); return lstat(path, &s) == 0 ? [UInt64(bitPattern: Int64(s.st_dev)), UInt64(s.st_ino)] : nil
    }
    /// The number this disk gave a file. It keeps it under another name in the same place.
    static func node(_ path: String) -> UInt64? { id(path)?[1] }
    static func mixed(_ name: String) -> EngineError { EngineError(text: "\(Brand.name) can't tell \(name) from another file with the same name, so it stays where it is") }
    /// The letters Apple's file functions use for this name. They put accents in one order, and FAT and ExFAT can have a file for each order.
    static func spelled(_ path: String) -> String { path.utf8.allSatisfy { $0 < 128 } ? path : String(cString: fm.fileSystemRepresentation(withPath: path)) }
    /// Those functions would open another file than the one that has this name.
    private static func mixedUp(_ u: URL) -> Bool {
        let p = spelled(u.path); if p.utf8.elementsEqual(u.path.utf8) { return false }
        guard let other = id(p), let own = id(u.path) else { return false }
        return other != own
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
    /// True when this disk takes IMG_1.JPG and IMG_1.jpg for one name.
    static func ignoresCapitals(_ folder: String) -> Bool { pathconf(folder, _PC_CASE_SENSITIVE) == 0 }
    /// One file under two spellings. While it is there the disk itself says so. When both names are gone: names this disk would not tell apart.
    static func sameFile(_ a: String, _ b: String) -> Bool {
        if a.utf8.elementsEqual(b.utf8) { return true }
        var x = stat(), y = stat(); let one = lstat(a, &x) == 0, two = lstat(b, &y) == 0
        if one != two { return false }
        if one { if x.st_dev != y.st_dev || x.st_ino != y.st_ino { return false }; if x.st_nlink == 1 { return true }; if listed(a), listed(b) { return false } }     // two hard links are two files to them
        return a == b ? a.exact == b.exact : Family.low(a) == Family.low(b) && ignoresCapitals((b as NSString).deletingLastPathComponent)
    }
    /// True when the folder has a file by exactly this name.
    private static func listed(_ path: String) -> Bool {
        let n = (path as NSString).lastPathComponent.exact
        return ((try? fm.contentsOfDirectory(atPath: (path as NSString).deletingLastPathComponent)) ?? []).contains { $0.exact == n }
    }
    /// The same to the last byte. A link is compared as a link. In big pieces: FileManager's own compare takes twenty times as long. A read that fails is a no.
    static func same(_ a: String, _ b: String) -> Bool {
        let la = try? fm.destinationOfSymbolicLink(atPath: a), lb = try? fm.destinationOfSymbolicLink(atPath: b)
        if la != nil || lb != nil { return la == lb }
        guard plain(a), plain(b), let n = look(a)?.size, n == look(b)?.size, let x = reader(a), let y = reader(b) else { return false }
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
    /// By the exact name: Foundation would write some names its own way and open another file.
    private static func reader(_ path: String) -> FileHandle? { let h = Darwin.open(path, O_RDONLY); return h < 0 ? nil : FileHandle(fileDescriptor: h, closeOnDealloc: true) }
    static func readable(_ path: String) -> Bool { fm.isReadableFile(atPath: path) }
    /// `a` was made after `b` got its place here, or after `time` when that was written down.
    static func made(_ a: String, after b: String, _ time: Double?) -> Bool {
        var x = stat(), y = stat()
        guard lstat(a, &x) == 0, lstat(b, &y) == 0 else { return false }
        func s(_ t: timespec) -> Double { Double(t.tv_sec) + Double(t.tv_nsec) / 1e9 }
        return s(x.st_birthtimespec) > time ?? s(y.st_ctimespec)
    }
    private static func flags(_ u: URL) -> UInt32 { var s = stat(); return lstat(u.path, &s) == 0 ? s.st_flags : 0 }
    static func locked(_ u: URL) -> Bool { flags(u) & UInt32(UF_IMMUTABLE | SF_IMMUTABLE | UF_APPEND | SF_APPEND) != 0 }
    /// A rule on the file itself: nobody may delete it.
    private static func kept(_ u: URL) -> Bool {
        guard let all = acl_get_link_np(u.path, ACL_TYPE_EXTENDED) else { return false }
        defer { acl_free(UnsafeMutableRawPointer(all)) }
        var e: acl_entry_t?, which = ACL_FIRST_ENTRY.rawValue
        while acl_get_entry(all, Int32(which), &e) == 0, let one = e {
            which = ACL_NEXT_ENTRY.rawValue
            var tag = ACL_UNDEFINED_TAG, perms: acl_permset_t?
            if acl_get_tag_type(one, &tag) == 0, tag == ACL_EXTENDED_DENY, acl_get_permset(one, &perms) == 0, let perms, acl_get_perm_np(perms, ACL_DELETE) == 1 { return true }
        }
        return false
    }
    /// Why a file can not leave its folder or be changed there, if the file or the folder is the reason.
    static func stuck(_ u: URL) -> EngineError? {
        let n = u.lastPathComponent, d = u.deletingLastPathComponent()
        if locked(u) { return EngineError(text: "\(n) is locked, so it stays in \(d.lastPathComponent). Unlock it in Finder, then try again.") }
        if !fm.isWritableFile(atPath: d.path) { return EngineError(text: "\(Brand.name) can't change the folder \(d.lastPathComponent), so \(n) stays there.") }
        return kept(u) ? EngineError(text: "\(n) may not be moved or deleted, so it stays in \(d.lastPathComponent). Its rules are in Finder, under Get Info.") : nil
    }

    // MARK: the card rule

    /// True on a camera card or a disk that can only be read. The self-test swaps this to stand in for a card.
    static var protected: (URL) -> Bool = { u in
        let v = try? u.resourceValues(forKeys: [.volumeURLKey, .volumeIsReadOnlyKey])
        return v?.volumeIsReadOnly == true || v?.volume.map(hasDCIM) == true
    }
    static func hasDCIM(_ volume: URL) -> Bool {
        let i = try? volume.appendingPathComponent("DCIM", isDirectory: true).resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
        return i?.isDirectory == true && i?.isSymbolicLink == false
    }
    /// Every function below asks here first. A name that does not exist yet is judged by the folder it would be in.
    static func door(_ all: URL...) throws {
        for one in all {
            if mixedUp(one) { throw mixed(one.lastPathComponent) }
            var u = URL(fileURLWithPath: one.path).deletingLastPathComponent()      // the folder is what changes, also when `one` is a link
            while !fm.fileExists(atPath: u.path), u.path != "/" { u.deleteLastPathComponent() }
            u = URL(fileURLWithPath: u.resolvingSymlinksInPath().path)
            guard protected(u) || protected(URL(fileURLWithPath: one.path)) else { continue }
            if (try? u.resourceValues(forKeys: [.volumeIsReadOnlyKey]))?.volumeIsReadOnly == true { throw CocoaError(.fileWriteVolumeReadOnly) }
            throw EngineError(text: "\(Brand.name) never changes anything on a camera card or a locked disk")
        }
    }

    // MARK: changing

    static func folder(_ u: URL) throws {
        var d: ObjCBool = false
        if fm.fileExists(atPath: u.path, isDirectory: &d), d.boolValue { return }
        try door(u); try fm.createDirectory(at: u, withIntermediateDirectories: true)
    }
    /// Takes away an empty folder. The system itself refuses when anything is in it.
    static func prune(_ folder: String) { if (try? door(URL(fileURLWithPath: folder))) != nil { rmdir(folder) } }

    struct OtherDisk: LocalizedError { var errorDescription: String? { "Move works only on the same disk. Use Copy." } }
    /// Gives a file another place on the same disk, in one step with the system. Fails when the name is taken or on another disk, also behind a link.
    static func rename(_ a: URL, to b: URL) throws {
        try door(a, b)
        if renamex_np(a.path, b.path, UInt32(RENAME_EXCL)) == 0 { return }
        var e = errno
        if e == ENOENT, let own = id(a.path) {      // FAT lists é as e and an accent, and then only moves it as one letter
            for p in [a.path.precomposedStringWithCanonicalMapping, a.path.decomposedStringWithCanonicalMapping] where !p.utf8.elementsEqual(a.path.utf8) && id(p) == own { if renamex_np(p, b.path, UInt32(RENAME_EXCL)) == 0 { return }; e = errno }
        }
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
    /// A hidden name no other file has.
    private static func part(_ dir: URL) -> URL { dir.appendingPathComponent(".sift-\(UUID().uuidString).part") }
    /// Our own copy only: a lock or "may not be deleted" that came along with the photo.
    private static func free(_ m: Made) {
        guard id(m.url.path) == m.id else { return }
        let f = flags(m.url); if f & UInt32(UF_IMMUTABLE | UF_APPEND) != 0 { lchflags(m.url.path, f & ~UInt32(UF_IMMUTABLE | UF_APPEND)) }
        if let none = acl_init(0) { acl_set_link_np(m.url.path, ACL_TYPE_EXTENDED, none); acl_free(UnsafeMutableRawPointer(none)) }
    }
    private static func made(_ u: URL, _ make: () throws -> Void) throws -> Made {
        do {
            try make()
            guard let i = id(u.path) else { throw EngineError(text: "\(u.lastPathComponent) could not be written") }
            return Made(url: u, id: i)
        } catch { if let i = id(u.path) { discard(Made(url: u, id: i)) }; throw error }     // half written, by us
    }
    /// A full copy under a hidden name. The source is only read, and must not have changed meanwhile.
    static func copy(_ a: URL, into dir: URL, name: String, exact: Bool = false) throws -> Made {
        try door(dir.appendingPathComponent(name))
        guard let before = look(a.path) else { throw EngineError(text: "\(a.lastPathComponent) is not where it was") }
        if mixedUp(a) { throw mixed(a.lastPathComponent) }
        let to = part(dir), m: Made
        do { m = try made(to) { try fm.copyItem(at: a, to: to) } }
        catch where !fm.isReadableFile(atPath: a.path) && (try? fm.destinationOfSymbolicLink(atPath: a.path)) == nil { throw EngineError(text: "\(Brand.name) can't read \(a.lastPathComponent)") }
        catch let e as NSError {
            var i = e.userInfo; i[NSLocalizedDescriptionKey] = e.localizedDescription.replacingOccurrences(of: to.lastPathComponent, with: a.lastPathComponent)
            throw NSError(domain: e.domain, code: e.code, userInfo: i)
        }
        guard look(to.path)?.size == before.size, look(a.path) == before, !exact || same(to.path, a.path) else { discard(m); throw EngineError(text: "\(a.lastPathComponent) did not copy fully") }
        return m
    }
    /// The finished file gets its real name, if that is free.
    static func place(_ m: Made, as to: URL) throws -> Made {
        do { do { try rename(m.url, to: to) } catch { free(m); try rename(m.url, to: to) } } catch { discard(m); throw error }
        return Made(url: to, id: m.id)
    }
    /// The only real delete in the app: a file made in this step, and only if it still is that file.
    static func discard(_ m: Made) {
        guard (try? door(m.url)) != nil, id(m.url.path) == m.id else { return }
        free(m); try? fm.removeItem(at: m.url)
    }
    // MARK: the Trash

    /// Puts a file in the Bin and says where it went. The self-test uses a folder of its own, so it never fills the real one.
    static var bin = Bundle.main.bundleIdentifier?.hasPrefix("local.sift.test") == true ? testBin : systemBin
    /// Test builds never reach the Trash of the person at this Mac, whoever starts them and however.
    private static let testBin: (URL) throws -> URL? = { u in
        let to = fm.temporaryDirectory.appendingPathComponent("sift-test-bin/\(UUID().uuidString)/\(u.lastPathComponent)")
        try fm.createDirectory(at: to.deletingLastPathComponent(), withIntermediateDirectories: true); try fm.moveItem(at: u, to: to); return to
    }
    static let systemBin: (URL) throws -> URL? = { u in
        if Bundle.main.bundleIdentifier?.hasPrefix("local.sift.test") == true, sameDisk(u, fm.temporaryDirectory) { throw EngineError(text: "a test must not use the real Trash") }
        var to: NSURL?
        try fm.trashItem(at: u, resultingItemURL: &to)
        return to as URL?
    }
    static func noTrash(_ e: Error) -> Bool { (e as NSError).domain == NSCocoaErrorDomain && (e as NSError).code == NSFeatureUnsupportedError }
    /// `link`: a copy of a link goes as the link it is. Links of their own stay where they are.
    @discardableResult static func trash(_ u: URL, looking p: Print, link: Bool = false) throws -> Binned {
        try door(u)
        guard let now = look(u.path) else { throw EngineError(text: "\(u.lastPathComponent) is not where it was") }
        guard link || plain(u.path) else { throw EngineError(text: "\(u.lastPathComponent) is a link, so it was left alone") }
        guard now == p else { throw EngineError(text: "\(u.lastPathComponent) has changed since \(Brand.name) opened this folder") }
        if locked(u) { throw stuck(u) ?? EngineError(text: "\(u.lastPathComponent) is locked") }
        do { return Binned(from: u.path, to: try bin(u)?.path, size: p.size, mtime: p.mtime) } catch { throw noTrash(error) ? error : stuck(u) ?? error }
    }

    // MARK: Sift's own sessions, in its own folder

    static func keep(_ d: Data, in u: URL) throws {
        try fm.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
        try d.write(to: u, options: .atomic)
    }
}
