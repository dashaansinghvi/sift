import AppKit
import ImageIO
import AVFoundation

enum Size: String { case thumb, screen, full }

/// Decodes pictures ahead of time so the next one is already there when the key is pressed.
final class Loader {
    static let shared = Loader()
    private let thumbs = NSCache<NSString, CGImage>(), screens = NSCache<NSString, CGImage>(), fulls = NSCache<NSString, CGImage>()
    private let thumbQ = OperationQueue(), mainQ = OperationQueue()
    private var pending: [String: (op: Operation, done: [(CGImage?) -> Void])] = [:]   // main thread only
    var screenPixels: CGFloat = 3072

    /// Whole pictures and thumbnails may each take a sixteenth of the memory of this Mac. Counting them is not enough: one picture can be 400 MB.
    init(memory: UInt64 = ProcessInfo.processInfo.physicalMemory) {
        let share = Int(clamping: memory / 16)
        thumbs.countLimit = 4000; screens.countLimit = 64; screens.totalCostLimit = 400 * 1024 * 1024; fulls.countLimit = 6
        thumbs.totalCostLimit = share; fulls.totalCostLimit = share
        thumbQ.maxConcurrentOperationCount = 4; thumbQ.qualityOfService = .utility
        mainQ.maxConcurrentOperationCount = 4; mainQ.qualityOfService = .userInitiated
    }
    private func cache(_ s: Size) -> NSCache<NSString, CGImage> { s == .thumb ? thumbs : s == .screen ? screens : fulls }
    func cached(_ it: Item, _ s: Size) -> CGImage? { cache(s).object(forKey: it.id as NSString) }
    func reset() {
        pending.values.forEach { $0.op.cancel() }; pending = [:]
        [thumbs, screens, fulls].forEach { $0.removeAllObjects() }
    }

    func load(_ it: Item, _ s: Size, priority: Operation.QueuePriority = .normal, retry: Bool = true, done: ((CGImage?) -> Void)? = nil) {
        if let c = cached(it, s) { done?(c); return }
        let key = s.rawValue + "|" + it.id
        if var p = pending[key] {
            if priority.rawValue > p.op.queuePriority.rawValue { p.op.queuePriority = priority }
            if let d = done { p.done.append(d) }
            pending[key] = p; return
        }
        let url = it.url, kind = it.kind, px = screenPixels
        let op = BlockOperation()
        op.queuePriority = priority
        op.addExecutionBlock { [weak self, weak op] in
            guard let self, let op, !op.isCancelled else { return }
            let img = autoreleasepool { Self.decode(url, kind, s, px) }
            DispatchQueue.main.async {
                // A cancelled or replaced request must not answer for a newer one.
                guard let p = self.pending[key], p.op === op else { return }
                self.pending[key] = nil
                if let img { self.cache(s).setObject(img, forKey: it.id as NSString, cost: img.bytesPerRow * img.height) }
                else if retry {
                    // The file may have just been moved to the picks folder. Look again at its new place.
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { self.load(it, s, priority: priority, retry: false) { i in p.done.forEach { $0(i) } } }
                    return
                }
                p.done.forEach { $0(img) }
            }
        }
        pending[key] = (op, done.map { [$0] } ?? [])
        (s == .thumb ? thumbQ : mainQ).addOperation(op)
    }

    /// Keep only what is near the current photo in the queue; everything else is dropped.
    func focus(_ current: Item, high: [Item], low: [Item]) {
        let keep = Set(([current] + high + low).map { "screen|" + $0.id })
        for (k, p) in pending where k.hasPrefix("screen|") && !keep.contains(k) && !p.op.isExecuting {
            p.op.cancel(); pending[k] = nil
        }
        load(current, .screen, priority: .veryHigh)
        for it in high where it.id != current.id { load(it, .screen, priority: .high) }
        for it in low where it.id != current.id { load(it, .screen, priority: .low) }
    }

    static func decode(_ url: URL, _ kind: Kind, _ s: Size, _ px: CGFloat) -> CGImage? {
        let maxPx: CGFloat = s == .thumb ? 400 : s == .screen ? px : 20000
        if kind == .video {
            let g = AVAssetImageGenerator(asset: AVURLAsset(url: url))
            g.appliesPreferredTrackTransform = true; g.maximumSize = CGSize(width: min(maxPx, 1920), height: min(maxPx, 1920))
            g.requestedTimeToleranceBefore = .positiveInfinity; g.requestedTimeToleranceAfter = .positiveInfinity
            return (try? g.copyCGImage(at: CMTime(seconds: 0.5, preferredTimescale: 600), actualTime: nil)) ?? (try? g.copyCGImage(at: .zero, actualTime: nil))
        }
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        func make(_ always: Bool) -> CGImage? {
            CGImageSourceCreateThumbnailAtIndex(src, 0, [
                (always ? kCGImageSourceCreateThumbnailFromImageAlways : kCGImageSourceCreateThumbnailFromImageIfAbsent): true,
                kCGImageSourceThumbnailMaxPixelSize: maxPx,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceShouldCacheImmediately: true] as CFDictionary)
        }
        // RAW files carry a ready-made preview; use it when it is big enough, it is many times faster.
        if FileTypes.raw.contains(url.pathExtension.lowercased()), s != .full, let quick = make(false),
           CGFloat(max(quick.width, quick.height)) >= min(maxPx, 1500) { return quick }
        return make(true)
    }
}
