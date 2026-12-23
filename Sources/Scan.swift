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
        let rootPath = root.standardizedFileURL.path
        let en = fm.enumerator(at: URL(fileURLWithPath: rootPath), includingPropertiesForKeys: [.isRegularFileKey], options: [.skipsHiddenFiles, .skipsPackageDescendants])
        while let u = en?.nextObject() as? URL {
            if skip.contains(u.path) { en?.skipDescendants(); continue }
            let e = u.pathExtension.lowercased()
            if FileTypes.unsupported.contains(e) { unsupported.append(u.path); continue }
            guard FileTypes.photo.contains(e) || FileTypes.raw.contains(e) || FileTypes.video.contains(e) || FileTypes.sidecar.contains(e) else { continue }
            groups[u.deletingPathExtension().path, default: []].append(u)
        }
        var bundles: [(files: [URL], kind: Kind)] = []
        for (_, urls) in groups {
            func has(_ s: Set<String>) -> [URL] { urls.filter { s.contains($0.pathExtension.lowercased()) }.sorted { $0.path < $1.path } }
            let photos = has(FileTypes.photo), raws = has(FileTypes.raw), side = has(FileTypes.sidecar)
            var videos = has(FileTypes.video)
            if !raws.isEmpty, let main = photos.first(where: { ["jpg","jpeg","heic","heif","hif"].contains($0.pathExtension.lowercased()) }) {
                bundles.append(([main] + raws + side, .photo))
                for p in photos where p != main { bundles.append(([p], .photo)) }
            } else {
                for (i, r) in raws.enumerated() { bundles.append(([r] + (i == 0 ? side : []), .photo)) }
                for (i, p) in photos.enumerated() {
                    var f = [p]
                    if raws.isEmpty && i == 0 {
                        f += side
                        // iPhone Live Photo: the little .mov travels with the picture.
                        if p.pathExtension.lowercased() == "heic", let v = videos.first(where: { $0.pathExtension.lowercased() == "mov" }) { f.append(v); videos.removeAll { $0 == v } }
                    }
                    bundles.append((f, .photo))
                }
            }
            for (i, v) in videos.enumerated() { bundles.append(([v] + (i == 0 && photos.isEmpty && raws.isEmpty ? side : []), .video)) }
        }
        progress(0, bundles.count)
        var out = [Item?](repeating: nil, count: bundles.count)
        let lock = NSLock(); var n = 0
        DispatchQueue.concurrentPerform(iterations: bundles.count) { i in
            autoreleasepool {
                let b = bundles[i], main = b.files[0]
                let inf = Engine.info(main.path)
                let rel = String(main.path.dropFirst(rootPath.count + 1))
                let item = Item(id: rel, files: b.files, kind: b.kind, meta: meta(main, b.kind, inf?.mtime ?? 0), stamp: "\(inf?.size ?? 0)-\(Int(inf?.mtime ?? 0))")
                lock.lock(); out[i] = item; n += 1; let c = n; lock.unlock()
                if c == bundles.count || c % 25 == 0 { progress(c, bundles.count) }
            }
        }
        return ScanResult(items: out.compactMap { $0 }.sorted { $0.id < $1.id }, unsupported: unsupported)
    }

    static func meta(_ u: URL, _ kind: Kind, _ mtime: Double) -> Meta {
        var m = Meta(date: Date(timeIntervalSince1970: mtime))
        if kind == .video {
            let asset = AVURLAsset(url: u)
            let seconds = asset.duration.seconds
            m.duration = seconds.isFinite ? seconds : nil
            if let t = asset.tracks(withMediaType: .video).first {
                let s = t.naturalSize.applying(t.preferredTransform); m.w = Int(abs(s.width)); m.h = Int(abs(s.height))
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
