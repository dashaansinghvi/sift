import Foundation
import CoreGraphics
import Combine

extension String {
    /// Swift takes K and the sign for kelvin for one text. HFS+, FAT and ExFAT keep them as two files. So wherever a name stands for a file
    /// (a key, a "same one?"), this is compared: it is equal only for names that are one to Apple's file functions too, like é and e with an accent.
    var exact: String {
        if utf8.allSatisfy({ $0 < 128 }) { return self }
        let s = Disk.spelled(self); return s.utf8.allSatisfy { $0 < 128 } ? s : s + "//" + s.utf8.map { String(format: "%02x", $0) }.joined()
    }
}

enum Mark: String, Codable { case none, pick, reject }
enum Kind: String, Codable { case photo, video }
enum SendMode: String, Codable { case copy, move }

/// How picks are split into folders inside the destination.
enum SplitBy: String, Codable, CaseIterable {
    case none, day, album, stars, kind, shape
    var label: String {
        switch self {
        case .none: return "No folders"; case .day: return "Day"; case .album: return "Album"
        case .stars: return "Stars"; case .kind: return "Photo / video"; case .shape: return "Shape"
        }
    }
}
enum SortBy: String, Codable, CaseIterable {
    case time, newest, name, stars
    var label: String {
        switch self {
        case .time: return "Time taken"; case .newest: return "Newest first"
        case .name: return "File name"; case .stars: return "Most stars"
        }
    }
}
/// How the "All" view is divided into sections.
enum SectionBy: String, Codable, CaseIterable {
    case none, scene, day, hour, moment, shape, kind, stars, album
    var label: String {
        switch self {
        case .none: return "No sections"; case .scene: return "Scene"; case .day: return "Day"; case .hour: return "Hour"
        case .moment: return "Moment"; case .shape: return "Shape"; case .kind: return "Photo / video"
        case .stars: return "Stars"; case .album: return "Album"
        }
    }
}

struct SentFile: Codable, Equatable {
    var from: String, to: String
    var size: Int64, mtime: Double
    /// The same file was already in the folder before we got there, so it is never ours to remove.
    var adopted: Bool
    /// True when it was no longer the file Sift saw when the folder was opened.
    var changed: Bool? = nil
}
struct Delivery: Codable, Equatable {
    var mode: SendMode
    var folder: String
    var files: [SentFile]
    /// When a copy was sent. Unknown in older sessions.
    var time: Double? = nil
    func file(_ u: URL) -> SentFile? { files.first { $0.from.exact == u.path.exact } ?? files.first { Disk.sameFile($0.from, u.path) } }
    func goes(_ w: Want) -> Bool { mode == w.mode && (folder.exact == w.folder.exact || folder == w.folder && Disk.sameFile(folder, w.folder)) }
    /// The files of the photo that are not where they should be. Delivered means: none. One that is nowhere and was never sent does not count.
    func missing(_ own: [URL]) -> [URL] { own.filter { u in file(u).map { !Disk.there($0.to) } ?? Disk.there(u.path) } }
}
/// A file in the Trash: where it was, where it went, and enough to know it again.
struct Binned: Equatable {
    var from: String, to: String?
    var size: Int64, mtime: Double
}
struct Want: Equatable { var mode: SendMode; var folder: String }

struct Meta: Codable, Equatable {
    var duration: Double?
    var date: Date
    var w = 0, h = 0
    var iso: Int?, f: Double?, shutter: Double?, focal: Double?
    var camera: String?
}

final class Item: ObservableObject, Identifiable {
    let id: String              // `key` of its path in the source folder
    var files: [URL]            // main file first, then its RAW / sidecar companions
    let kind: Kind
    let meta: Meta
    var prints: [String: Disk.Print] = [:]      // how its photos and videos looked when the folder was opened, by path
    var node: UInt64?           // the number the disk gave the main file: it stays when the file gets another name
    let stamp: String           // size + date, so a reused card name is never mistaken for an old photo
    var moment = 0, scene = 0
    var momentIndex = 0, momentCount = 1
    @Published var mark: Mark = .none
    @Published var stars = 0
    @Published var album: String?
    @Published var sent: Delivery?
    @Published var problem: String?

