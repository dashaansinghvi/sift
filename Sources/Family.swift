import Foundation

/// Which sidecars belong to a photo. This is the only place that decides it, for scanning, sending and the Trash alike.
/// This is the only question a name is made plain for. Capitals never matter, so a disk that tells IMG.jpg and IMG.JPG apart gives the same answer.
/// A sidecar that could also belong to another photo or video in the folder belongs to none: it is never copied, moved or trashed.
struct Family {
    private var near: [String: [String]] = [:]      // names by everything up to the first dot

    /// The photos and videos each open folder is known to have had, from the scan and the session, by folder and name. One that has gone to the
    /// picks or the Trash still counts as an owner, so no order of doing things takes a shared sidecar along. Set while no file is on its way.
    /// Behind a lock all the same: counting what goes to the Trash reads it, and the user may open another folder meanwhile.
    static var known: [String: [(folder: String, names: [String: [String]])]] { lock.lock(); defer { lock.unlock() }; return all }
    static private var all: [String: [(folder: String, names: [String: [String]])]] = [:]
    static private let lock = NSLock()
    static func remember(_ paths: [String]) {
        var known: [String: [(folder: String, names: [String: [String]])]] = [:]
        for (_, files) in Dictionary(grouping: paths.filter(isMedia), by: { ($0 as NSString).deletingLastPathComponent.exact }) {
            let d = (files[0] as NSString).deletingLastPathComponent; known[d, default: []].append((d, Dictionary(grouping: files.map { ($0 as NSString).lastPathComponent }, by: key)))
        }
        lock.lock(); all = known; lock.unlock()
    }

    init(_ names: [String]) { for n in names { add(n) } }
    /// Reads the folder now. With `stem`, only what could matter for photos of that name. `adding`: files about to arrive there.
    init(folder: URL, stem: String? = nil, adding: [String] = []) {
        for n in adding { add(n) }
        guard let d = opendir(folder.path) else { return }
        defer { closedir(d) }
        // A quick first look at the plain letters. é is one letter or e and an accent, so from the first other letter on `pool` decides.
        let head = stem.map { Array(Self.low($0).utf8.prefix { $0 < 128 }) }
        while let e = readdir(d) {
            let name: String? = withUnsafePointer(to: &e.pointee.d_name) {
                $0.withMemoryRebound(to: CChar.self, capacity: Int(e.pointee.d_namlen) + 1) { c in
                    if c[0] == 46 { return nil }
                    if let head { for (k, h) in head.enumerated() { let b = UInt8(bitPattern: c[k]); if b > 127 { break }; if tolower(Int32(b)) != Int32(h) { return nil } } }
                    return String(validatingUTF8: c)
                }
            }
            if let name { add(name) }
        }
        for had in Self.known[folder.path] ?? [] where Disk.sameFile(had.folder, folder.path) { for n in stem.map({ had.names[Self.key($0)] ?? [] }) ?? had.names.values.flatMap({ $0 }) {
            // An old name the disk still answers to is no other photo: only the letters have changed since.
            if !(pool(n) + adding).contains(where: { $0.exact == n.exact }), !Disk.there(folder.path + "/" + n) { add(n) }
        } }
    }
    private mutating func add(_ n: String) {
        guard Self.isMedia(n) || Self.isSidecar(n) else { return }
        let k = Self.key(n); near[k, default: []].append(n)
        if let r = k.range(of: "_[0-9]{2,}$", options: .regularExpression) { near[String(k[..<r.lowerBound]), default: []].append(n) }
    }

    static func low(_ s: String) -> String { s.precomposedStringWithCanonicalMapping.lowercased() }
    static func stem(_ s: String) -> String { (s as NSString).deletingPathExtension }
    private static func key(_ n: String) -> String { let l = low(n); return String(l.prefix { $0 != "." }) }
    private static func ext(_ n: String) -> String { (n as NSString).pathExtension.lowercased() }
    static func isMedia(_ n: String) -> Bool { let e = ext(n); return FileTypes.photo.contains(e) || FileTypes.raw.contains(e) || FileTypes.video.contains(e) || FileTypes.unsupported.contains(e) }
    static func isSidecar(_ n: String) -> Bool { FileTypes.sidecar.contains(ext(n)) }

