import Foundation
import CoreGraphics
import Combine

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
}
struct Delivery: Codable, Equatable {
    var mode: SendMode
    var folder: String
    var files: [SentFile]
    func file(_ u: URL) -> SentFile? { files.first { $0.from == u.path } ?? files.first { Engine.sameFile($0.from, u.path) } }
    /// The files of the photo that are not where they should be. Delivered means: none. One that is nowhere and was never sent does not count.
    func missing(_ own: [URL]) -> [URL] { own.filter { u in file(u).map { !Engine.there($0.to) } ?? Engine.there(u.path) } }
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
    let id: String              // path relative to the source folder
    let files: [URL]            // main file first, then its RAW / sidecar companions
    let kind: Kind
    let meta: Meta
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
    var name: String { files[0].lastPathComponent }
    var url: URL {
        if let s = sent, s.mode == .move, let f = s.files.first, f.from == files[0].path { return URL(fileURLWithPath: f.to) }
        return files[0]
    }
    var shape: String { meta.h > meta.w ? "Portrait" : meta.h == meta.w ? "Square" : "Landscape" }
    var dayKey: String { Fmt.day.string(from: meta.date) }
    var hasRaw: Bool { files.contains { FileTypes.raw.contains($0.pathExtension.lowercased()) } }
}

struct Record: Codable {
    var files: [String], kind: Kind, meta: Meta, stamp: String
    var mark: Mark, stars: Int, album: String?, sent: Delivery?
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
    static func clock(_ s: Double) -> String { let n = Int(max(0, s.isFinite ? s : 0)); return String(format: "%d:%02d", n / 60, n % 60) }
    static func plural(_ n: Int, _ one: String, _ many: String? = nil) -> String { "\(n) " + (n == 1 ? one : (many ?? one + "s")) }
}
