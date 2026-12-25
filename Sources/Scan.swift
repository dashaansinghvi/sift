import Foundation
import ImageIO
import AVFoundation

struct ScanResult { var items: [Item]; var unsupported: [String]; var unreadable = false }

enum Scanner {
    /// Two frames less than this many seconds apart belong to the same moment.
    static let momentGap = 2.0

    static func scan(_ root: URL, skip: [String], progress: @escaping (Int, Int) -> Void) -> ScanResult {
        let fm = FileManager.default
        do { _ = try fm.contentsOfDirectory(atPath: root.path) }
        catch { return ScanResult(items: [], unsupported: [], unreadable: true) }
        var unsupported: [String] = []
        var groups: [String: [URL]] = [:]
        var names: [String: [String]] = [:]         // everything that counts, by folder
        let rootPath = root.standardizedFileURL.path
        let en = fm.enumerator(at: URL(fileURLWithPath: rootPath), includingPropertiesForKeys: [.isRegularFileKey], options: [.skipsHiddenFiles, .skipsPackageDescendants])
        while let u = en?.nextObject() as? URL {
            if skip.contains(where: { $0 == u.path && Disk.sameFile($0, u.path) }) { en?.skipDescendants(); continue }
            let e = u.pathExtension.lowercased()
            if FileTypes.unsupported.contains(e) { unsupported.append(u.path); names[u.deletingLastPathComponent().path.exact, default: []].append(u.lastPathComponent); continue }
            guard FileTypes.photo.contains(e) || FileTypes.raw.contains(e) || FileTypes.video.contains(e) || FileTypes.sidecar.contains(e) else { continue }
            names[u.deletingLastPathComponent().path.exact, default: []].append(u.lastPathComponent)
            if !FileTypes.sidecar.contains(e) { groups[u.deletingPathExtension().path, default: []].append(u) }
        }
        var bundles: [(files: [URL], kind: Kind)] = []
        for urls in groups.values.flatMap(oneName) {
            func has(_ s: Set<String>) -> [URL] { urls.filter { s.contains($0.pathExtension.lowercased()) }.sorted { $0.path < $1.path } }
            let photos = has(FileTypes.photo), raws = has(FileTypes.raw)
            var videos = has(FileTypes.video)
            if !raws.isEmpty, let k = photos.firstIndex(where: { ["jpg","jpeg","heic","heif","hif"].contains($0.pathExtension.lowercased()) }) {
                bundles.append(([photos[k]] + raws, .photo))
                for (i, p) in photos.enumerated() where i != k { bundles.append(([p], .photo)) }
            } else {
                for r in raws { bundles.append(([r], .photo)) }
                for (i, p) in photos.enumerated() {
                    var f = [p]
                    if raws.isEmpty && i == 0 {
                        // iPhone Live Photo: the little .mov travels with the picture.
                        if p.pathExtension.lowercased() == "heic", let v = videos.firstIndex(where: { $0.pathExtension.lowercased() == "mov" }) { f.append(videos.remove(at: v)) }
                    }
                    bundles.append((f, .photo))
                }
            }
            for v in videos { bundles.append(([v], .video)) }
        }
        // Sidecars go to the one photo they can only belong to. The others are left out, and so left alone.
        let near = names.mapValues { Family($0) }
        for i in bundles.indices {
            let dir = bundles[i].files[0].deletingLastPathComponent()
            guard let own = near[dir.path.exact]?.sidecars(of: bundles[i].files.map(\.lastPathComponent)).own, !own.isEmpty else { continue }
            bundles[i].files += own.map { dir.appendingPathComponent($0) }
        }
        // A disk can give out one name twice. Those are two photos all the same.
        var times: [String: Int] = [:]
        let base = URL(fileURLWithPath: rootPath), ids = bundles.map { b -> String in let k = Item.key(Item.path(b.files[0], in: base)), n = (times[k] ?? 0) + 1; times[k] = n; return n == 1 ? k : "\(k)//\(n)" }
        progress(0, bundles.count)
        var out = [Item?](repeating: nil, count: bundles.count)
        let lock = NSLock(); var n = 0
        DispatchQueue.concurrentPerform(iterations: bundles.count) { i in
            autoreleasepool {
                let b = bundles[i], main = b.files[0]
                let inf = Engine.info(main.path)
                let item = Item(id: ids[i], files: b.files, kind: b.kind, meta: meta(main, b.kind, inf?.mtime ?? 0), stamp: "\(inf?.size ?? 0)-\(Int(inf?.mtime ?? 0))")
                item.node = Disk.node(main.path)
                for f in Family.media(b.files) { item.prints[f.path] = Disk.look(f.path) }
                lock.lock(); out[i] = item; n += 1; let c = n; lock.unlock()
                if c == bundles.count || c % 25 == 0 { progress(c, bundles.count) }
            }
        }
        return ScanResult(items: out.compactMap { $0 }.sorted { $0.id < $1.id }, unsupported: unsupported)
    }

