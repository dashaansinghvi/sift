import Foundation

struct EngineError: LocalizedError { let text: String; var errorDescription: String? { text } }

/// The only code that touches files. Rules it never breaks:
/// 1. Nothing is ever overwritten. 2. Nothing is deleted: a copy we made goes to the Bin, and only while the original exists.
/// 3. A file shows up in the destination only when it is complete. 4. A half-done step is rolled back.
enum Engine {
    static let fm = FileManager.default

    static func info(_ path: String) -> (size: Int64, mtime: Double)? {
        guard let a = try? fm.attributesOfItem(atPath: path) else { return nil }
        return ((a[.size] as? NSNumber)?.int64Value ?? 0, (a[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0)
    }

    /// Brings one item from where it is to where it should be. Returns the new state, plus the error if it stopped part way.
    static func reconcile(files: [URL], have: Delivery?, want: Want?) -> (Delivery?, Error?) {
        if let h = have, let w = want, h.mode == w.mode, h.folder == w.folder { return (have, nil) }
        if have == nil && want == nil { return (nil, nil) }
        do { if let h = have { try undo(h) } } catch { return (have, error) }
        guard let w = want else { return (nil, nil) }
        do { return (try send(files, w), nil) } catch { return (nil, error) }
    }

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
                    } else {
                        let part = dir.appendingPathComponent(".\(names[i]).part")
                        try? fm.removeItem(at: part)
                        do {
                            try fm.copyItem(at: src, to: part)
                            guard info(part.path)?.size == before.size else { throw EngineError(text: "\(src.lastPathComponent) did not copy fully") }
                            try fm.moveItem(at: part, to: to)
                        } catch { try? fm.removeItem(at: part); throw error }
                        if w.mode == .move {
                            do { try fm.removeItem(at: src) }
                            catch { try? fm.removeItem(at: to); throw EngineError(text: "\(src.lastPathComponent) can't be moved off this card or disk (locked?). Use Copy instead.") }
                        }
                    }
                }
                let after = info(to.path) ?? before
                done.append(SentFile(from: src.path, to: to.path, size: after.size, mtime: after.mtime, adopted: adopt.contains(i)))
            }
        } catch {
            if !done.isEmpty { try? undo(Delivery(mode: w.mode, folder: w.folder, files: done)) }
            throw error
        }
        return Delivery(mode: w.mode, folder: w.folder, files: done)
    }

    static func undo(_ d: Delivery) throws {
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
                guard !f.adopted, let now = info(f.to) else { continue }
                // Edited since we copied it: it is the user's work now, leave it.
                if now.size != f.size || abs(now.mtime - f.mtime) > 2 { continue }
                try fm.trashItem(at: to, resultingItemURL: nil)
            case .move:
                guard fm.fileExists(atPath: f.to) else { continue }
                try fm.createDirectory(at: from.deletingLastPathComponent(), withIntermediateDirectories: true)
                if sameVolume(to, from.deletingLastPathComponent()) { try fm.moveItem(at: to, to: from) }
                else {
                    try fm.copyItem(at: to, to: from)
                    guard info(from.path)?.size == info(to.path)?.size else { try? fm.removeItem(at: from); throw EngineError(text: "\(to.lastPathComponent) did not copy back fully") }
                    try fm.removeItem(at: to)
                }
            }
        }
        rmdir(d.folder) // only succeeds when the folder is empty
    }

    static func sameVolume(_ a: URL, _ b: URL) -> Bool {
        let x = try? a.resourceValues(forKeys: [.volumeIdentifierKey]).volumeIdentifier as? NSObject
        let y = try? b.resourceValues(forKeys: [.volumeIdentifierKey]).volumeIdentifier as? NSObject
        return x != nil && x == y
    }
}
