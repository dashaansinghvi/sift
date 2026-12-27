import AppKit
import Combine
import CryptoKit
import SwiftUI

enum Stage { case welcome, scanning, setup, cull }
enum ViewMode: String { case one, side, grid }
enum Filter: String, CaseIterable {
    case all, left, picked, rejected
    var label: String {
        switch self { case .all: return "All"; case .left: return "Left"; case .picked: return "Kept"; case .rejected: return "Dropped" }
    }
}
enum TypeFilter: String, CaseIterable { case all, photo, video }

struct Recent: Codable, Identifiable { var path: String; var total: Int; var seen: Int; var picked: Int; var id: String { path.exact } }
struct Toast: Equatable { var text: String; var bad = false; var reveal = false; var id = UUID() }
struct Section: Identifiable { var id: String; var title: String; var items: [Item] }
enum FinishAction: Equatable { case left(Int), show, done }

/// Photos put next to each other by hand, from any moments. While this is on, every key acts on these and on nothing else.
enum Compare: Equatable {
    case pinned(String, against: String)    // one stays, ← → change the other
    case chosen([String])                   // two to four, picked out in All
    static let limit = 4
    var ids: [String] {
        switch self { case let .pinned(p, a): return [p, a]; case let .chosen(l): return l }
    }
    var pinnedID: String? { if case let .pinned(p, _) = self { return p }; return nil }
}

enum PhotoZoom: Equatable {
    case fit, pixels, magnified(CGFloat)

    func size(fit: CGSize, pixels: CGSize, backingScale: CGFloat) -> CGSize {
        switch self {
        case .fit: return fit
        case .pixels: return CGSize(width: pixels.width / backingScale, height: pixels.height / backingScale)
        case let .magnified(scale): return CGSize(width: fit.width * scale, height: fit.height * scale)
        }
    }
}

final class ZoomState: ObservableObject {
    @Published var mode: PhotoZoom = .fit
    @Published var center = CGPoint(x: 0.5, y: 0.5)
    func reset() { mode = .fit; center = CGPoint(x: 0.5, y: 0.5) }
}

final class Store: ObservableObject {
    @Published var stage: Stage = .welcome
    @Published var scanVisible = false
    @Published var scanDone = 0
    @Published var scanTotal = 0
    @Published var sourceProblem: Problem?
    @Published var dismissedProblem: Problem?
    @Published var transferName: String?
    @Published var welcomeSelection = 0
    @Published var guideStep: Int?
    @Published var showKeyHints = !UserDefaults.standard.bool(forKey: "hideKeyHints") {
        didSet { UserDefaults.standard.set(!showKeyHints, forKey: "hideKeyHints") }
    }
    @Published var source = URL(fileURLWithPath: "/")
    @Published private(set) var items: [Item] = []
    @Published private(set) var visible: [Item] = []
    @Published private(set) var counts: [Filter: Int] = [:]
    @Published var currentID: String? { didSet { if currentID != oldValue { currentChanged(oldValue) } } }
    @Published var view: ViewMode = .side
    @Published var filter: Filter = .all { didSet { if filter != oldValue { refilter() } } }
    @Published var typeFilter: TypeFilter = .all { didSet { if typeFilter != oldValue { refilter() } } }
    @Published var minStars = 0 { didSet { if minStars != oldValue { refilter() } } }
    @Published var albumFilter: String? { didSet { if albumFilter != oldValue { refilter() } } }
    @Published var advanceAfterRating = UserDefaults.standard.bool(forKey: "advanceAfterRating") {
        didSet { UserDefaults.standard.set(advanceAfterRating, forKey: "advanceAfterRating") }
    }
    @Published var sort: SortBy = .time { didSet { if sort != oldValue { recompute(); save() } } }
    @Published var section: SectionBy = .day { didSet { if section != oldValue { save() } } }
    @Published var dest = URL(fileURLWithPath: "/")
    @Published private(set) var mode: SendMode = .copy
    @Published var splitBy: SplitBy = .none
    @Published private(set) var moveRejects = false
    @Published private(set) var copyOnly = false
    @Published var albums: [String] = []
    @Published var finished = false
    @Published var pending = 0
    @Published var toast: Toast?
    @Published var flashID = UUID()
    private(set) var decidedIDs: Set<String> = []       // the frames the edge flash belongs to
    var testHold: Double?                               // test only: slows the flash and the reflow enough for a picture
    @Published private(set) var pulseID = UUID()        // the same flash on the status line, when the decided photo is gone
    private(set) var pulseMark: Mark = .pick
    @Published private(set) var chipMark: Mark?         // the colour on the result chip: kept or dropped
    @Published private(set) var compareReflow = false
    @Published private(set) var compare: Compare?
    @Published private(set) var chosen: [String] = []   // photos marked in All for comparing
    private var compareFrom: ViewMode = .side           // where Esc goes back to
    private var compareSpot = 0                         // the candidate's place, for when a filter has dropped it
    @Published var flashedKey: String?
    @Published private(set) var cardRemoved = false
    @Published private(set) var cardPulse = UUID()
    @Published private(set) var shootName = ""
    @Published var recents: [Recent] = []
    @Published var cards: [URL] = []
    @Published var showHelp = false
    @Published var showSend = false     // the picks popover
    @Published var moreOptions = false  // its "More options", and the same ones in setup
    @Published var dropping = false
    @Published var fullScreen = false
    @Published var barsHidden = UserDefaults.standard.bool(forKey: "barsHidden") { didSet { UserDefaults.standard.set(barsHidden, forKey: "barsHidden") } }
    @Published var lastAction = ""
    @Published private(set) var noticeIsNewest = false   // of the notice and the result chip, which one came last
    @Published private(set) var momentsLeft = 0
    @Published private(set) var momentTotal = 0
    private var closing = false, multiDay = false
    private var pace: [Double] = [], elapsed = 0.0, lastDecision: Date?
    /// Asked when photos we had moved are found back in their folder. True means start fresh.
    var askRestored: (Int) -> Bool = { n in
        if SelfTest.quiet("the question about photos that are back") { return false }
        let a = NSAlert(); a.messageText = "\(Fmt.plural(n, "photo is", "photos are")) back in this folder"
        a.informativeText = "You put back what \(Brand.name) had moved out. Start fresh, or keep your earlier choices? Keeping them moves the photos out again."
        a.addButton(withTitle: "Start fresh"); a.addButton(withTitle: "Keep my choices")
        return a.runModal() == .alertFirstButtonReturn
    }
    static let gridSizes: [CGFloat] = [120, 160, 190, 240, 320]
    @Published var gridSizeIndex = UserDefaults.standard.object(forKey: "gridSize") as? Int ?? 2 {
        didSet { UserDefaults.standard.set(gridSizeIndex, forKey: "gridSize") }
    }
    var gridSize: CGFloat { Self.gridSizes[min(max(0, gridSizeIndex), Self.gridSizes.count - 1)] }
    @Published var gridColumns = 5
    let zoom = ZoomState()
    let video = VideoModel()
    let tools = Tools()

    private var byID: [String: Item] = [:]
    private var order: [String: Int] = [:]
    private struct Edit {
        struct State { let item: Item; let mark: Mark, stars: Int, album: String? }
        var current: String?
        var states: [State]
        var caption = ""
        var compare: Compare?
        var trash: TrashBatch?
    }
    /// The photos of one trip to the Trash, and where their files are now.
    private final class TrashBatch {
        var parts: [(item: Item, files: [Binned])]
        init(_ items: [Item]) { parts = items.map { ($0, []) } }
    }
    struct TrashAsk: Equatable { var photos: Int, files: Int, bytes: Int64, skipped: Int, videos = 0; var what: String { Store.count(photos, videos: videos, "dropped ") } }
    /// "3 photos", "1 video", "5 photos and videos".
    static func count(_ n: Int, videos v: Int, _ word: String = "") -> String { v == 0 ? Fmt.plural(n, word + "photo") : v == n ? Fmt.plural(n, word + "video") : "\(n) \(word)photos and videos" }
    private static func count(_ l: [Item], _ word: String = "") -> String { count(l.count, videos: l.filter { $0.kind == .video }.count, word) }
    /// The one question before rejects go to the Trash. True means go.
    var askTrash: (TrashAsk) -> Bool = { q in
        if SelfTest.quiet("the question before the Trash") { return false }
        let a = NSAlert()
        a.messageText = "Move \(q.what) to the Trash?"
        a.informativeText = "\(Fmt.plural(q.files, "file")), \(Fmt.size(q.bytes)). RAW, JPEG and sidecar files of a photo go together. ⌘Z brings them back while this folder is open. After that, use Put Back in the Trash."
            + (q.skipped > 0 ? " \(Fmt.plural(q.skipped, "dropped file")) with a problem will stay." : "")
        a.addButton(withTitle: "Move to Trash"); a.addButton(withTitle: "Cancel")
        return a.runModal() == .alertFirstButtonReturn
    }
    @Published private var trashID: UUID?      // set from the question until the last file has landed
    private(set) var trashWords = ""           // what is going on meanwhile
    private func state(_ i: Item) -> Edit.State { Edit.State(item: i, mark: i.mark, stars: i.stars, album: i.album) }
    private var undoStack: [Edit] = []
    private var redoStack: [Edit] = []
    private var resultID = UUID()
    private var fileJobs: [String: Int] = [:]
    @Published private var deliveryProblems: [String: Problem] = [:]     // only `trouble` changes it
    private var hadFirstPick = false
    private var firstPickToast: String?                 // waits while the guide hides toasts
    private var cardVolume: URL?
    private var cardUUID: String?
    var testTransferDelay = 0.0
    private let engineQ = DispatchQueue(label: "sift.files", qos: .userInitiated)
    private var saveWork: DispatchWorkItem?, unsaved: Date?     // since when something is not saved
    private var asides: [String] = []
    private var scanID: UUID?
    private var stale: [String: Record] = [:]   // files we know about but can't see now; kept so nothing is forgotten
    private var lastAlbum: String?
    private let home: URL

    init(home: URL? = nil) {
        self.home = home ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Sift")
        loadRecents(); findCards()
        let c = NSWorkspace.shared.notificationCenter
        for n in [NSWorkspace.didMountNotification, NSWorkspace.didUnmountNotification] { c.addObserver(forName: n, object: nil, queue: .main) { [weak self] _ in self?.findCards() } }
    }