    private func pool(_ n: String) -> [String] { near[Self.key(n)] ?? [] }
    /// The photos and videos here a sidecar with this name could belong to.
    func owners(of sidecar: String) -> [String] {
        let media = pool(sidecar).filter(Self.isMedia), base = Self.low(Self.stem(sidecar))
        // darktable: IMG_1.CR3.xmp, and IMG_1_01.CR3.xmp for a second edit of the same photo. clip.mov.xmp can also be from clip.mov.JPG.
        let own = media.filter { Self.low($0) == base || Self.low(Self.stem($0)) == base }
        if !own.isEmpty || Self.ext(sidecar) != "xmp" || !Self.isMedia(base) { return own }
        let s = Self.stem(base)
        guard let r = s.range(of: "_[0-9]{2,}$", options: .regularExpression) else { return [] }
        let first = s[..<r.lowerBound] + "." + (base as NSString).pathExtension
        return (near[Self.key(String(first))] ?? []).filter { Self.isMedia($0) && Self.low($0) == first }
    }
    private func mine(_ n: String, _ media: [String]) -> Bool {
        if media.contains(where: { $0.exact == n.exact }) { return true }
        // The same name with other accents or capitals is the same file only when there is just one of them.
        for alike in [{ $0 == n }, { Self.low($0) == Self.low(n) }] as [(String) -> Bool] where media.contains(where: alike) { return pool(n).filter(alike).count == 1 }
        return false
    }
    /// Another photo or video here could own a sidecar of this one: IMG_1.PNG next to IMG_1.JPG, clip.mov next to clip.mov.JPG. `side`: the sidecars it has.
    func rivals(of media: [String], _ side: [String] = []) -> [String] {
        guard let m = media.first else { return [] }
        func names(_ n: String) -> Set<String> { [Self.low(n), Self.low(Self.stem(n))] }
        let ours = media.reduce(into: Set<String>()) { $0.formUnion(names($1)) }
        return (pool(m).filter { Self.isMedia($0) && !ours.isDisjoint(with: names($0)) } + side.flatMap(owners)).filter { !mine($0, media) }
    }
    /// A name two files here answer to. FAT and ExFAT can do that, and then nobody can say which file is meant.
    func twice(_ names: [String]) -> String? { names.first { n in pool(n).filter { $0.exact == n.exact }.count > 1 } }
    /// Two sidecars with the same name but for capitals or accents. They could not both travel, and which one counts is not for us to say.
    private func alike(_ sidecar: String) -> Bool { pool(sidecar).filter { Self.low($0) == Self.low(sidecar) }.count > 1 }
    /// Why a shared sidecar stays.
    func why(_ sidecar: String) -> String { "another \(alike(sidecar) && owners(of: sidecar).count < 2 ? "file" : "photo") has the same name" }
    func sidecars(of media: [String]) -> (own: [String], shared: [String]) {
        guard let m = media.first else { return ([], []) }
        var own: [String] = [], shared: [String] = []
        for n in pool(m).sorted(by: { $0.exact < $1.exact }) where Self.isSidecar(n) {
            let who = owners(of: n), us = who.filter { mine($0, media) }
            if us.isEmpty { continue }
            if us.count == who.count, !alike(n) { own.append(n) } else { shared.append(n) }
        }
        return (own, shared)
    }

    static func of(_ media: [URL]) -> Family {
        guard let m = media.first else { return Family([]) }
        return Family(folder: m.deletingLastPathComponent(), stem: stem(m.lastPathComponent))
    }
    static func media(_ files: [URL]) -> [URL] { files.filter { !isSidecar($0.lastPathComponent) } }
}