    /// The files that have one name on their disk. Names that only look the same can be two there: K and the sign for kelvin. The disk is asked.
    private static func oneName(_ urls: [URL]) -> [[URL]] {
        func stem(_ u: URL) -> String { (u.path as NSString).deletingPathExtension }
        if Set(urls.map { stem($0).exact }).count < 2 { return [urls] }
        var out: [[URL]] = []
        for u in urls {
            if let k = out.firstIndex(where: { stem($0[0]).exact == stem(u).exact || Disk.sameFile(stem(u) + "." + $0[0].pathExtension, $0[0].path) }) { out[k].append(u) } else { out.append([u]) }
        }
        return out
    }
    static func meta(_ u: URL, _ kind: Kind, _ mtime: Double) -> Meta {
        var m = Meta(date: Date(timeIntervalSince1970: mtime))
        if kind == .video {
            let asset = AVURLAsset(url: u)
            let seconds = asset.duration.seconds
            m.duration = seconds.isFinite ? seconds : nil
            if let t = asset.tracks(withMediaType: .video).first {
                let s = t.naturalSize.applying(t.preferredTransform); m.w = Fmt.whole(abs(s.width)); m.h = Fmt.whole(abs(s.height))
            }
            return m
        }
        guard let s = CGImageSourceCreateWithURL(u as CFURL, nil), let p = CGImageSourceCopyPropertiesAtIndex(s, 0, nil) as? [CFString: Any] else { return m }
        let e = p[kCGImagePropertyExifDictionary] as? [CFString: Any] ?? [:]
        let t = p[kCGImagePropertyTIFFDictionary] as? [CFString: Any] ?? [:]
        m.w = p[kCGImagePropertyPixelWidth] as? Int ?? 0; m.h = p[kCGImagePropertyPixelHeight] as? Int ?? 0
        if let o = (p[kCGImagePropertyOrientation] as? NSNumber)?.intValue, o >= 5 { swap(&m.w, &m.h) }
        if let d = e[kCGImagePropertyExifDateTimeOriginal] as? String, let date = exifDate(d) {
            let sub = Double("0." + ((e[kCGImagePropertyExifSubsecTimeOriginal] as? String)?.trimmingCharacters(in: .whitespaces) ?? "0")) ?? 0
            m.date = date.addingTimeInterval(sub)
        }
        m.iso = (e[kCGImagePropertyExifISOSpeedRatings] as? [NSNumber])?.first?.intValue ?? (e[kCGImagePropertyExifRecommendedExposureIndex] as? NSNumber)?.intValue ?? (e[kCGImagePropertyExifISOSpeed] as? NSNumber)?.intValue
        m.f = (e[kCGImagePropertyExifFNumber] as? NSNumber)?.doubleValue
        m.shutter = (e[kCGImagePropertyExifExposureTime] as? NSNumber)?.doubleValue
        m.focal = (e[kCGImagePropertyExifFocalLength] as? NSNumber)?.doubleValue
        m.camera = t[kCGImagePropertyTIFFModel] as? String
        return m
    }
    private static let dl = NSLock()
    static func exifDate(_ s: String) -> Date? { dl.lock(); defer { dl.unlock() }; return Fmt.exif.date(from: s) }

    /// Numbers the moments: photos taken within a couple of seconds of each other, in the same shape.
    static func assignMoments(_ items: [Item]) {
        let s = items.sorted { $0.meta.date == $1.meta.date ? $0.id < $1.id : $0.meta.date < $1.meta.date }
        var groups: [[Item]] = []
        for it in s {
            if it.kind == .photo, let last = groups.last?.last, last.kind == .photo, it.meta.date.timeIntervalSince(last.meta.date) <= momentGap {
                groups[groups.count - 1].append(it)
            } else { groups.append([it]) }
        }
        // A pause of a minute or more starts a new scene.
        var scene = 0
        for (g, group) in groups.enumerated() {
            if g > 0, group[0].meta.date.timeIntervalSince(groups[g - 1].last!.meta.date) >= 60 { scene += 1 }
            for (i, it) in group.enumerated() { it.moment = g; it.momentIndex = i; it.momentCount = group.count; it.scene = scene }
        }
    }
}