    var current: Item? { currentID.flatMap { byID[$0] } }
    var currentIndex: Int? { currentID.flatMap { order[$0] } }
    var picked: [Item] { items.filter { $0.mark == .pick } }
    var hasDetailFilters: Bool { typeFilter != .all || minStars > 0 || albumFilter != nil }
    var isFiltered: Bool { filter != .all || hasDetailFilters }
    var barsOn: Bool { !barsHidden || view == .grid || visible.isEmpty }
    var onCameraCard: Bool { cardVolume != nil }
    /// The card's name as it was when opened: after the card is out, its path no longer answers for it.
    private var cardName: String?
    var sourceName: String { cardName ?? source.lastPathComponent }
    static func volumeName(_ url: URL) -> String {
        (try? url.resolvingSymlinksInPath().resourceValues(forKeys: [.volumeNameKey]).volumeName) ?? url.lastPathComponent
    }
    var destinationPath: String { (dest.path as NSString).abbreviatingWithTildeInPath }
    /// The picks folder as the status line names it. "Picks" alone says nothing, so it comes with its shoot.
    var destinationName: String {
        let parts = dest.pathComponents
        return dest.lastPathComponent == "Picks" && parts.count > 2 ? parts.suffix(2).joined(separator: "/") : dest.lastPathComponent
    }
    var destinationLabel: String { "\(mode == .copy ? "Copy" : "Move") to \(destinationName)" }
    var pastTense: String { mode == .copy ? "copied" : "moved" }
    var modeDescription: String {
        if copyOnly { return "Copy only. Nothing \(onCameraCard ? "on the card" : "in this folder") is moved or deleted." }
        return mode == .copy
            ? "A copy goes to the picks folder. Your original stays where it is."
            : "The photo itself goes to the picks folder. ⌘Z or ‘Put everything back’ brings it back."
    }
    var deliveredCount: Int {
        picked.filter(isDone).count
    }
    /// The photo is where the user wants it, whole, and nothing is being done with it. Every "copied", "waiting" and "All done" comes from here.
    private func isDone(_ i: Item) -> Bool {
        guard i.problem == nil, fileJobs[i.id] == nil else { return false }
        if i.mark == .none, i.sent == nil { return true }
        guard let w = want(i) else { return i.sent == nil }
        return i.sent?.goes(w) == true && (pending > 0 || missing(i) == nil)     // the disk is asked once all is sent
    }
    /// Photos files are being moved or copied for right now.
    var busy: [Item] { items.filter { fileJobs[$0.id] != nil } }
    /// Photos that are not where the user wants them, with nothing under way to change that and no problem known.
    var waiting: [Item] { pending > 0 ? [] : items.filter { $0.problem == nil && !isDone($0) } }
    /// A file of this photo that is not with it where it was sent. The one question behind every count, message and Try again.
    private func missing(_ i: Item) -> URL? {
        guard let s = i.sent, let main = s.files.first else { return nil }
        return s.missing(i.files).first { u in
            guard s.mode == .copy, Family.isSidecar(u.lastPathComponent), s.file(u) == nil else { return true }
            // An XMP file another app made after the copy was sent is no missing file.
            return !Disk.there((main.to as NSString).deletingPathExtension + "." + u.pathExtension) && !Disk.made(u.path, after: main.to, s.time)
        }
    }
    var problems: Int { deliveryProblems.count }
    /// What is wrong, in the words for these photos: "1 pick", "not copied".
    var problemWords: (who: String, what: String) {
        let w = words(items.filter { deliveryProblems[$0.id] != nil })
        return (w.who, w.verb.map { "not \($0)" } ?? "with a problem")
    }
    /// How to call these photos, and what has to be done with them when that is one thing: "2 picks", "copied".
    func words(_ list: [Item]) -> (who: String, verb: String?) {
        let all = { (m: Mark) in list.allSatisfy { $0.mark == m } }, verbs = Set(list.map { want($0).map { $0.mode == .copy ? "copied" : "moved" } ?? "put back" })
        return (all(.pick) ? Fmt.plural(list.count, "pick") : Self.count(list, all(.reject) ? "dropped " : ""), verbs.count == 1 ? verbs.first! : nil)
    }
    var problem: Problem? { sourceProblem ?? items.lazy.compactMap { self.deliveryProblems[$0.id] }.first }
    /// The problem to put a banner up for, anywhere: not one the user has dismissed.
    var bannerProblem: Problem? { problem.flatMap { dismissedProblem == $0 ? nil : $0 } }
    var hasBanner: Bool { cardRemoved || bannerProblem != nil }
    /// Where the current photo is, as the status line says it.
    var positionText: String? { current.map(position) }
    func position(of c: Item) -> String {
        "Moment \(c.moment + 1) of \(momentTotal) · \(c.kind == .video ? "video" : "photo") \(c.momentIndex + 1) of \(c.momentCount)"
    }
    // The words for ↓ and ⏎, the same on the hint line and in the guide. A moment of one photo has no "these".
    var loneMoment: Bool { current?.momentCount == 1 }
    var downWord: String {
        if let compare {
            return compare.pinnedID != nil ? "Drop" : sideItems.contains { $0.mark == .pick } ? "Drop the rest" : "None of these"
        }
        guard view == .side, let c = current else { return "Drop" }
        if visible.contains(where: { $0.moment == c.moment && $0.mark == .pick }) { return loneMoment ? "Next" : "Drop the rest" }
        return loneMoment ? "Drop" : "None of these"
    }
    var enterWord: String { loneMoment && compare == nil ? "Keep" : "Only this one" }
    var sessionMinutes: Int { Int(elapsed / 60) }
    var filterText: String {
        let parts = [filter == .all ? nil : filter.label, hasDetailFilters ? detailText : nil].compactMap { $0 }
        return parts.isEmpty ? Filter.all.label : parts.joined(separator: " · ")
    }
    /// The filters that have no tab of their own.
    var detailText: String {
        [minStars == 0 ? nil : "★\(minStars)+",
         typeFilter == .all ? nil : typeFilter == .photo ? "Only photos" : "Only videos",
         albumFilter].compactMap { $0 }.joined(separator: " · ")
    }
    var timeLeft: String? {
        guard pace.count >= 8, momentsLeft > 0 else { return nil }
        let s = pace.suffix(40).reduce(0, +) / Double(min(40, pace.count)) * Double(momentsLeft)
        return s < 60 ? "under a minute left" : "about \(Int((s / 60).rounded())) min left"
    }
    /// Runs when no file is on its way any more, so what is saved always matches the disk.
    private func whenIdle(_ f: @escaping () -> Void) {
        if pending == 0 { f(); return }
        closing = true; say("Finishing \(Fmt.plural(pending, "file"))")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { self.whenIdle(f) }
    }

    // MARK: opening a folder