    init(id: String, files: [URL], kind: Kind, meta: Meta, stamp: String) {
        self.id = id; self.files = files; self.kind = kind; self.meta = meta; self.stamp = stamp
    }
    /// The path in the source folder, made so that no two files ever have the same. Plain names stay as they are, so older sessions fit.
    static func key(_ path: String) -> String { path.contains("//") ? path : path.exact }
    static func path(_ u: URL, in root: URL) -> String { u.pathComponents.dropFirst(root.pathComponents.count).joined(separator: "/") }
    var name: String { files[0].lastPathComponent }
    var url: URL {
        if let s = sent, s.mode == .move, let f = s.files.first, f.from == files[0].path { return URL(fileURLWithPath: f.to) }
        return files[0]
    }
    var shape: String { meta.h > meta.w ? "Portrait" : meta.h == meta.w ? "Square" : "Landscape" }
    var dayKey: String { Fmt.day.string(from: meta.date) }
    /// Its photos and videos where they are now, and how each has to look to be the ones the user has seen.
    var held: [Engine.Held] {
        if let s = sent, s.mode == .move { return s.files.filter { !Family.isSidecar($0.to) }.map { Engine.Held(url: URL(fileURLWithPath: $0.to), print: $0.changed == true ? .changed : Disk.Print(size: $0.size, mtime: $0.mtime)) } }
        return Family.media(files).map { Engine.Held(url: $0, print: prints[$0.path] ?? .changed) }
    }
    var hasRaw: Bool { files.contains { FileTypes.raw.contains($0.pathExtension.lowercased()) } }
}

struct Record: Codable {
    var files: [String], kind: Kind, meta: Meta, stamp: String
    var mark: Mark, stars: Int, album: String?, sent: Delivery?
    var prints: [String: Disk.Print]? = nil
    var trashed: Bool? = nil    // the user put it in the Trash from Sift, so it is not missing
    var node: UInt64? = nil     // the file itself, by the number its disk gave it
}
struct SessionFile: Codable {
    var source: String
    var dest: String
    var mode: SendMode
    var splitBy: SplitBy
    var moveRejects: Bool
    var albums: [String]
    var current: String?
    var total: Int
    var sort: SortBy
    var section: SectionBy
    var records: [String: Record]
    var hadFirstPick: Bool? = nil
    var format: Int? = 1        // goes up when the file changes in a way an older Sift would misread
}

enum FileTypes {
    static let raw: Set<String> = ["cr3","cr2","crw","nef","nrw","arw","sr2","raf","dng","orf","rw2","pef","srw","3fr","iiq"]
    static let photo: Set<String> = ["jpg","jpeg","heic","heif","hif","png","tif","tiff","webp","gif","bmp"]
    static let video: Set<String> = ["mp4","mov","m4v"]
    static let sidecar: Set<String> = ["xmp","aae","thm"]
    /// Seen but not playable on a Mac without extra software. Counted and reported, never hidden silently.
    static let unsupported: Set<String> = ["avi","mts","m2ts","mkv","crm","braw","wmv","webm"]
}

enum Fmt {
    static let day: DateFormatter = { let d = DateFormatter(); d.locale = Locale(identifier: "en_US_POSIX"); d.dateFormat = "yyyy-MM-dd"; return d }()
    static let dayNice: DateFormatter = { let d = DateFormatter(); d.dateFormat = "EEE d MMM yyyy"; return d }()
    static let dayShort: DateFormatter = { let d = DateFormatter(); d.dateFormat = "d MMM"; return d }()
    static let time: DateFormatter = { let d = DateFormatter(); d.dateFormat = "h:mm a"; return d }()
    static let exif: DateFormatter = { let d = DateFormatter(); d.locale = Locale(identifier: "en_US_POSIX"); d.dateFormat = "yyyy:MM:dd HH:mm:ss"; return d }()
    /// A number out of a file, whatever is in there. `Int()` ends the app when it is infinite, no number at all, or too big.
    static func whole(_ d: Double) -> Int { d.isFinite ? Int(min(max(d, -1e15), 1e15)) : 0 }
    /// "1/250" or "0.8". Nil when the file says 0 seconds, which some files do.
    static func shutter(_ x: Double?) -> String? { x.flatMap { $0 > 0 ? $0 >= 0.4 ? String(format: "%.1f", $0) : "1/\(whole((1 / $0).rounded()))" : nil } }
    /// Manual lenses can report zero for values the camera does not know.
    static func aperture(_ x: Double?) -> String? {
        x.flatMap { $0.isFinite && $0 > 0 ? "f/" + String(format: "%g", ($0 * 10).rounded() / 10) : nil }
    }
    static func focal(_ x: Double?) -> String? {
        x.flatMap { $0.isFinite && $0 > 0 ? "\(whole($0)) mm" : nil }
    }
    static func clock(_ s: Double) -> String { let n = max(0, whole(s)); return String(format: "%d:%02d", n / 60, n % 60) }
    static func size(_ bytes: Int64) -> String { ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file) }
    static func plural(_ n: Int, _ one: String, _ many: String? = nil) -> String { "\(n) " + (n == 1 ? one : (many ?? one + "s")) }
}