    private func sessionURL(_ src: URL) -> URL {
        let h = SHA256.hash(data: Data(src.path.utf8)).prefix(12).map { String(format: "%02x", $0) }.joined()
        return home.appendingPathComponent("sessions/\(h).json")
    }
    func findCards() {
        let v = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: nil, options: [.skipHiddenVolumes]) ?? []
        let previous = cards
        cards = v.filter(Engine.hasDCIM)
        if previous != cards { resetWelcomeSelection() }
        if let volume = cardVolume {
            let uuid = try? volume.resourceValues(forKeys: [.volumeUUIDStringKey]).volumeUUIDString
            cardRemoved = !Engine.hasDCIM(volume) || (cardUUID != nil && cardUUID != uuid)
        }
    }
    var welcomeRecents: [Recent] {
        recents.filter { $0.seen < $0.total } + recents.filter { $0.seen >= $0.total }
    }
    private func resetWelcomeSelection() { welcomeSelection = 0 }
    func openHighlighted() {
        if cards.indices.contains(welcomeSelection) { openCard(cards[welcomeSelection]); return }
        let n = welcomeSelection - cards.count
        if welcomeRecents.indices.contains(n) { open(URL(fileURLWithPath: welcomeRecents[n].path)) }
    }
    func openCard(_ volume: URL) {
        open(volume.appendingPathComponent("DCIM", isDirectory: true), reconcileOnOpen: false)
    }
    static func shootDestination(_ name: String, pictures: URL) -> URL? {
        let clean = name.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
            .trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ".")))
        guard !clean.isEmpty else { return nil }
        return pictures.appendingPathComponent(clean, isDirectory: true).appendingPathComponent("Picks", isDirectory: true)
    }
    func renameShoot(_ name: String) {
        shootName = name
        guard onCameraCard, stage == .setup, !cardRemoved else { return }
        let pictures = FileManager.default.urls(for: .picturesDirectory, in: .userDomainMask)[0]
        if let d = Self.shootDestination(name, pictures: pictures) { dest = d }
    }
    static func defaultDest(_ src: URL) -> URL {
        let onMac = Engine.sameDisk(src, FileManager.default.homeDirectoryForCurrentUser)
        let parent = src.deletingLastPathComponent()
        if onMac, FileManager.default.isWritableFile(atPath: parent.path) { return parent.appendingPathComponent(src.lastPathComponent + " picks") }
        // A card or outside disk: picks land on the Mac, where the editing happens.
        return FileManager.default.urls(for: .picturesDirectory, in: .userDomainMask)[0].appendingPathComponent("\(src.lastPathComponent) \(Fmt.day.string(from: Date())) picks")
    }
    /// Folders next to the source that already look like a place for picks.
    func suggestedDests() -> [URL] {
        let parent = source.deletingLastPathComponent()
        let kids = (try? FileManager.default.contentsOfDirectory(at: parent, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles])) ?? []
        return kids.filter { u in
            let n = u.lastPathComponent.lowercased()
            let words = source.lastPathComponent.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber }).filter { $0.count > 3 && !["photo", "photos", "video", "videos"].contains($0) }
            return u != Self.defaultDest(source) && u.path != source.path && (n.contains("select") || n.contains("pick")) && words.contains { n.contains($0) } && ((try? u.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false)
        }.sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    func open(_ url: URL, reconcileOnOpen: Bool = true, rescue: Bool = false, done: (() -> Void)? = nil) {
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir) else { say("That folder is not there any more", bad: true); return }
        let src = (isDir.boolValue ? url : url.deletingLastPathComponent()).standardizedFileURL
        whenIdle { self.rescued = rescue ? src : nil; self.begin(src, reconcileOnOpen: reconcileOnOpen, done) }
    }
    private func begin(_ src: URL, reconcileOnOpen: Bool, _ done: (() -> Void)?) {
        closeNow()
        let id = UUID()
        scanID = id
        source = src; stage = .scanning
        if let values = try? src.resourceValues(forKeys: [.volumeURLKey, .volumeIsReadOnlyKey]) {
            if let volume = values.volume, Engine.hasDCIM(volume) {
                cardVolume = volume; cardName = Self.volumeName(volume)
                cardUUID = try? volume.resourceValues(forKeys: [.volumeUUIDStringKey]).volumeUUIDString
            }
            copyOnly = cardVolume != nil || values.volumeIsReadOnly == true || !FileManager.default.isWritableFile(atPath: src.path)
        }
        note(src, settled: false)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
            if self.scanID == id { self.scanVisible = true }
        }
        var read = (try? Data(contentsOf: sessionURL(src))).flatMap { try? JSONDecoder().decode(SessionFile.self, from: $0) }
        // Everything below counts on a photo to have a file, and on a delivery to have one too.
        if let all = read?.records { read!.records = all.compactMapValues { r in
            guard let main = r.files.first, !Family.isSidecar(main) else { return nil }
            var r = r
            r.stars = min(5, max(0, r.stars))
            if r.sent?.files.isEmpty == true { r.sent = nil }
            return r
        } }
        let old = read
        let skip = [old?.dest, rejectsFolder.path].compactMap { $0 }.filter { $0 != src.path }
        DispatchQueue.global(qos: .userInitiated).async {
            let r = Scanner.scan(src, skip: skip) { n, t in
                DispatchQueue.main.async {
                    if self.scanID == id { self.scanDone = max(self.scanDone, n); self.scanTotal = t }
                }
            }
            DispatchQueue.main.async {
                if self.scanID == id {
                    self.scanID = nil
                    self.finishOpen(src, r, old, reconcileOnOpen: reconcileOnOpen)
                }
                done?()
            }
        }
    }

    private func finishOpen(_ src: URL, _ r: ScanResult, _ old: SessionFile?, reconcileOnOpen: Bool) {
        if r.unreadable {
            stage = .welcome; sourceProblem = .unreadable; note(nil)
            return
        }
        var all = r.items, restored: [Item] = [], lost = 0
        let near = Dictionary(grouping: r.items) { Self.stem($0.files[0].path) }
        var records = Dictionary((old?.records ?? [:]).map { (Item.key($0.key), $0.value) }, uniquingKeysWith: { a, _ in a })
        // A photo that got other capitals since, in its name or in the name of its RAW, is the same photo and keeps what the user chose.
        // Whether it is, the disk says: by both names, or by the number of the file. One in the Trash is never matched to another file.
        for (id, rec) in records where rec.trashed != true {
            func out(_ s: Delivery) -> Bool { s.mode == .move && s.files.contains { Disk.there($0.to) && !Disk.there($0.from) } }
            guard let it = (near[Self.stem(rec.files[0])] ?? []).first(where: { i in
                i.stamp == rec.stamp && (i.id == id || records[i.id] == nil && Family.low(i.files[0].path) == Family.low(rec.files[0]) && (Disk.sameFile(rec.files[0], i.files[0].path) || !Disk.there(rec.files[0]) && rec.node != nil && rec.node == i.node))
            }), it.id != id || rec.files.contains(where: { f in !it.files.contains { $0.path.exact == f.exact } }), it.id == id || !(rec.sent.map(out) ?? false) else { continue }
            func now(_ p: String) -> String { it.files.first { Family.low($0.path) == Family.low(p) }?.path ?? p }
            var new = rec; new.files = rec.files.map(now)
            if let s = rec.sent { for k in s.files.indices { new.sent!.files[k].from = now(s.files[k].from) } }
            if it.id != id { records[id] = nil }
            records[it.id] = new
        }
        Family.remember(r.items.flatMap { $0.files.map(\.path) } + r.unsupported + records.values.flatMap(\.files))
        let seen = Dictionary(all.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        for (id, rec) in records {
            if let it = seen[id] {
                guard it.stamp == rec.stamp, rec.trashed != true || rec.node == it.node else { continue }   // same name, different photo (card was reused)
                it.take(rec)
                if let s = rec.sent, s.mode == .move {
                    let out = s.files.filter { Disk.there($0.to) && !Disk.there($0.from) }
                    if !out.isEmpty {       // the photo is home, but not all of its files are
                        it.files += out.map { URL(fileURLWithPath: $0.from) }; it.sent = Delivery(mode: .move, folder: s.folder, files: out); still(it, out[0])
                    }
                    if s.files[0].from == rec.files[0] { restored.append(it) }      // the user put it back by hand
                }
                else {
                    it.sent = rec.sent
                    if it.mark == .pick, let f = rec.sent?.files.first, !Disk.there(f.to) { trouble(it, .missing); lost += 1 }
                }
            } else if let s = rec.sent, s.mode == .move, let f = s.files.first, Disk.there(f.to), rec.trashed != true || Disk.node(f.to) == rec.node && Disk.look(f.to) == Disk.Print(size: f.size, mtime: f.mtime) {
                let it = Item(id: id, files: rec.files.map { URL(fileURLWithPath: $0) }, kind: rec.kind, meta: rec.meta, stamp: rec.stamp)
                it.take(rec); it.sent = s; it.node = rec.node
                add(it, to: &all, near, records)
            } else { stale[id] = rec; if rec.sent?.mode == .move, rec.trashed != true { lost += 1 } }
        }
        Scanner.assignMoments(all)
        items = all; byID = Dictionary(all.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        hadFirstPick = old?.hadFirstPick ?? all.contains { $0.mark == .pick }
        if let o = old {
            dest = URL(fileURLWithPath: o.dest); mode = o.mode; splitBy = o.splitBy; moveRejects = o.moveRejects
            albums = o.albums; sort = o.sort; section = o.section
        } else {
            dest = Self.defaultDest(src)
            let d = UserDefaults.standard
            mode = SendMode(rawValue: d.string(forKey: "mode") ?? "") ?? .copy
            splitBy = SplitBy(rawValue: d.string(forKey: "splitBy") ?? "") ?? .none
            moveRejects = d.bool(forKey: "moveRejects"); albums = []; sort = .time; section = .scene
            if !Engine.sameDisk(src, dest) { mode = .copy }
            if !Engine.sameDisk(src, rejectsFolder) { moveRejects = false }
        }
        multiDay = Set(all.map(\.dayKey)).count > 1; momentTotal = Set(all.map(\.moment)).count
        findStrays(near, records)
        guard !items.isEmpty else {
            stage = .welcome; note(nil)
            say(!r.unsupported.isEmpty ? "Only video types this Mac can't play were found there" : "No photos or videos in that folder", bad: true); return
        }
        for i in items where i.problem == nil && i.sent != nil {
            if want(i) == nil { if let f = i.sent?.files.first(where: { !$0.adopted && Disk.there($0.to) }) { still(i, f) } }
            else if let u = missing(i) { apart(i, u) }
        }
        if copyOnly { mode = .copy; moveRejects = false }
        recompute()
        currentID = old?.current.flatMap { byID[Item.key($0)]?.id } ?? visible.first?.id
        if !r.unsupported.isEmpty { say("\(Fmt.plural(r.unsupported.count, "video")) of a type this Mac can't play was left out") }
        if old != nil {
            stage = .cull
            // Finder and camera-card opens load the session without replaying file operations.
            if reconcileOnOpen && !copyOnly {
                if !restored.isEmpty {
                    if askRestored(restored.count) { for i in restored { i.mark = .none }; recompute(); currentID = visible.first?.id }
                    else { for i in restored where i.problem != nil && want(i) != nil { sync(i, again: true) } }     // only part of it had come home: all of it goes out again
                }
                resync()
                saveNow()
            }
            if lost > 0 && problem == nil { say("\(Fmt.plural(lost, "photo is", "photos are")) no longer where \(Brand.name) put \(lost == 1 ? "it" : "them")", bad: true) }
            if !UserDefaults.standard.bool(forKey: "firstRunGuideDone") { showGuide() }
            else { announceDestination() }
        } else if cardVolume == nil && UserDefaults.standard.bool(forKey: "startedOnce") {
            start(); announceDestination()
        } else {
            stage = .setup
            if onCameraCard { renameShoot("Shoot \(Fmt.dayShort.string(from: Date()))") }
        }
        for it in visible { Loader.shared.load(it, .thumb, priority: .low) }
        if rescued != src { note(src, settled: true) }
        else {
            say(Self.rescueMessage(sourceName, saved: old != nil), bad: true)
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.trust) { if self.rescued == src, self.openNow { self.rescued = nil; self.note(src, settled: true) } }
        }
    }

    // MARK: when Sift stops without being quit

    /// The folder that is open. Written when it opens and emptied when it is closed or Sift quits, so what is still there at the next start was cut off.
    private struct OpenNote: Codable { var path: String; var settled: Bool; var pid: Int32 }
    private var noteURL: URL { home.appendingPathComponent("open.json") }
    private var noted: String?, rescued: URL?
    private var openNow: Bool { stage == .cull || stage == .setup }
    /// A folder that was just brought back counts as safe after this many seconds. If it stops Sift again before that, it is not opened a third time.
    static var trust = 20.0
    /// `settled`: it did open. A folder that stopped Sift while it was opening is named the next time, never opened by itself.
    private func note(_ u: URL?, settled: Bool = false) {
        if u == nil, noted == nil { return }
        noted = u?.path
        let d = u.flatMap { try? JSONEncoder().encode(OpenNote(path: $0.path, settled: settled, pid: getpid())) } ?? Data()
        try? Disk.keep(d, in: noteURL)
    }
    func quitting() { rescued = nil; note(nil) }
    static func rescueMessage(_ name: String, saved: Bool) -> String {
        let suffix = saved ? " as it was last saved" : ""
        return "\(Brand.name) stopped unexpectedly. This is \(name)\(suffix)."
    }
    /// At the start: when Sift was stopped the last time, reopen the folder without moving or copying files.
    func rescue(_ done: (() -> Void)? = nil) {
        guard let o = (try? Data(contentsOf: noteURL)).flatMap({ try? JSONDecoder().decode(OpenNote.self, from: $0) }), stage == .welcome, noted == nil else { done?(); return }
        // Another Sift has it open right now.
        if o.pid != getpid(), let a = NSRunningApplication(processIdentifier: o.pid), a.bundleIdentifier == Bundle.main.bundleIdentifier { done?(); return }
        noted = o.path; note(nil)
        let u = URL(fileURLWithPath: o.path), name = u.lastPathComponent, stopped = "\(Brand.name) stopped unexpectedly"
        guard o.settled else { say("\(stopped) while it opened \(name).", bad: true); done?(); return }
        guard FileManager.default.fileExists(atPath: o.path) else { say("\(stopped). \(name) is not there now.", bad: true); done?(); return }
        open(u, reconcileOnOpen: false, rescue: true, done: done)
    }
    static func gone(_ i: Item) -> String { "\(i.name) is no longer in the picks folder" }
    /// If the Mac stopped in the middle of a move, the file is in the picks folder but nobody wrote that down. Find it again.
    private func findStrays(_ near: [String: [Item]], _ records: [String: Record]) {
        for (id, r) in stale where r.sent?.mode != .move && r.mark != .none && r.trashed != true {
            let it = Item(id: id, files: r.files.map { URL(fileURLWithPath: $0) }, kind: r.kind, meta: r.meta, stamp: r.stamp)
            it.take(r); it.prints = r.prints ?? [:]; it.node = r.node
            guard let w = want(it), w.mode == .move else { continue }
            let sent = it.files.compactMap { f -> SentFile? in
                let copy = r.sent?.file(f), to = w.folder + "/" + (copy.map { ($0.to as NSString).lastPathComponent } ?? f.lastPathComponent)      // stopped between Copy and Move
                if copy?.adopted == true { return nil }
                guard !Disk.there(f.path), let i = Engine.info(to) else { return nil }
                return SentFile(from: f.path, to: to, size: i.size, mtime: i.mtime, adopted: false, changed: Family.isSidecar(to) || r.prints?[f.path].map { $0 == i } ?? true ? nil : true)
            }
            // FAT writes even seconds only, so there one second more or less is the same date.
            guard let main = sent.first, main.from == r.files[0], ["\(main.size)-\(Int(main.mtime))", "\(main.size)-\(Int(main.mtime) + 1)"].contains(r.stamp) else { continue }
            it.sent = Delivery(mode: .move, folder: w.folder, files: sent)
            add(it, to: &items, near, records); stale[id] = nil
        }
        byID = Dictionary(items.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        Scanner.assignMoments(items)
    }
    /// A photo that is out, from the session. A file of it that is still here is not a photo of its own.
    private func add(_ it: Item, to all: inout [Item], _ near: [String: [Item]], _ records: [String: Record]) {
        for i in near[Self.stem(it.files[0].path)] ?? [] where records[i.id] == nil && i.files.allSatisfy({ u in it.files.contains { Disk.sameFile($0.path, u.path) } }) { all.removeAll { $0 === i } }
        all.append(it)
    }
    private static func stem(_ path: String) -> String { Family.low((path as NSString).deletingPathExtension) }
    private func still(_ i: Item, _ f: SentFile) { let u = URL(fileURLWithPath: f.to); trouble(i, .other("\(u.lastPathComponent) is still in \(u.deletingLastPathComponent().lastPathComponent).")) }
    private func apart(_ i: Item, _ u: URL) { trouble(i, .other("\(u.lastPathComponent) is not in \(URL(fileURLWithPath: i.sent!.folder).lastPathComponent) with \(i.name).")) }
    /// The one place that says a photo has a problem, or none any more. The count, the banner and the finish screen all follow from it.
    private func trouble(_ i: Item, _ p: Problem?, _ text: String? = nil) {
        if p != nil { dismissedProblem = nil }
        let t = p.map { p -> String in if case .other(let t) = p { return t }; return text ?? Self.gone(i) }
        if i.problem != t { i.problem = t }
        if deliveryProblems[i.id] != p { deliveryProblems[i.id] = p }
    }
    func start() {
        let d = UserDefaults.standard
        d.set(true, forKey: "startedOnce"); d.set(splitBy.rawValue, forKey: "splitBy")
        stage = .cull; save()
        if !d.bool(forKey: "firstRunGuideDone") { showGuide() }
        updateVideo()
    }
    private func announceDestination() {
        say("Picks are \(pastTense) to \(destinationPath)", long: true)
    }
    func showGuide() {
        guard stage == .cull, !visible.isEmpty else { return }
        showHelp = false; showSend = false; finished = false
        endCompare(); chosen = []; setView(.side); guideStep = 1
    }
    func advanceGuide() {
        if guideStep == 1 { guideStep = 2 }
        else if guideStep == 3 { endGuide() }
    }
    private func announceFirstPick(_ text: String) {
        // Toasts are hidden under the guide, so it would run out unseen. It is shown when the guide closes.
        if guideStep != nil { firstPickToast = text; return }
        hadFirstPick = true
        say(text, reveal: true)
    }
    func endGuide() {
        guideStep = nil
        if let text = firstPickToast { firstPickToast = nil; announceFirstPick(text); scheduleSave() }
        UserDefaults.standard.set(true, forKey: "firstRunGuideDone")
        if finished { video.pause() }
    }
    func closeSession() { whenIdle { self.closeNow() } }
    private func closeNow() {
        scanID = nil; scanVisible = false; scanDone = 0; scanTotal = 0
        sourceProblem = nil; dismissedProblem = nil; cardVolume = nil; cardName = nil; cardUUID = nil; cardRemoved = false; shootName = ""
        compare = nil; chosen = []; trashID = nil; asides = []
        guideStep = nil; showHelp = false; showSend = false; moreOptions = false; toast = nil; firstPickToast = nil; chipMark = nil; decidedIDs = []
        deliveryProblems = [:]; fileJobs = [:]; transferName = nil; redoStack = []
        if stage == .cull { saveNow() }
        note(nil)
        video.stop(); Loader.shared.reset(); Pixels.reset(); stale = [:]; undoStack = []; finished = false; closing = false; pace = []; elapsed = 0; lastDecision = nil; lastAction = ""
        items = []; visible = []; byID = [:]; order = [:]; currentID = nil; copyOnly = false; zoom.reset(); view = ViewMode(rawValue: UserDefaults.standard.string(forKey: "view") ?? "") ?? .side
        filter = .all; typeFilter = .all; minStars = 0; albumFilter = nil; stage = .welcome; loadRecents(); resetWelcomeSelection()
    }
    func chooseFolder() {
        if SelfTest.quiet("choose a folder") { return }
        let p = NSOpenPanel(); p.canChooseDirectories = true; p.canChooseFiles = false; p.prompt = "Open"; p.message = "Choose a folder or a camera card"
        if p.runModal() == .OK, let u = p.url { open(u) }
    }
    func chooseDest() -> URL? {
        if SelfTest.quiet("choose a picks folder") { return nil }
        let p = NSOpenPanel(); p.canChooseDirectories = true; p.canChooseFiles = false; p.canCreateDirectories = true
        p.prompt = "Use this folder"; p.message = "Where should your picks go?"; p.directoryURL = dest.deletingLastPathComponent()
        guard p.runModal() == .OK, let u = p.url?.standardizedFileURL else { return nil }
        if Disk.sameFile(u.resolvingSymlinksInPath().path, source.resolvingSymlinksInPath().path) { say("Picks need a different folder from the photos", bad: true); return nil }
        if let volume = cardVolume, Engine.sameDisk(u, volume) {
            say("Choose a picks folder off the camera card", bad: true)
            return nil
        }
        return u
    }

    // MARK: what is on screen

    private func matches(_ i: Item) -> Bool {
        switch filter { case .all: break; case .left: if i.mark != .none { return false }; case .picked: if i.mark != .pick { return false }; case .rejected: if i.mark != .reject { return false } }
        if typeFilter == .photo && i.kind != .photo || typeFilter == .video && i.kind != .video { return false }
        if i.stars < minStars { return false }
        if let a = albumFilter, i.album != a { return false }
        return true
    }
    func recompute() {
        let t: (Item, Item) -> Bool = { $0.meta.date == $1.meta.date ? $0.id < $1.id : $0.meta.date < $1.meta.date }
        var v = items.filter(matches)
        switch sort {
        case .time: v.sort(by: t)
        case .newest: v.sort { t($1, $0) }
        case .name: v.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        case .stars: v.sort { $0.stars == $1.stars ? t($0, $1) : $0.stars > $1.stars }
        }
        visible = v
        order = Dictionary(v.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { a, _ in a })
        var c: [Filter: Int] = [.all: items.count, .left: 0, .picked: 0, .rejected: 0]
        for i in items { c[i.mark == .none ? .left : i.mark == .pick ? .picked : .rejected]! += 1 }
        counts = c
        momentsLeft = Set(items.filter { $0.mark == .none }.map(\.moment)).count
    }
    private func refilter() {
        guard !items.isEmpty else { return }
        endCompare()
        finished = false; recompute()
        chosen.removeAll { order[$0] == nil }
        if currentIndex == nil { currentID = visible.first?.id }
    }
    func clearFilters() {
        let selection = currentID
        filter = .all
        typeFilter = .all
        minStars = 0
        albumFilter = nil
        if let selection, order[selection] != nil { currentID = selection }
    }
    private func currentChanged(_ old: String?) {
        guard let it = current else { compare = nil; video.stop(); return }
        // The photo in focus is always one of the compared ones: a click elsewhere brings that photo in, or ends it.
        if let c = compare, !c.ids.contains(it.id) {
            if let p = c.pinnedID { compare = .pinned(p, against: it.id) } else { endCompare() }
        }
        // Only frames that stay may glide into place. A new moment is swapped in with no animation.
        // While comparing, the zoom stays: seeing the same spot in the next photo is the point.
        if compare == nil {
            if let o = old.flatMap({ byID[$0] }), o.moment != it.moment { compareReflow = false }
            if let o = old.flatMap({ byID[$0] }), o.moment != it.moment || it.momentCount == 1 { zoom.reset() }
        }
        finished = false
        prefetch()
        updateVideo()
        scheduleSave()
    }
    func prefetch() {
        if let compare, let c = current {
            var high = sideItems, low: [Item] = []
            if case let .pinned(p, a) = compare {
                let ahead = candidates(1, pinned: p, from: a), back = candidates(-1, pinned: p, from: a)
                high += ahead.prefix(4); low = Array(back.prefix(2))
            }
            Loader.shared.focus(c, high: high, low: low)
            return
        }
        guard let i = currentIndex else { return }
        let c = visible[i]
        let adjacent = Array(visible[max(0, i - 2)..<min(visible.count, i + 6)])
        if view == .side {
            let offsets = visible[i...].map(\.moment)
            var next: [Int] = []
            for m in offsets where m != c.moment && !next.contains(m) {
                next.append(m)
                if next.count == 2 { break }
            }
            let high = visible.filter { $0.moment == c.moment || next.contains($0.moment) }
            let previous = visible[..<i].last(where: { $0.moment != c.moment })?.moment
            let low = visible.filter { $0.moment == previous }
            Loader.shared.focus(c, high: high, low: low)
        } else {
            Loader.shared.focus(c, high: Array(adjacent.filter { $0.id != c.id }.prefix(5)), low: adjacent)
        }
    }
    /// Rejected frames remain inspectable when explicitly selected or shown by a filter.
    var sideItems: [Item] {
        if let compare { return compare.ids.compactMap { byID[$0] } }
        guard let c = current else { return [] }
        return visible.filter { $0.moment == c.moment && ($0.mark != .reject || $0.id == c.id || filter == .rejected) }
    }
    var sidePage: ArraySlice<Item> {
        let all = sideItems
        let selected = all.firstIndex { $0.id == currentID } ?? 0
        return all.dropFirst(max(0, selected - 3)).prefix(4)
    }
    var sideRemaining: Int { sideItems.count - sidePage.endIndex }
    func showMoreTiles() {
        let frames = sideItems
        if frames.indices.contains(sidePage.endIndex) { currentID = frames[sidePage.endIndex].id }
    }

    func sections() -> [Section] {
        if section == .none { return [Section(id: "all", title: "", items: visible)] }
        var out: [Section] = [], at: [String: Int] = [:]
        for i in visible {
            let (k, title) = sectionKey(i)
            if let n = at[k] { out[n].items.append(i) } else { at[k] = out.count; out.append(Section(id: k, title: title, items: [i])) }
        }
        return out
    }
    private func sectionKey(_ i: Item) -> (String, String) {
        switch section {
        case .none: return ("", "")
        case .day: return (i.dayKey, Fmt.dayNice.string(from: i.meta.date))
        case .hour:
            let h = Calendar.current.component(.hour, from: i.meta.date)
            func n(_ x: Int) -> String { "\(x % 12 == 0 ? 12 : x % 12) \(x % 24 < 12 ? "AM" : "PM")" }
            return ("\(i.dayKey)-\(h)", "\(Fmt.dayShort.string(from: i.meta.date)), \(n(h)) to \(n(h + 1))")
        case .scene:
            return ("s\(i.scene)", (multiDay ? Fmt.dayShort.string(from: i.meta.date) + ", " : "") + Fmt.time.string(from: i.meta.date))
        case .moment: return ("m\(i.moment)", "\(Fmt.time.string(from: i.meta.date))" + (i.momentCount > 1 ? "  ·  \(i.momentCount) frames" : ""))
        case .shape: return (i.shape, i.shape)
        case .kind: return (i.kind.rawValue, i.kind == .photo ? "Photos" : "Videos")
        case .stars: return ("\(i.stars)", i.stars == 0 ? "No stars" : String(repeating: "★", count: i.stars))
        case .album: return (i.album ?? "", i.album ?? "No album")
        }
    }

    // MARK: moving around

    func go(_ d: Int) {
        if compare != nil { compareStep(d); return }
        guard let i = currentIndex else { return }
        if finished { if d < 0 { finished = false }; return }
        let n = i + d
        if n >= visible.count { finished = true; video.pause() } else if n >= 0 { currentID = visible[n].id }
    }
    func goMoment(_ d: Int) {
        if compare != nil { compareStep(d, moment: true); return }
        guard let i = currentIndex else { return }
        let m = visible[i].moment
        if d > 0 {
            if let n = visible[i...].first(where: { $0.moment != m }) { currentID = n.id } else { finished = true }
        } else {
            guard let p = visible[..<i].last(where: { $0.moment != m }) else { return }
            currentID = visible.first(where: { $0.moment == p.moment })?.id
        }
    }
    private func sideStep(_ d: Int) {
        if compare != nil { compareStep(d); return }
        let s = sideItems
        guard let k = s.firstIndex(where: { $0.id == currentID }) else { return }
        if s.indices.contains(k + d) { currentID = s[k + d].id } else { goMoment(d) }
    }
    /// Moves on from `from`, using the order from before the change (marked photos may have just left the view).
    private func advance(_ old: [Item], from: Int, where ok: (Item) -> Bool = { _ in true }) {
        if let n = old[(from + 1)...].first(where: { order[$0.id] != nil && ok($0) }) { currentID = n.id; return }
        if currentIndex == nil { currentID = visible.last?.id }
        finished = true; video.pause()
    }

    // MARK: comparing any photos

    /// V: this photo stays on the left while ← → bring in the others. In All it marks the photo for comparing instead.
    func togglePin() {
        guard !finished, let c = current else { return }
        if view == .grid { choose(c); return }
        if compare != nil { endCompare(); return }
        guard let n = (candidates(1, pinned: c.id, from: c.id) + candidates(-1, pinned: c.id, from: c.id)).first else {
            tell("Nothing to compare it with", record: false); return
        }
        startCompare(.pinned(c.id, against: n.id), focus: n.id)
    }
    /// C: from All with photos marked, those side by side. Otherwise the moment, as always.
    func openSide() {
        let ids = chosen.filter { order[$0] != nil }.sorted { order[$0]! < order[$1]! }
        guard view == .grid, ids.count > 1 else { setView(.side); return }
        startCompare(.chosen(ids), focus: ids.contains(currentID ?? "") ? currentID! : ids[0])
    }
    func gridClick(_ i: Item, add: Bool, range: Bool) {
        if add {
            if chosen.isEmpty, let c = current, c.id != i.id { chosen = [c.id] }
            choose(i); currentID = i.id
        } else if range, let c = current {
            let all = sections().flatMap(\.items)
            guard let a = all.firstIndex(where: { $0.id == c.id }), let b = all.firstIndex(where: { $0.id == i.id }) else { return }
            let run = a <= b ? Array(all[a...b]) : all[b...a].reversed()
            chosen = run.prefix(Compare.limit).map(\.id)
            if run.count > Compare.limit { tellLimit() }
        } else { chosen = []; currentID = i.id }
    }
    func clearChosen() { chosen = [] }
    private func choose(_ i: Item) {
        if let k = chosen.firstIndex(of: i.id) { chosen.remove(at: k) }
        else if chosen.count == Compare.limit { tellLimit() }
        else { chosen.append(i.id) }
    }
    private func tellLimit() { tell("Compare up to \(Compare.limit) photos at once", record: false) }

    private func startCompare(_ c: Compare, focus: String) {
        if compare == nil { compareFrom = view }
        chosen = []; compare = c
        if view != .side { view = .side }      // set directly: comparing must not change the view the user starts in next time
        if currentID == focus { prefetch() } else { currentID = focus }
        updateVideo()
    }
    func endCompare() {
        guard compare != nil else { return }
        compare = nil; compareReflow = false; zoom.reset()
        if view == .side { view = compareFrom }
        if currentIndex == nil { currentID = visible.first?.id }
        prefetch(); updateVideo()
    }
    /// The photos that can stand next to the pinned one, nearest first. Rejected ones are passed over, as in a moment.
    private func candidates(_ d: Int, pinned: String, from id: String) -> [Item] {
        let ok: (Item) -> Bool = { $0.id != pinned && ($0.mark != .reject || self.filter == .rejected) }
        let i = order[id]
        if d > 0 { return visible.dropFirst(i.map { $0 + 1 } ?? compareSpot).filter(ok) }
        return visible.prefix(i ?? compareSpot).reversed().filter(ok)
    }
    private func compareStep(_ d: Int, moment: Bool = false) {
        guard let compare else { return }
        switch compare {
        case let .pinned(p, a):
            let l = candidates(d, pinned: p, from: a), m = byID[a]?.moment
            if let n = moment ? l.first(where: { $0.moment != m }) : l.first { currentID = n.id }
            else { tell("No more photos this way", record: false) }
        case let .chosen(ids):
            if let k = ids.firstIndex(of: currentID ?? ""), ids.indices.contains(k + d) { currentID = ids[k + d] }
        }
    }
    /// The next photo against the pinned one, looking on from where the last one was. With none left, comparing ends.
    private func nextCandidate(pinned p: String, after a: String, old: [Item]) {
        let at = old.firstIndex { $0.id == a } ?? compareSpot - 1
        if let n = old.dropFirst(at + 1).first(where: { $0.id != p && order[$0.id] != nil && ($0.mark != .reject || filter == .rejected) }) {
            compare = .pinned(p, against: n.id); currentID = n.id
        } else { currentID = p; endCompare() }
    }
    private func keepSpot(_ old: [Item]) {
        if case let .pinned(_, a) = compare, let k = old.firstIndex(where: { $0.id == a }) { compareSpot = k }
    }
    private func compareDecide(_ m: Mark, stay: Bool) {
        guard !closing, !cardRemoved, let c = current, let compare else { return }
        let old = visible, tiles = onScreen
        var flashed = false
        defer { if flashed { confirm(c, m, tiles) } }
        keepSpot(old)
        if c.mark != m {
            if m == .reject, compare.pinnedID == nil { compareReflow = true }
            apply([(c, m)]); blink([c]); flashed = true; tell(m == .pick ? "Kept" : "Dropped", m)
        }
        switch compare {
        case let .pinned(p, a):
            if c.id == a { if m == .reject || !stay { nextCandidate(pinned: p, after: a, old: old) } }
            else if m == .reject { currentID = a; endCompare() }
        case let .chosen(ids):
            let k = ids.firstIndex(of: c.id) ?? 0
            if m == .reject {
                let rest = ids.filter { $0 != c.id }
                if rest.isEmpty { endCompare() }
                else { self.compare = .chosen(rest); currentID = rest[min(k, rest.count - 1)] }
            } else if let n = (ids[(k + 1)...] + ids[..<k]).first(where: { byID[$0]?.mark == Mark.none }) { currentID = n }
        }
    }
    /// Return while comparing: this one stays, the others on screen are out. Frames of their moments that are not shown are not touched.
    private func compareKeepOnly() {
        guard !closing, !cardRemoved, let c = current, let compare else { return }
        let old = visible, tiles = onScreen, shown = sideItems
        var flashed = false
        defer { if flashed { confirm(c, .pick, tiles) } }
        keepSpot(old)
        let l = shown.map { ($0, $0.id == c.id ? Mark.pick : .reject) }
        if l.contains(where: { $0.0.mark != $0.1 }) {
            apply(l); blink(shown); flashed = true
            tell(l.count == 1 ? "Kept 1 photo" : "Kept 1, dropped \(l.count - 1)", .pick)
        }
        if case let .pinned(_, a) = compare { nextCandidate(pinned: c.id, after: a, old: old) } else { endCompare() }
    }
    /// Down while comparing: with a pinned photo it rejects the one in focus. Otherwise none of the shown ones, picks stay.
    private func compareNone() {
        guard !closing, !cardRemoved, let c = current, let compare else { return }
        if compare.pinnedID != nil { compareDecide(.reject, stay: false); return }
        let shown = sideItems, out = shown.filter { $0.mark != .pick }, tiles = onScreen
        if out.contains(where: { $0.mark != .reject }) {
            apply(out.map { ($0, .reject) }); blink(out)
            tell(shown.count > out.count ? "Kept \(shown.count - out.count), dropped \(out.count)"
                 : out.count == 1 ? "Dropped 1 photo" : "Dropped \(out.count)", .reject)
            endCompare(); confirm(c, .reject, tiles)
        } else { endCompare() }
    }

    // MARK: deciding

    private func remember(_ list: [Item]) {
        redoStack.removeAll()
        undoStack.append(Edit(current: currentID, states: list.map(state), compare: compare))
        if undoStack.count > 500 { undoStack.removeFirst() }
    }
    private func apply(_ all: [(Item, Mark)]) {
        let list = all.filter { $0.0.mark != $0.1 }
        guard !list.isEmpty else { return }
        remember(list.map(\.0))
        for (i, m) in list { i.mark = m; sync(i) }
        let before = momentsLeft
        recompute(); scheduleSave()
        // Pace counts only time spent deciding, not breaks.
        let now = Date(); if let l = lastDecision, momentsLeft < before { let t = now.timeIntervalSince(l); if t < 60 { elapsed += t; pace.append(t / Double(before - momentsLeft)) } }
        if momentsLeft < before || lastDecision == nil { lastDecision = now }
    }
    private func tell(_ text: String, _ mark: Mark? = nil, record: Bool = true) {
        if record, !undoStack.isEmpty { undoStack[undoStack.count - 1].caption = text }
        let id = UUID()
        resultID = id; lastAction = text; chipMark = mark; noticeIsNewest = false
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
            if self.resultID == id { self.lastAction = "" }
        }
    }
    private func blink(_ list: [Item]) {
        decidedIDs = Set(list.map(\.id)); flashID = UUID()
    }
    /// The next photo is on stage on the key itself, so the flash never waits for the decided one. It stays on the
    /// photo when that is still up (a tile X removes takes its own red edge with it). When the decided photo is
    /// already gone, the colour pulses on the status line, never on the next photo.
    private func confirm(_ focus: Item, _ mark: Mark, _ tiles: [Item]) {
        guard view != .grid else { return }
        let gone: Bool
        if view == .one { gone = currentID != focus.id }
        else {
            let shown = Set(sidePage.map(\.id))
            let left = tiles.filter { decidedIDs.contains($0.id) && !shown.contains($0.id) }
            gone = (compare == nil ? current?.moment != focus.moment : !shown.contains(focus.id) && !compareReflow)
                || !(left.isEmpty || compareReflow && left.map(\.id) == [focus.id])
        }
        guard gone else { return }
        pulseMark = mark; pulseID = UUID()
    }
    private var onScreen: [Item] { view == .side ? Array(sidePage) : [] }

    /// Never takes a mark away: that is U.
    func decide(_ m: Mark, stayInMoment: Bool = false) {
        if compare != nil { compareDecide(m, stay: stayInMoment); return }
        guard !finished, !closing, !cardRemoved, let c = current, let i = currentIndex else { return }
        let old = visible, side = view == .side ? sideItems : [], tiles = onScreen
        var flashed = false
        defer { if flashed { confirm(c, m, tiles) } }
        if c.mark != m {
            if view == .side && m == .reject { compareReflow = true }
            apply([(c, m)]); blink([c]); flashed = true; tell(m == .pick ? "Kept" : "Dropped", m)
        }
        if view == .grid { if currentIndex == nil { advance(old, from: i) } else { goQuiet(1) }; return }
        if view == .side, !side.isEmpty {
            // Stay in the moment while a frame is still open, then move on. Never onto a dropped frame of this one.
            let k = side.firstIndex { $0.id == c.id } ?? 0
            let open = (side[(k + 1)...] + side[..<k]).first { $0.mark == .none && order[$0.id] != nil }
            if let o = open { currentID = o.id } else if !stayInMoment || currentIndex == nil { advance(old, from: i) { $0.moment != c.moment } }
            return
        }
        if !stayInMoment || currentIndex == nil { advance(old, from: i) }
    }
    /// The down arrow: throws out what is on screen and not kept.
    func noneOfThese() { if view == .side { dropMoment() } else { decide(.reject) } }
    private func goQuiet(_ d: Int) { if let i = currentIndex, visible.indices.contains(i + d) { currentID = visible[i + d].id } }

    /// Enter: this frame wins its moment, the others are out, on to the next moment.
    func keepOnly() {
        if compare != nil { compareKeepOnly(); return }
        guard !finished, !closing, !cardRemoved, let c = current, let i = currentIndex else { return }
        let old = visible, tiles = onScreen
        var flashed = false
        defer { if flashed { confirm(c, .pick, tiles) } }
        if filter != .picked {      // while looking at the picks, Enter only moves on
            let l = old.filter { $0.moment == c.moment }.map { ($0, $0.id == c.id ? Mark.pick : .reject) }
            let changed = l.contains { $0.0.mark != $0.1 }
            let dropped = l.filter { $0.1 == .reject }.count
            if changed {
                apply(l); blink(l.map(\.0)); flashed = true
                tell(l.count == 1 ? "Kept 1 photo" : "Kept 1, dropped \(dropped)", .pick)
            }
        }
        if view == .grid && currentIndex != nil { if let n = visible[(currentIndex! + 1)...].first(where: { $0.moment != c.moment }) { currentID = n.id }; return }
        advance(old, from: i) { $0.moment != c.moment }
    }
    /// Nothing more to keep here. Frames already picked stay picked.
    func dropMoment() {
        if compare != nil { compareNone(); return }
        guard !finished, !closing, !cardRemoved, let c = current, let i = currentIndex else { return }
        let old = visible, all = old.filter { $0.moment == c.moment }, out = all.filter { $0.mark != .pick }, tiles = onScreen
        var flashed = false
        defer { if flashed { confirm(c, .reject, tiles) } }
        if filter != .picked, out.contains(where: { $0.mark != .reject }) {
            apply(out.map { ($0, .reject) }); blink(out); flashed = true
            tell(all.count > out.count ? "Kept \(all.count - out.count), dropped \(out.count)"
                 : out.count == 1 ? "Dropped 1 photo" : "Dropped \(out.count)", .reject)
        }
        advance(old, from: i) { $0.moment != c.moment }
    }
    func dropAll(_ list: [Item]) {
        guard !closing, !cardRemoved, compare == nil else { return }
        let out = list.filter { $0.mark == .none }
        guard !out.isEmpty else { return }
        apply(out.map { ($0, .reject) }); tell("Dropped \(out.count)", .reject)
        if currentIndex == nil { currentID = visible.first?.id }
    }
    /// Every file goes home and every mark is cleared. One undo reverses it.
    func putBack() {
        guard !cardRemoved, !closing else { return }
        let l = items.filter { $0.mark != .none }
        guard !l.isEmpty else { say("Nothing to put back"); return }
        showSend = false; endCompare(); filter = .all; apply(l.map { ($0, .none) }); lastAction = ""; finished = false
        let away = undoStack.flatMap { $0.trash?.parts.map(\.item) ?? [] }, binned = away.count
        currentID = visible.first?.id
        say(binned == 0 ? "Everything is back. ⌘Z undoes this."
            : "Everything here is back. \(Self.count(away, "dropped ")) \(binned == 1 ? "is" : "are") still in the Trash.", long: true)
    }
    func clearMark() {
        guard !closing, !cardRemoved, let c = current, c.mark != .none else { return }
        let old = visible, i = currentIndex ?? 0
        keepSpot(old)
        apply([(c, .none)]); tell("Mark cleared")
        if currentIndex == nil, compare == nil { advance(old, from: i) }
    }
    func rate(_ n: Int, advanceImmediately: Bool = false) {
        guard !finished, !closing, !cardRemoved, let c = current, let i = currentIndex ?? (compare == nil ? nil : 0) else { return }
        let old = visible
        keepSpot(old)
        let stars = n
        guard stars != c.stars else { return }
        remember([c]); c.stars = stars
        tell(stars == 0 ? "Rating cleared" : String(repeating: "★", count: stars))
        if splitBy == .stars { sync(c) }
        recompute(); scheduleSave()
        if compare != nil { if stars > 0 && (advanceImmediately || advanceAfterRating) { compareStep(1) } }
        else if currentIndex == nil || (stars > 0 && (advanceImmediately || advanceAfterRating)) {
            advance(old, from: i)
        }
    }
    func setAlbum(_ a: String?) {
        guard !closing, !cardRemoved, let c = current, c.album != a else { return }
        let old = visible, i = currentIndex ?? 0
        keepSpot(old)
        remember([c]); c.album = a; if a != nil { lastAlbum = a }
        if splitBy == .album { sync(c) }
        recompute(); scheduleSave(); if currentIndex == nil, compare == nil { advance(old, from: i) }
    }
    func albumKey(_ n: Int) {
        guard albums.indices.contains(n) else { return }
        setAlbum(current?.album == albums[n] ? nil : albums[n]); if let a = current?.album { say("In \(a)") }
    }
    func newAlbum() {
        if SelfTest.quiet("New album") { return }
        let a = NSAlert(); a.messageText = "New album"; a.informativeText = "For example Portraits, Food, For Instagram."
        a.addButton(withTitle: "Add"); a.addButton(withTitle: "Cancel")
        let f = NSTextField(frame: NSRect(x: 0, y: 0, width: 240, height: 24)); a.accessoryView = f; a.window.initialFirstResponder = f
        guard a.runModal() == .alertFirstButtonReturn else { return }
        addAlbum(f.stringValue)
    }
    func addAlbum(_ raw: String) {
        let n = raw.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-").trimmingCharacters(in: CharacterSet(charactersIn: " ."))
        guard !n.isEmpty else { return }
        if !albums.contains(n) { albums.append(n) }
        setAlbum(n)
    }
    func undo() {
        guard !closing, !cardRemoved, guideStep == nil, stage == .cull else { return }
        guard trashID == nil else { tell("Files are still on their way", record: false); return }
        guard let edit = undoStack.popLast() else { tell("Nothing to undo", record: false); return }
        if let batch = edit.trash { restore(batch, current: edit.current); return }
        redoStack.append(revert(edit, label: "Undone"))
    }
    func redo() {
        guard !closing, !cardRemoved, guideStep == nil, stage == .cull else { return }
        guard trashID == nil else { tell("Files are still on their way", record: false); return }
        guard let edit = redoStack.popLast() else { tell("Nothing to redo", record: false); return }
        undoStack.append(revert(edit, label: "Redone"))
    }
    private func revert(_ edit: Edit, label: String) -> Edit {
        let inverse = Edit(current: edit.current, states: edit.states.map { state($0.item) }, caption: edit.caption, compare: edit.compare)
        // A photo that could not come back from the Trash is out of the list. Its marks are left alone.
        for s in edit.states where byID[s.item.id] === s.item { s.item.mark = s.mark; s.item.stars = s.stars; s.item.album = s.album; sync(s.item) }
        finished = false; recompute()
        // What was decided while comparing is taken back with the same photos on screen, so the change is always seen.
        if let was = edit.compare, was.ids.allSatisfy({ byID[$0] != nil }) {
            if compare == nil { compareFrom = view }
            chosen = []; compare = was
            if view != .side { view = .side }
        } else { endCompare() }
        if let c = edit.current, byID[c] != nil { if compare == nil, order[c] == nil { clearFilters() }; currentID = c }
        tell(edit.caption.isEmpty ? label : "\(label): \(edit.caption.prefix(1).lowercased() + edit.caption.dropFirst())", record: false)
        scheduleSave()
        return inverse
    }

    // MARK: rejects to the Trash

    /// Only where the photos can be moved at all. Never on a camera card, a locked disk or a folder Sift may only copy from.
    var canTrash: Bool { !copyOnly && !onCameraCard && !cardRemoved && (counts[.rejected] ?? 0) > 0 }
    var trashRunning: Bool { trashID != nil }
    var trashWord: String { "Move \(Self.count(items.filter { $0.mark == .reject }, "dropped ")) to Trash…" }

    /// Asked for on the finish screen or in the picks panel, nowhere else. Counts, asks once, then moves whole photos.
    func trashRejects() {
        guard stage == .cull, finished || showSend, guideStep == nil, canTrash, !closing, trashID == nil else { return }
        guard pending == 0 else { say("\(Brand.name) is still \(mode == .copy ? "copying" : "moving"). Try again when it is done."); return }
        let rejected = items.filter { $0.mark == .reject }
        // One that is not where it should be is left alone.
        let list = rejected.filter { $0.problem == nil && $0.sent?.mode != .copy && missing($0) == nil }
        for i in rejected where i.problem == nil && i.sent?.mode == .move { if let u = missing(i) { apart(i, u) } }     // seen just now: from here on Try again can mend it
        guard !list.isEmpty else { say(rejected.count == 1 ? "This one has a problem, so it stays where it is" : "These have a problem, so they stay where they are", bad: true); return }
        let id = UUID(); trashWords = "Asking about \(Self.count(list, "dropped "))"; trashID = id
        let homes = list.map(\.held)
        engineQ.async {
            let files = homes.map(Engine.bundle)
            let bytes = files.joined().reduce(Int64(0)) { $0 + max(0, Engine.info($1.url.path)?.size ?? 0) }
            DispatchQueue.main.async {
                guard self.trashID == id else { return }
                self.showSend = false
                let yes = self.askTrash(TrashAsk(photos: list.count, files: files.joined().count, bytes: bytes, skipped: rejected.count - list.count, videos: list.filter { $0.kind == .video }.count))
                // Nothing may have changed while the question was up.
                guard yes, self.trashID == id, self.pending == 0, self.stage == .cull, self.canTrash, !self.closing,
                      list.allSatisfy({ $0.mark == .reject && self.byID[$0.id] === $0 }) else { if self.trashID == id { self.trashID = nil }; return }
                self.sendToTrash(list, files, id)
            }
        }
    }
    private func sendToTrash(_ list: [Item], _ files: [[Engine.Held]], _ id: UUID) {
        endCompare(); trashWords = "Moving \(list.count) to the Trash"
        let batch = TrashBatch(list), old = visible, at = currentIndex ?? 0, was = currentID, end = finished
        let folders = Set(list.compactMap { $0.sent?.folder })
        for i in list { stale[i.id] = record(i, trashed: true); byID[i.id] = nil }
        let gone = Set(list.map(\.id))
        chosen.removeAll { gone.contains($0) }
        items.removeAll { gone.contains($0.id) }
        recompute()
        if was.map({ order[$0] == nil }) ?? true { currentID = (old.dropFirst(at).first { order[$0.id] != nil } ?? visible.last)?.id }
        finished = end
        redoStack = []
        undoStack.append(Edit(current: was, states: [], trash: batch))
        pending += 1; saveNow()
        engineQ.async {
            var done: [(item: Item, files: [Binned])] = [], failed: [(item: Item, why: String)] = [], shared: [String: String] = [:]
            for (n, i) in list.enumerated() {
                let media = Family.media(files[n].map(\.url)), near = Family.of(media), stay = near.sidecars(of: media.map(\.lastPathComponent)).shared.map { ($0, near.why($0)) }
                do { done.append((i, try Engine.trash(files[n]))); shared.merge(stay) { a, _ in a } } catch { failed.append((i, error.localizedDescription)) }
            }
            folders.forEach(Engine.dropIfEmpty)
            DispatchQueue.main.sync {
                batch.parts = done
                self.bringIn(failed.map(\.item))
                self.finished = end
                if done.isEmpty { self.undoStack.removeAll { $0.trash === batch } }
                else {
                    let text = "Moved \(Self.count(done.map(\.item))) to the Trash"
                    if let k = self.undoStack.lastIndex(where: { $0.trash === batch }) { self.undoStack[k].caption = text }
                    self.tell(text, record: false)
                    if failed.isEmpty { self.say("\(text). ⌘Z brings \(done.count == 1 ? "it" : "them") back." + (shared.first.map { " \(shared.count == 1 ? "\($0.key) stays" : "\(shared.count) sidecar files stay"): \($0.value)." } ?? ""), long: true) }
                }
                if let f = failed.first { self.say("\(Self.count(failed.map(\.item))) stayed where \(failed.count == 1 ? "it was" : "they were"). \(f.why)", bad: true) }
                self.pending -= 1; self.trashID = nil
                self.saveNow()
            }
        }
    }
    /// Undo for a trip to the Trash. What is not there any more is said, never passed over.
    private func restore(_ batch: TrashBatch, current: String?) {
        let id = UUID(); trashWords = "Bringing back \(Self.count(batch.parts.map(\.item)))"; trashID = id; pending += 1
        engineQ.async {
            let results = batch.parts.map { (item: $0.item, result: Engine.untrash($0.files)) }
            DispatchQueue.main.sync {
                var back: [Item] = [], left: [(name: String, why: String)] = []
                for (i, r) in results {
                    left += r.left
                    if let i = self.whole(i, r.back.map(\.from)) { back.append(i) }
                }
                let end = self.finished
                self.bringIn(back)
                if let current, self.byID[current] != nil { if self.order[current] == nil { self.clearFilters() }; self.currentID = current }
                self.finished = end
                if left.isEmpty { self.tell("Undone: \(Self.count(back)) back from the Trash", record: false) }
                else {
                    self.tell("\(Self.count(back)) back from the Trash", record: false)
                    self.say("\(Fmt.plural(left.count, "file")) could not come back. \(left[0].name) \(left[0].why).", bad: true)
                }
                self.pending -= 1; self.trashID = nil
                self.saveNow()
            }
        }
    }
    /// The photo made of the files that came back. When its first file did not, the next one is a photo of its own, the way it would be
    /// if the user opened the folder now. Sidecars alone are no photo.
    private func whole(_ i: Item, _ here: [String]) -> Item? {
        var sent = i.sent; sent?.files.removeAll { !here.contains($0.to) }
        guard let first = here.first(where: { !Family.isSidecar($0) }) else { return nil }
        let was = i.sent?.files.first?.to ?? i.files[0].path
        func home(_ p: String) -> URL { URL(fileURLWithPath: i.sent.flatMap { d in d.files.first { $0.to == p }?.from ?? Engine.homeName((p as NSString).lastPathComponent, d.files[0]) } ?? p) }
        let files = here.map(home)
        if here.contains(was) { let now = files.map(\.path), old = i.files.map(\.path); i.files = i.files.filter { now.contains($0.path) } + files.filter { !old.contains($0.path) }; i.sent = sent; return i }
        let main = home(first), root = source.standardizedFileURL
        guard main.path.hasPrefix(root.path), let p = Disk.look(first) else { return nil }
        let id = Item.key(Item.path(main, in: root)), kind: Kind = FileTypes.video.contains(main.pathExtension.lowercased()) ? .video : .photo
        guard byID[id] == nil else { return nil }
        let n = Item(id: id, files: [main] + files.filter { $0 != main }, kind: kind, meta: i.meta, stamp: "\(p.size)-\(Int(p.mtime))")
        n.take(record(i)); n.sent = sent; n.prints = i.prints; n.node = Disk.node(first)
        n.moment = i.moment; n.momentIndex = i.momentIndex; n.momentCount = i.momentCount; n.scene = i.scene
        return n
    }
    private func bringIn(_ list: [Item]) {
        guard !list.isEmpty else { return }
        for i in list { byID[i.id] = i; stale[i.id] = nil }
        items = (items + list).sorted { $0.id < $1.id }
        recompute()
        if currentIndex == nil { currentID = visible.first?.id }
    }

    func toggleZoom() {
        guard let c = current, c.kind == .photo else { return }
        if zoom.mode != .fit { zoom.reset() } else { zoom.mode = .pixels }
    }
    func setView(_ v: ViewMode) {
        endCompare()
        if v != .grid { chosen = [] }
        guard v != view else { return }
        view = v
        if v != .grid { UserDefaults.standard.set(v.rawValue, forKey: "view") }
        zoom.reset(); prefetch(); updateVideo()
    }
    private func updateVideo() {
        if view == .one, let c = current, c.kind == .video { video.show(c) }
        else { video.stop() }
    }
    func openCurrentInOne() { setView(.one) }
    func keepAndStay() { decide(.pick, stayInMoment: true) }

    // MARK: sending picks to their folder

    /// Next to the photos on the Mac; for a card, next to the picks and named after them so it stays the same every day.
    var rejectsFolder: URL {
        let d = Self.defaultDest(source)
        if d.deletingLastPathComponent().path == source.deletingLastPathComponent().path { return d.deletingLastPathComponent().appendingPathComponent(source.lastPathComponent + " rejected") }
        let n = dest.lastPathComponent
        let suffix = [" selected", " picks"].first { n.hasSuffix($0) }
        return dest.deletingLastPathComponent().appendingPathComponent((suffix.map { String(n.dropLast($0.count)) } ?? n) + " rejected")
    }
    func want(_ i: Item) -> Want? {
        if i.mark == .reject { return moveRejects ? Want(mode: .move, folder: rejectsFolder.path) : nil }
        guard i.mark == .pick else { return nil }
        var f = dest
        switch splitBy {
        case .none: break
        case .day: if multiDay { f.appendPathComponent(i.dayKey) }     // one day needs no day folder
        case .album: if let a = i.album { f.appendPathComponent(a) }
        case .stars: f.appendPathComponent(i.stars == 0 ? "No stars" : Fmt.plural(i.stars, "star"))
        case .kind: f.appendPathComponent(i.kind == .photo ? "Photos" : "Videos")
        case .shape: f.appendPathComponent(i.shape)
        }
        return Want(mode: mode, folder: f.path)
    }
    func sync(_ i: Item, again: Bool = false) {
        let w = want(i)
        if copyOnly, i.sent?.mode == .move {
            let problem = "\(i.name) was moved in an earlier session. \(Brand.name) left its delivered file in place."
            trouble(i, .other(problem))
            say(problem, bad: true)
            return
        }
        guard w != nil || i.sent != nil || fileJobs[i.id] != nil || i.problem != nil else { return }
        pending += 1
        fileJobs[i.id, default: 0] += 1
        let delay = testTransferDelay, dropped = i.mark == .reject, aside = rejectsFolder
        engineQ.async {
            let (have, files, prints, again) = DispatchQueue.main.sync {
                if w != nil && i.mark == .pick { self.transferName = i.name }
                return (i.sent, i.files, i.prints, again || i.problem != nil)
            }
            if delay > 0 { Thread.sleep(forTimeInterval: delay) }
            let r = Engine.settle(files: files, prints: prints, have: have, want: w, again: again), now = r.sent
            var err = r.error
            if dropped, w != nil, let e = err {     // its words are about the picks folder
                if e is Disk.OtherDisk { err = EngineError(text: Self.dropsStay) }
                else if Problem(e) == .unwritable { err = EngineError(text: "\(Brand.name) can't write to \(aside.deletingLastPathComponent().lastPathComponent), so dropped photos can't move to \(aside.lastPathComponent).") }
            }
            DispatchQueue.main.sync {
                if i.sent != now { i.sent = now }
                if i.files != r.files { i.files = r.files }
                i.prints = r.prints; self.asides += r.said
                if !self.hadFirstPick, i.mark == .pick, let now, let w,
                   err == nil, self.want(i) == w {
                    self.announceFirstPick("First pick \(now.mode == .copy ? "copied" : "moved") to \(self.destinationPath)")
                }
                self.trouble(i, err.map(Problem.init), err?.localizedDescription)
                self.pending -= 1
                if self.fileJobs[i.id] == 1 { self.fileJobs[i.id] = nil }
                else { self.fileJobs[i.id, default: 1] -= 1 }
                if self.pending == 0 { self.transferName = nil; self.sayAsides() }
                self.scheduleSave()
            }
        }
    }
    /// Files that were left where they are, said once when all is done.
    private func sayAsides() {
        guard let first = asides.first else { return }
        say(first + (asides.count > 1 ? " (and \(Fmt.plural(asides.count - 1, "more file")))." : "."), long: true); asides = []
    }
    func resync(again: Bool = false) {
        guard !cardRemoved else { return }
        for i in items {
            let w = want(i)
            if w == nil && i.sent == nil && i.problem == nil && fileJobs[i.id] == nil { continue }
            if fileJobs[i.id] == nil, let w, let s = i.sent, s.goes(w), !again || (i.problem == nil && missing(i) == nil) { continue }
            sync(i, again: again)
        }
    }
    static let dropsStay = "Dropped photos can only move on the same disk. Set Dropped photos to Leave."
    /// Changing where or how picks go also re-files what was already picked, so the folder always matches the screen.
    func changeSending(dest d: URL? = nil, mode m: SendMode? = nil, split s: SplitBy? = nil, moveRejects r: Bool? = nil) {
        guard !cardRemoved else { return }
        if !copyOnly {      // Move works inside one disk only. Said here, before anything changes.
            let was = dest; dest = d ?? dest; let picks = Engine.sameDisk(source, dest), drops = Engine.sameDisk(source, rejectsFolder); dest = was
            if (m ?? mode) == .move, !picks, d != nil || m != nil || s != nil { say(Disk.OtherDisk().localizedDescription, bad: true); return }
            if r ?? (d != nil && moveRejects), !drops { say(Self.dropsStay, bad: true); return }
        }
        if let d, d != dest {
            if toast?.text.contains(destinationPath) == true { toast = nil }
            for i in items { if let p = deliveryProblems[i.id], p == .unwritable || p == .full { trouble(i, nil) } }
            dest = d; dismissedProblem = nil
        }
        if let s { splitBy = s }
        let defaults = UserDefaults.standard
        defaults.set(splitBy.rawValue, forKey: "splitBy")
        if !copyOnly {
            if let m { mode = m; defaults.set(m.rawValue, forKey: "mode") }; if let r { moveRejects = r; defaults.set(r, forKey: "moveRejects") }
        }
        guard stage == .cull else { return }
        saveNow()       // first where and how, then the files: a stop half way can be made good from that
        resync(); save()
    }
    func resolve(_ problem: Problem) {
        switch problem {
        case .unreadable: Access.openSettings()
        case .unwritable: if let url = chooseDest() { changeSending(dest: url) }
        case .full, .missing, .other: resync(again: true)
        }
    }
    func revealDest(createIfMissing: Bool = false) {
        let fm = FileManager.default
        if !fm.fileExists(atPath: dest.path) {
            guard createIfMissing else { say("The folder is made with your first pick"); return }
            do { try Disk.folder(dest) }
            catch { say(Problem(error).text(destination: dest, count: 0), bad: true); return }
        }
        if !SelfTest.quiet("Finder") { NSWorkspace.shared.open(dest) }
    }
    static let editors: [(String, URL)] = ["com.adobe.lightroomCC", "com.adobe.LightroomClassicCC7", "com.adobe.Photoshop", "com.apple.Photos"].compactMap { id in
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: id).map { ($0.deletingPathExtension().lastPathComponent, $0) }
    }
    static var lightroom: URL? { editors.first { $0.0.contains("Lightroom") }?.1 }
    static var photoshop: URL? { editors.first { $0.0.contains("Photoshop") }?.1 }
    private var pickedFiles: [URL] { picked.compactMap { $0.sent?.files.first.map { URL(fileURLWithPath: $0.to) } }.filter { FileManager.default.fileExists(atPath: $0.path) } }
    func openPicks(in app: URL) {
        let urls = pickedFiles
        guard !urls.isEmpty else { say("Keep a photo first"); return }
        launch(urls, app)
    }
    /// Photoshop gets the one photo on screen, never the whole set.
    func openCurrent(in app: URL) { if let c = current { launch([c.mark == .pick ? c.sent?.files.first.map { URL(fileURLWithPath: $0.to) } ?? c.url : c.url], app) } }
    private func launch(_ urls: [URL], _ app: URL) {
        if SelfTest.quiet("another app") { return }
        NSWorkspace.shared.open(urls, withApplicationAt: app, configuration: .init()) { _, e in if let e { DispatchQueue.main.async { self.say(e.localizedDescription, bad: true) } } }
    }
    func airDrop() {
        let urls = pickedFiles
        guard !urls.isEmpty else { say("Keep a photo first"); return }
        if SelfTest.quiet("AirDrop") { return }
        guard let s = NSSharingService(named: .sendViaAirDrop), s.canPerform(withItems: urls) else { say("AirDrop is off or not available", bad: true); return }
        s.perform(withItems: urls)
    }
    /// The one next step on the finish screen, also on Enter. Editing elsewhere is never the default.
    var finishAction: FinishAction {
        let left = counts[.left] ?? 0
        return left > 0 ? .left(left) : (counts[.picked] ?? 0) > 0 ? .show : .done
    }
    func finishMain() {
        switch finishAction {
        case .left: filter = .left; currentID = visible.first?.id; finished = false
        case .show: revealDest()
        case .done: closeSession()
        }
    }
    func lookAtPicks() { filter = .picked; currentID = visible.first?.id; finished = false; setView(.grid) }

    // MARK: remembering

    func say(_ t: String, bad: Bool = false, long: Bool = false, reveal: Bool = false) {
        let n = Toast(text: t, bad: bad, reveal: reveal); toast = n; noticeIsNewest = true
        DispatchQueue.main.asyncAfter(deadline: .now() + (bad || long ? 6 : reveal ? 4 : 2.5)) { if self.toast?.id == n.id { self.toast = nil } }
    }
    func save() { scheduleSave() }
    private func scheduleSave() {
        guard stage == .cull else { return }
        // A moment later, so that ten keys make one save. But never put off for long: when Sift is stopped, what has moved must be in there.
        let first = unsaved ?? Date(); unsaved = first
        saveWork?.cancel(); let w = DispatchWorkItem { [weak self] in self?.saveNow() }; saveWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + max(0, min(0.4, first.timeIntervalSinceNow + 0.8)), execute: w)
    }
    func saveNow() {
        saveWork?.cancel(); unsaved = nil; guard !items.isEmpty || stale.values.contains(where: { $0.trashed == true }) else { return }
        var rec = stale
        for i in items where i.mark != .none || i.stars > 0 || i.album != nil || i.sent != nil {
            rec[i.id] = record(i)
        }
        let f = SessionFile(source: source.path, dest: dest.path, mode: mode, splitBy: splitBy, moveRejects: moveRejects, albums: albums, current: currentID, total: items.count, sort: sort, section: section, records: rec, hadFirstPick: hadFirstPick)
        if let d = try? JSONEncoder().encode(f) { try? Disk.keep(d, in: sessionURL(source)) }
        recents.removeAll { $0.path == source.path && Disk.sameFile($0.path, source.path) }
        recents.insert(Recent(path: source.path, total: items.count, seen: items.count - (counts[.left] ?? 0), picked: counts[.picked] ?? 0), at: 0)
        recents = Array(recents.prefix(8))
        if let d = try? JSONEncoder().encode(recents) { try? Disk.keep(d, in: home.appendingPathComponent("recents.json")) }
    }
    private func record(_ i: Item, trashed: Bool? = nil) -> Record {
        Record(files: i.files.map(\.path), kind: i.kind, meta: i.meta, stamp: i.stamp, mark: i.mark, stars: i.stars, album: i.album, sent: i.sent, prints: i.prints, trashed: trashed, node: i.node)
    }
    private func loadRecents() {
        recents = (try? Data(contentsOf: home.appendingPathComponent("recents.json"))).flatMap { try? JSONDecoder().decode([Recent].self, from: $0) } ?? []
    }
    func forget(_ r: Recent) {
        recents.removeAll { $0.id == r.id }; welcomeSelection = min(welcomeSelection, max(0, cards.count + recents.count - 1))
        if let d = try? JSONEncoder().encode(recents) { try? Disk.keep(d, in: home.appendingPathComponent("recents.json")) }
    }

    // MARK: keys

    /// Returns true when the key was used. `held` is a key that is being kept down.
    func key(_ chars: String, code: UInt16, cmd: Bool, shift: Bool, alt: Bool, ctrl: Bool = false, held: Bool = false) -> Bool {
        if compareReflow { compareReflow = false }
        let enter = code == 36 || code == 76
        if cardRemoved && !held && (enter || [125, 126, 51, 117].contains(code) || ["p", "x", "u", "z"].contains(chars) || Int(chars) != nil) {
            cardPulse = UUID()
        }
        if let step = guideStep {
            if cmd { return false }     // ⌘Q, ⌘W, ⌘O and the other app commands work during the guide too
            guard !held, !ctrl, !alt, !shift else { return true }
            // → always means "next card" and ⏎ always means "Only this one", so no key has two meanings in here.
            if code == 53 { endGuide() }
            else if step == 2, code == 123 || code == 124 { goQuiet(code == 124 ? 1 : -1) }
            else if step == 2, !cardRemoved, code == 125 || enter {
                if enter { keepOnly() } else { noneOfThese() }
                noteKey(enter ? "⏎" : "↓")
                guideStep = 3
            } else if step != 2, code == 124 { advanceGuide() }
            return true
        }
        if showHelp {
            showHelp = false
            if code == 53 || chars == "?" || chars == "/" { return true }
        }
        if cmd {
            if chars == "z", stage == .cull { if !held { if shift { redo() } else { undo() } }; return true }
            if ["=", "-", "+"].contains(chars), stage == .cull, view == .grid {
                if !held { resizeGrid(chars == "-" ? -1 : 1) }
                return true
            }
            if chars == "r", stage == .cull, problem != nil || deliveredCount < picked.count || !waiting.isEmpty { if !held { resync(again: true) }; return true }
            return false
        }
        switch stage {
        case .scanning:
            if code == 53 { closeSession(); return true }
            return false
        case .setup:
            if enter { if !held, !cardRemoved { start() }; return true }
            if code == 53 { closeSession(); return true }
            return false
        case .welcome:
            if (chars == "?" || chars == "/"), !held { showHelp = true; return true }
            switch code {
            case 126: welcomeSelection = max(0, welcomeSelection - 1)
            case 125: welcomeSelection = min(welcomeSelection + 1, max(0, cards.count + recents.count - 1))
            case 36, 76: if !held { openHighlighted() }
            case 51, 117:
                let n = welcomeSelection - cards.count
                if !held, welcomeRecents.indices.contains(n) { forget(welcomeRecents[n]) }
            default: return false
            }
            return true
        case .cull: break
        }
        if held {
            // Repeating keys may look around, but can never make a decision.
            let looking = !ctrl && !alt && ([123, 124].contains(code)
                || (view == .grid && [125, 126].contains(code))
                || [",", ".", "j", "l"].contains(chars))
            if !looking { return true }
        }
        if ctrl {
            switch chars {
            case "0": clearFilters()
            case "1", "2", "3", "4", "5": minStars = Int(chars)!
            case "a": filter = .all
            case "u": filter = .left
            case "p": filter = .picked
            case "x": filter = .rejected
            case "v":
                let types = TypeFilter.allCases
                typeFilter = types[(types.firstIndex(of: typeFilter)! + 1) % types.count]
            default: return false
            }
            return true
        }
        if chars == "?" || chars == "/" { showHelp = true; return true }
        if finished {
            switch code { case 36, 76: finishMain(); return true; case 53, 123: finished = false; return true; default: break }
            switch chars {
            case "p": lookAtPicks()
            case "f": revealDest()
            case "a": airDrop()
            case "l": if let l = Self.lightroom { openPicks(in: l) }
            case "t": trashRejects()
            default: break
            }
            return true
        }
        if showSend, chars == "t" { trashRejects(); return true }
        if alt, let n = Int(chars), n > 0 { albumKey(n - 1); return true }
        switch code {
        case 124: if shift { goMoment(1) } else if view == .side { sideStep(1) } else { go(1) }; return true
        case 123: if shift { goMoment(-1) } else if view == .side { sideStep(-1) } else { go(-1) }; return true
        case 126:
            if view == .grid { rowStep(-1) }
            else { noteKey("↑"); if view == .side { keepAndStay() } else { decide(.pick) } }
            return true
        case 125:
            if view == .grid { rowStep(1) } else { noteKey("↓"); noneOfThese() }
            return true
        case 36, 76:
            noteKey("⏎")
            if view == .grid { openCurrentInOne() } else { keepOnly() }
            return true
        case 51, 117: dropMoment(); return true
        case 49:
            if view == .grid { openCurrentInOne() }
            else if current?.kind == .video {
                if view == .side { openCurrentInOne() } else { video.toggle() }
            } else { toggleZoom() }
            return true
        case 53: if zoom.mode != .fit { zoom.reset() } else if compare != nil { endCompare() } else if !chosen.isEmpty { chosen = [] } else if view == .grid { setView(lastPhotoView) } else if showSend { showSend = false }; return true
        case 48: toggleBars(); return true
        default: break
        }
        switch chars {
        case "p": noteKey("P"); decide(.pick)
        case "x": noteKey("X"); decide(.reject)
        case "u": clearMark()
        case "0", "1", "2", "3", "4", "5": noteKey(chars); rate(Int(chars)!, advanceImmediately: shift && !alt)
        case "e": setView(.one)
        case "c": if compare != nil { setView(.side) } else { openSide() }
        case "v": togglePin()
        case "g": setView(.grid)
        case "-", "=", "+": if view == .grid { resizeGrid(chars == "-" ? -1 : 1) }
        case "f": (NSApp.keyWindow ?? NSApp.windows.first(where: \.canBecomeKey))?.toggleFullScreen(nil)
        case "b": toggleBars()
        case "z": if view != .grid { toggleZoom() }
        case "i": tools.info.toggle()
        case "o": if shift { tools.flip = (tools.flip + 1) % 4 } else { tools.guide = tools.next(tools.guide); say(tools.guide.label) }
        case "r": tools.crop = tools.next(tools.crop); say(tools.crop.label)
        case "w": tools.clipping.toggle()
        case "s": tools.focus.toggle()
        case "m": video.muted.toggle()
        case "j": video.skip(-3)
        case "l": video.skip(3)
        case "k": if view == .one, current?.kind == .video { video.toggle() }
        case ",": video.frame(-1)
        case ".": video.frame(1)
        default: return false
        }
        return true
    }
    private func resizeGrid(_ direction: Int) {
        gridSizeIndex = min(max(0, gridSizeIndex + direction), Self.gridSizes.count - 1)
    }
    func toggleBars() {
        withAnimation(Theme.fade(barsHidden ? Theme.barsIn : Theme.barsOut)) { barsHidden.toggle() }
    }
    private func noteKey(_ cap: String) {
        flashedKey = cap
        let id = UUID()
        keyFlashID = id
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
            if self.keyFlashID == id { self.flashedKey = nil }
        }
    }
    private var keyFlashID = UUID()
    private var lastPhotoView: ViewMode { ViewMode(rawValue: UserDefaults.standard.string(forKey: "view") ?? "") ?? .side }
    private func rowStep(_ d: Int) {
        guard let c = current else { return }
        // Move by row inside sections, the way the grid is drawn.
        let secs = sections()
        guard let s = secs.firstIndex(where: { $0.items.contains { $0.id == c.id } }), let i = secs[s].items.firstIndex(where: { $0.id == c.id }) else { return }
        let col = i % gridColumns, n = i + d * gridColumns, cnt = secs[s].items.count
        if n >= 0 && n < cnt { currentID = secs[s].items[n].id }
        else if d > 0 {
            if i / gridColumns < (cnt - 1) / gridColumns { currentID = secs[s].items[cnt - 1].id }
            else if s + 1 < secs.count { currentID = secs[s + 1].items[min(col, secs[s + 1].items.count - 1)].id }
        } else if s > 0 { let p = secs[s - 1].items; currentID = p[min(p.count - 1, ((p.count - 1) / gridColumns) * gridColumns + col)].id }
    }
}

extension Item {
    func take(_ r: Record) {
        mark = r.mark; stars = r.stars; album = r.album
    }
}
extension String { var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() } }
