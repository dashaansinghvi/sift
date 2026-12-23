import AppKit
import Combine
import CryptoKit

enum SendAnchor { case top, status }
enum Stage { case welcome, scanning, setup, cull }
enum ViewMode: String { case one, side, grid }
enum Filter: String, CaseIterable { case all, left, picked, rejected }
enum TypeFilter: String, CaseIterable { case all, photo, video }

struct Recent: Codable, Identifiable { var path: String; var total: Int; var seen: Int; var picked: Int; var id: String { path } }
struct Toast: Equatable { var text: String; var bad = false; var reveal = false; var id = UUID() }
struct Section: Identifiable { var id: String; var title: String; var items: [Item] }
enum FinishAction: Equatable { case left(Int), show, done }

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
    @Published var problems = 0
    @Published var toast: Toast?
    @Published var flashID = UUID()
    private(set) var decidedIDs: Set<String> = []       // the frames the edge flash belongs to
    var testHold: Double?                               // test only: slows the flash and the reflow enough for a picture
    @Published private(set) var pulseID = UUID()        // the same flash on the status line, when the decided photo is gone
    private(set) var pulseMark: Mark = .pick
    @Published private(set) var chipMark: Mark?         // and its badge on the result chip
    @Published private(set) var compareReflow = false
    @Published var flashedKey: String?
    @Published private(set) var cardRemoved = false
    @Published private(set) var cardPulse = UUID()
    @Published private(set) var shootName = ""
    @Published var recents: [Recent] = []
    @Published var cards: [URL] = []
    @Published var showHelp = false
    @Published var sendAnchor: SendAnchor?
    @Published var dropping = false
    var showSend: Bool {
        get { sendAnchor != nil }
        set { sendAnchor = newValue ? .top : nil }
    }
    @Published var pinned = UserDefaults.standard.bool(forKey: "pinned") { didSet { UserDefaults.standard.set(pinned, forKey: "pinned") } }   // bars always on
    @Published var awake = true         // bars are showing because the pointer moved
    @Published var overBar = false
    @Published var lastAction = ""
    @Published private(set) var momentsLeft = 0
    @Published private(set) var momentTotal = 0
    private var closing = false, multiDay = false
    private var pace: [Double] = [], elapsed = 0.0, lastDecision: Date?
    /// Asked when photos Sift had moved are found back in their folder. True means start fresh.
    var askRestored: (Int) -> Bool = { n in
        if SelfTest.quiet("photos are back") { return false }
        let a = NSAlert(); a.messageText = "\(Fmt.plural(n, "photo is", "photos are")) back in this folder"
        a.informativeText = "You put back what Sift had moved out. Start fresh, or keep your earlier choices? Keeping them moves the photos out again."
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
    private typealias Edit = (current: String?, states: [(item: Item, mark: Mark, stars: Int, album: String?)], caption: String)
    private var undoStack: [Edit] = []
    private var redoStack: [Edit] = []
    private var resultID = UUID()
    private var fileJobs: [String: Int] = [:]
    private var deliveryProblems: [String: Problem] = [:]
    private var hadFirstPick = false
    private var firstPickToast: String?                 // waits while the guide hides toasts
    private var cardVolume: URL?
    private var cardUUID: String?
    var testTransferDelay = 0.0
    private var left: [String] = []
    /// Every photo and video this folder is known to have had, by path without its ending: who could share a sidecar.
    private var family: [String: Set<String>] = [:]
    private let engineQ = DispatchQueue(label: "sift.files", qos: .userInitiated)
    private var saveWork: DispatchWorkItem?
    private var scanID: UUID?
    private var stale: [String: Record] = [:]   // files we know about but can't see now; kept so nothing is forgotten
    private var lastAlbum: String?
    private let home: URL

    init(home: URL? = nil) {
        self.home = home ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Sift")
        try? FileManager.default.createDirectory(at: self.home.appendingPathComponent("sessions"), withIntermediateDirectories: true)
        loadRecents(); findCards()
        let c = NSWorkspace.shared.notificationCenter
        for n in [NSWorkspace.didMountNotification, NSWorkspace.didUnmountNotification] { c.addObserver(forName: n, object: nil, queue: .main) { [weak self] _ in self?.findCards() } }
    }

    var current: Item? { currentID.flatMap { byID[$0] } }
    var currentIndex: Int? { currentID.flatMap { order[$0] } }
    var picked: [Item] { items.filter { $0.mark == .pick } }
    var hasDetailFilters: Bool { typeFilter != .all || minStars > 0 || albumFilter != nil }
    var isFiltered: Bool { filter != .all || hasDetailFilters }
    var barsOn: Bool { pinned || awake || overBar || showSend || view == .grid || visible.isEmpty }
    var onCameraCard: Bool { cardVolume != nil }
    var sourceName: String { cardVolume.map(Self.volumeName) ?? source.lastPathComponent }
    static func volumeName(_ url: URL) -> String {
        (try? url.resolvingSymlinksInPath().resourceValues(forKeys: [.volumeNameKey]).volumeName) ?? url.lastPathComponent
    }
    var destinationPath: String { (dest.path as NSString).abbreviatingWithTildeInPath }
    var destinationLabel: String { "Picks → \(dest.lastPathComponent) (\(pastTense))" }
    var pastTense: String { mode == .copy ? "copied" : "moved" }
    var modeDescription: String {
        if copyOnly { return "Copy only. Nothing on the card is moved or deleted." }
        return mode == .copy
            ? "A copy goes to the picks folder. Your original stays where it is."
            : "The photo itself goes to the picks folder. ⌘Z or ‘Put everything back’ brings it back."
    }
    var deliveredCount: Int {
        picked.filter { item in
            guard let sent = item.sent, let wanted = want(item) else { return false }
            return item.problem == nil && sent.folder == wanted.folder && sent.mode == wanted.mode && (pending > 0 || missing(item) == nil)     // the disk is asked once all is sent
        }.count
    }
    /// A file of this photo that is not with it where Sift sent it. The one question behind every count, message and Try again.
    private func missing(_ i: Item) -> URL? {
        guard let s = i.sent, let main = s.files.first else { return nil }
        let own = s.mode == .move ? Engine.own(i.files, family[Engine.stem(i.files[0].path)] ?? []) : i.files
        // An XMP file another app made after the copy was sent is no missing file.
        return s.missing(own).first { u in !(s.mode == .copy && Engine.isSidecar(u) && s.file(u) == nil && Engine.made(u.path, after: main.to)) }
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
    // The words for ↓ and ⏎, the same on the hint line, the buttons and the guide. A moment of one photo has no "these".
    var loneMoment: Bool { current?.momentCount == 1 }
    var downWord: String {
        guard view == .side, let c = current else { return "Reject" }
        if visible.contains(where: { $0.moment == c.moment && $0.mark == .pick }) { return loneMoment ? "Next" : "Drop the rest" }
        return loneMoment ? "Reject" : "None of these"
    }
    var enterWord: String { loneMoment ? "Keep" : "Only this one" }
    var sessionMinutes: Int { Int(elapsed / 60) }
    var filterText: String {
        var parts = [filter == .all ? nil : filter.rawValue.capitalized,
                     minStars == 0 ? nil : "★\(minStars)+",
                     typeFilter == .all ? nil : typeFilter == .photo ? "Only photos" : "Only videos",
                     albumFilter].compactMap { $0 }
        if parts.isEmpty { parts.append("All") }
        return parts.joined(separator: " · ")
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
        cards = v.filter(Self.hasDCIM)
        if previous != cards { resetWelcomeSelection() }
        if let volume = cardVolume {
            let uuid = try? volume.resourceValues(forKeys: [.volumeUUIDStringKey]).volumeUUIDString
            cardRemoved = !Self.hasDCIM(volume) || (cardUUID != nil && cardUUID != uuid)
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
    private static func hasDCIM(_ volume: URL) -> Bool {
        let dcim = volume.appendingPathComponent("DCIM", isDirectory: true)
        let info = try? dcim.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
        return info?.isDirectory == true && info?.isSymbolicLink == false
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

    func open(_ url: URL, reconcileOnOpen: Bool = true, done: (() -> Void)? = nil) {
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir) else { say("That folder is not there any more", bad: true); return }
        let src = (isDir.boolValue ? url : url.deletingLastPathComponent()).standardizedFileURL
        whenIdle { self.begin(src, reconcileOnOpen: reconcileOnOpen, done) }
    }
    private func begin(_ src: URL, reconcileOnOpen: Bool, _ done: (() -> Void)?) {
        closeNow()
        let id = UUID()
        scanID = id
        source = src; stage = .scanning
        if let values = try? src.resourceValues(forKeys: [.volumeURLKey, .volumeIsReadOnlyKey]) {
            if let volume = values.volume, Self.hasDCIM(volume) {
                cardVolume = volume
                cardUUID = try? volume.resourceValues(forKeys: [.volumeUUIDStringKey]).volumeUUIDString
            }
            copyOnly = cardVolume != nil || values.volumeIsReadOnly == true || !FileManager.default.isWritableFile(atPath: src.path)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
            if self.scanID == id { self.scanVisible = true }
        }
        let old = (try? Data(contentsOf: sessionURL(src))).flatMap { try? JSONDecoder().decode(SessionFile.self, from: $0) }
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
            stage = .welcome; sourceProblem = .unreadable
            return
        }
        var all = r.items, restored: [Item] = [], lost = 0
        family = [:]
        let near = Dictionary(grouping: r.items) { Engine.stem($0.files[0].path) }
        // Names the session has for a photo that is here, maybe in other capitals by now, are no other photos.
        let others = (old?.records ?? [:]).filter { id, rec in
            !(near[Engine.stem(rec.files[0])] ?? []).contains { $0.stamp == rec.stamp && ($0.id == id || !Engine.there(rec.files[0])) && !(rec.sent?.files.contains { rec.sent?.mode == .move && Engine.there($0.to) } ?? false) }
        }
        for p in r.items.flatMap({ $0.files.map(\.path) }) + r.unsupported + others.values.flatMap(\.files) where Engine.isMedia(p) { family[Engine.stem(p), default: []].insert(p) }
        let seen = Dictionary(all.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        for (id, rec) in old?.records ?? [:] {
            if let it = seen[id] {
                guard it.stamp == rec.stamp else { continue }   // same name, different photo (card was reused)
                it.mark = rec.mark; it.stars = rec.stars; it.album = rec.album
                if let s = rec.sent, s.mode == .move {
                    let out = s.files.filter { Engine.there($0.to) && !Engine.there($0.from) }
                    if !out.isEmpty { all.removeAll { $0 === it }; all.append(half(it, it.files + out.map { URL(fileURLWithPath: $0.from) }, Delivery(mode: .move, folder: s.folder, files: out))) }
                    if s.files[0].from == rec.files[0] { restored.append(all.last { $0.id == id }!) }      // the user put it back by hand
                }
                else {
                    it.sent = rec.sent
                    if it.mark == .pick, let f = rec.sent?.files.first, !Engine.there(f.to) { it.problem = Self.gone(it); deliveryProblems[it.id] = .missing; lost += 1 }
                }
            } else if let s = rec.sent, s.mode == .move, let f = s.files.first, Engine.there(f.to) {
                let it = Item(id: id, files: rec.files.map { URL(fileURLWithPath: $0) }, kind: rec.kind, meta: rec.meta, stamp: rec.stamp)
                it.mark = rec.mark; it.stars = rec.stars; it.album = rec.album; it.sent = s
                add(it, to: &all, near, old)
            } else { stale[id] = rec; if rec.sent?.mode == .move { lost += 1 } }
        }
        guard !all.isEmpty else {
            stage = .welcome
            say(!r.unsupported.isEmpty ? "Only video types this Mac can't play were found there" : "No photos or videos in that folder", bad: true); return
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
        findStrays(near, old)
        for i in items where i.problem == nil && i.sent != nil {
            if want(i) == nil { if let f = i.sent?.files.first(where: { !$0.adopted && Engine.there($0.to) }) { still(i, f) } }
            else if let u = missing(i) { trouble(i, "\(u.lastPathComponent) is not in \(URL(fileURLWithPath: i.sent!.folder).lastPathComponent) with \(i.name).") }
        }
        if copyOnly { mode = .copy; moveRejects = false }
        recompute()
        currentID = old?.current.flatMap { byID[$0]?.id } ?? visible.first?.id
        if !r.unsupported.isEmpty { say("\(Fmt.plural(r.unsupported.count, "video")) of a type this Mac can't play was left out") }
        problems = items.filter { $0.problem != nil }.count
        if old != nil {
            stage = .cull
            // Finder and camera-card opens load the session without replaying file operations.
            if reconcileOnOpen && !copyOnly {
                if !restored.isEmpty, askRestored(restored.count) { for i in restored { i.mark = .none }; recompute(); currentID = visible.first?.id }
                resync()
                saveNow()
            }
            if lost > 0 && problem == nil { say("\(Fmt.plural(lost, "photo is", "photos are")) no longer where Sift put \(lost == 1 ? "it" : "them")", bad: true) }
            if !UserDefaults.standard.bool(forKey: "firstRunGuideDone") { showGuide() }
            else { announceDestination() }
        } else if cardVolume == nil && UserDefaults.standard.bool(forKey: "startedOnce") {
            start(); announceDestination()
        } else {
            stage = .setup
            if onCameraCard { renameShoot("Shoot \(Fmt.dayShort.string(from: Date()))") }
        }
        if stage == .cull { wake(4) }
        for it in visible { Loader.shared.load(it, .thumb, priority: .low) }
    }
    static func gone(_ i: Item) -> String { "\(i.name) is no longer in the picks folder" }
    /// If the Mac stopped in the middle of a move, the file is in the picks folder but nobody wrote that down. Find it again.
    private func findStrays(_ near: [String: [Item]], _ old: SessionFile?) {
        for (id, r) in stale where r.sent == nil && r.mark != .none {
            let it = Item(id: id, files: r.files.map { URL(fileURLWithPath: $0) }, kind: r.kind, meta: r.meta, stamp: r.stamp)
            it.mark = r.mark; it.stars = r.stars; it.album = r.album
            guard let w = want(it), w.mode == .move else { continue }
            let sent = it.files.compactMap { f -> SentFile? in
                let to = w.folder + "/" + f.lastPathComponent
                guard !Engine.there(f.path), let i = Engine.info(to) else { return nil }
                return SentFile(from: f.path, to: to, size: i.size, mtime: i.mtime, adopted: false)
            }
            guard let main = sent.first, main.from == r.files[0], "\(main.size)-\(Int(main.mtime))" == r.stamp else { continue }
            it.sent = Delivery(mode: .move, folder: w.folder, files: sent)
            add(it, to: &items, near, old); byID[id] = it; stale[id] = nil
        }
        byID = Dictionary(items.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        Scanner.assignMoments(items)
    }
    /// A photo that is out, from the session. A file of it that is still here is not a photo of its own.
    private func add(_ it: Item, to all: inout [Item], _ near: [String: [Item]], _ old: SessionFile?) {
        for i in near[Engine.stem(it.files[0].path)] ?? [] where old?.records[i.id] == nil && i.files.allSatisfy({ u in it.files.contains { Engine.sameFile($0.path, u.path) } }) { all.removeAll { $0 === i } }
        all.append(it)
    }
    /// The photo is home, but not all of its files are.
    private func half(_ i: Item, _ files: [URL], _ sent: Delivery) -> Item {
        let it = Item(id: i.id, files: files, kind: i.kind, meta: i.meta, stamp: i.stamp)
        it.mark = i.mark; it.stars = i.stars; it.album = i.album; it.sent = sent
        still(it, sent.files[0])
        return it
    }
    private func still(_ i: Item, _ f: SentFile) { let u = URL(fileURLWithPath: f.to); trouble(i, "\(u.lastPathComponent) is still in \(u.deletingLastPathComponent().lastPathComponent).") }
    private func trouble(_ i: Item, _ text: String) { i.problem = text; deliveryProblems[i.id] = .other(text) }
    func start() {
        let d = UserDefaults.standard
        d.set(true, forKey: "startedOnce"); d.set(splitBy.rawValue, forKey: "splitBy")
        stage = .cull; save(); wake(4)
        if !d.bool(forKey: "firstRunGuideDone") { showGuide() }
        updateVideo()
    }
    private func announceDestination() {
        say("Picks are \(pastTense) to \(destinationPath)", long: true)
    }
    func showGuide() {
        guard stage == .cull, !visible.isEmpty else { return }
        showHelp = false; showSend = false; finished = false
        setView(.side); guideStep = 1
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
        sourceProblem = nil; dismissedProblem = nil; cardVolume = nil; cardUUID = nil; cardRemoved = false; shootName = ""
        guideStep = nil; showHelp = false; showSend = false; toast = nil; firstPickToast = nil; chipMark = nil; decidedIDs = []
        deliveryProblems = [:]; fileJobs = [:]; transferName = nil; redoStack = []
        if stage == .cull { saveNow() }
        video.stop(); Loader.shared.reset(); Pixels.reset(); stale = [:]; undoStack = []; finished = false; problems = 0; closing = false; pace = []; elapsed = 0; lastDecision = nil; lastAction = ""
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
        if u.path == source.path { say("Picks need a different folder from the photos", bad: true); return nil }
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
        order = Dictionary(uniqueKeysWithValues: v.enumerated().map { ($1.id, $0) })
        var c: [Filter: Int] = [.all: items.count, .left: 0, .picked: 0, .rejected: 0]
        for i in items { c[i.mark == .none ? .left : i.mark == .pick ? .picked : .rejected]! += 1 }
        counts = c
        momentsLeft = Set(items.filter { $0.mark == .none }.map(\.moment)).count
    }
    private func refilter() {
        guard !items.isEmpty else { return }
        finished = false; recompute()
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
        guard let it = current else { video.stop(); return }
        // Only frames that stay may glide into place. A new moment is swapped in with no animation.
        if let o = old.flatMap({ byID[$0] }), o.moment != it.moment { compareReflow = false }
        if let o = old.flatMap({ byID[$0] }), o.moment != it.moment || it.momentCount == 1 { zoom.reset() }
        finished = false
        prefetch()
        updateVideo()
        scheduleSave()
    }
    func prefetch() {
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
        guard let i = currentIndex else { return }
        if finished { if d < 0 { finished = false }; return }
        let n = i + d
        if n >= visible.count { finished = true; video.pause() } else if n >= 0 { currentID = visible[n].id }
    }
    func goMoment(_ d: Int) {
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

    // MARK: deciding

    private func remember(_ list: [Item]) {
        redoStack.removeAll()
        undoStack.append((currentID, list.map { ($0, $0.mark, $0.stars, $0.album) }, ""))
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
    private func tell(_ text: String, record: Bool = true) {
        if record, !undoStack.isEmpty { undoStack[undoStack.count - 1].caption = text }
        let id = UUID()
        resultID = id; lastAction = text; chipMark = nil
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
            if self.resultID == id { self.lastAction = "" }
        }
    }
    private func blink(_ list: [Item]) {
        decidedIDs = Set(list.map(\.id)); flashID = UUID()
    }
    /// The next photo is on stage on the key itself, so the flash never waits for the decided one. It stays on the
    /// photo when that is still up (a tile X removes takes its own red edge with it). When the decided photo is
    /// already gone, the colour pulses on the status line and its badge joins the chip, never on the next photo.
    private func confirm(_ focus: Item, _ mark: Mark, _ tiles: [Item]) {
        guard view != .grid else { return }
        let gone: Bool
        if view == .one { gone = currentID != focus.id }
        else {
            let shown = Set(sidePage.map(\.id))
            let left = tiles.filter { decidedIDs.contains($0.id) && !shown.contains($0.id) }
            gone = current?.moment != focus.moment || !(left.isEmpty || compareReflow && left.map(\.id) == [focus.id])
        }
        guard gone else { return }
        pulseMark = mark; chipMark = mark; pulseID = UUID()
    }
    private var onScreen: [Item] { view == .side ? Array(sidePage) : [] }

    /// `toggle` is for the mouse: clicking a lit button switches it off. The keys never take a mark away.
    func decide(_ m: Mark, toggle: Bool = false, stayInMoment: Bool = false) {
        guard !finished, !closing, !cardRemoved, let c = current, let i = currentIndex else { return }
        let old = visible, side = view == .side ? sideItems : [], tiles = onScreen
        if toggle && c.mark == m { clearMark(); return }
        var flashed = false
        defer { if flashed { confirm(c, m, tiles) } }
        if c.mark != m {
            if view == .side && m == .reject { compareReflow = true }
            apply([(c, m)]); blink([c]); flashed = true; tell(m == .pick ? "Picked" : "Rejected")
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
                tell(l.count == 1 ? "Kept 1 photo" : "Kept 1, dropped \(dropped)")
            }
        }
        if view == .grid && currentIndex != nil { if let n = visible[(currentIndex! + 1)...].first(where: { $0.moment != c.moment }) { currentID = n.id }; return }
        advance(old, from: i) { $0.moment != c.moment }
    }
    /// Nothing more to keep here. Frames already picked stay picked.
    func dropMoment() {
        guard !finished, !closing, !cardRemoved, let c = current, let i = currentIndex else { return }
        let old = visible, all = old.filter { $0.moment == c.moment }, out = all.filter { $0.mark != .pick }, tiles = onScreen
        var flashed = false
        defer { if flashed { confirm(c, .reject, tiles) } }
        if filter != .picked, out.contains(where: { $0.mark != .reject }) {
            apply(out.map { ($0, .reject) }); blink(out); flashed = true
            tell(all.count > out.count ? "Kept \(all.count - out.count), dropped \(out.count)"
                 : out.count == 1 ? "Dropped 1 photo" : "Dropped \(out.count)")
        }
        advance(old, from: i) { $0.moment != c.moment }
    }
    func dropAll(_ list: [Item]) {
        guard !closing, !cardRemoved else { return }
        let out = list.filter { $0.mark == .none }
        guard !out.isEmpty else { return }
        apply(out.map { ($0, .reject) }); tell("Dropped \(out.count)")
        if currentIndex == nil { currentID = visible.first?.id }
    }
    /// Every file goes home and every mark is cleared. One undo reverses it.
    func putBack() {
        guard !cardRemoved, !closing else { return }
        let l = items.filter { $0.mark != .none }
        guard !l.isEmpty else { say("Nothing to put back"); return }
        showSend = false; filter = .all; apply(l.map { ($0, .none) }); lastAction = ""; finished = false
        currentID = visible.first?.id; say("Everything is back. ⌘Z undoes this.", long: true)
    }
    func clearMark() {
        guard !closing, !cardRemoved, let c = current, c.mark != .none else { return }
        let old = visible, i = currentIndex ?? 0
        apply([(c, .none)]); tell("Mark cleared")
        if currentIndex == nil { advance(old, from: i) }
    }
    func rate(_ n: Int, advanceImmediately: Bool = false) {
        guard !finished, !closing, !cardRemoved, let c = current, let i = currentIndex else { return }
        let old = visible
        let stars = n
        guard stars != c.stars else { return }
        remember([c]); c.stars = stars
        tell(stars == 0 ? "Rating cleared" : String(repeating: "★", count: stars))
        if splitBy == .stars { sync(c) }
        recompute(); scheduleSave()
        if currentIndex == nil || (stars > 0 && (advanceImmediately || advanceAfterRating)) {
            advance(old, from: i)
        }
    }
    func setAlbum(_ a: String?) {
        guard !closing, !cardRemoved, let c = current, c.album != a else { return }
        let old = visible, i = currentIndex ?? 0
        remember([c]); c.album = a; if a != nil { lastAlbum = a }
        if splitBy == .album { sync(c) }
        recompute(); scheduleSave(); if currentIndex == nil { advance(old, from: i) }
    }
    func albumKey(_ n: Int) {
        guard albums.indices.contains(n) else { return }
        setAlbum(current?.album == albums[n] ? nil : albums[n]); if let a = current?.album { say("In \(a)") }
    }
    func newAlbum() {
        if SelfTest.quiet("new album") { return }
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
        guard let edit = undoStack.popLast() else { tell("Nothing to undo", record: false); return }
        redoStack.append(revert(edit, label: "Undone"))
    }
    func redo() {
        guard !closing, !cardRemoved, guideStep == nil, stage == .cull else { return }
        guard let edit = redoStack.popLast() else { tell("Nothing to redo", record: false); return }
        undoStack.append(revert(edit, label: "Redone"))
    }
    private func revert(_ edit: Edit, label: String) -> Edit {
        let inverse: Edit = (edit.current, edit.states.map { ($0.item, $0.item.mark, $0.item.stars, $0.item.album) }, edit.caption)
        for s in edit.states { s.item.mark = s.mark; s.item.stars = s.stars; s.item.album = s.album; sync(s.item) }
        finished = false; recompute()
        if let c = edit.current { if order[c] == nil { clearFilters() }; currentID = c }
        tell(edit.caption.isEmpty ? label : "\(label): \(edit.caption.prefix(1).lowercased() + edit.caption.dropFirst())", record: false)
        scheduleSave()
        return inverse
    }
    func toggleZoom() {
        guard let c = current, c.kind == .photo else { return }
        if zoom.mode != .fit { zoom.reset() } else { zoom.mode = .pixels }
    }
    func setView(_ v: ViewMode) {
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
            let problem = "\(i.name) was moved in an earlier session. Sift left its delivered file in place."
            i.problem = problem
            problems = items.filter { $0.problem != nil }.count
            say(problem, bad: true)
            return
        }
        guard w != nil || i.sent != nil || fileJobs[i.id] != nil || i.problem != nil else { return }
        pending += 1
        fileJobs[i.id, default: 0] += 1
        let delay = testTransferDelay, rejected = i.mark == .reject
        engineQ.async {
            let (have, again, known) = DispatchQueue.main.sync {
                if w != nil && i.mark == .pick { self.transferName = i.name }
                return (i.sent, again || i.problem != nil, self.family[Engine.stem(i.files[0].path)] ?? [])
            }
            if delay > 0 { Thread.sleep(forTimeInterval: delay) }
            var (now, err, left) = Engine.reconcile(files: i.files, known: known, have: have, want: w, again: again)
            if err is Engine.OtherDisk, rejected { err = EngineError(text: Self.rejectsStay) }
            DispatchQueue.main.sync {
                if i.sent != now { i.sent = now }
                if !self.hadFirstPick, i.mark == .pick, let now, let w,
                   err == nil, self.want(i) == w {
                    self.announceFirstPick("First pick \(now.mode == .copy ? "copied" : "moved") to \(self.destinationPath)")
                }
                let p = err?.localizedDescription; if i.problem != p { i.problem = p }
                self.pending -= 1
                if self.fileJobs[i.id] == 1 { self.fileJobs[i.id] = nil }
                else { self.fileJobs[i.id, default: 1] -= 1 }
                self.left += left
                if self.pending == 0 {
                    self.transferName = nil
                    // Files that stayed where they are, said once when all is done.
                    if let first = self.left.first { self.say(first + (self.left.count > 1 ? " (and \(Fmt.plural(self.left.count - 1, "more file")))." : "."), long: true); self.left = [] }
                }
                self.deliveryProblems[i.id] = err.map(Problem.init)
                if err != nil { self.dismissedProblem = nil }
                self.problems = self.items.filter { $0.problem != nil }.count
                self.scheduleSave()
            }
        }
    }
    func resync(again: Bool = false) {
        guard !cardRemoved else { return }
        for i in items {
            let w = want(i)
            if w == nil && i.sent == nil && i.problem == nil && fileJobs[i.id] == nil { continue }
            if fileJobs[i.id] == nil, let w, let s = i.sent, w.mode == s.mode, w.folder == s.folder, !again || (i.problem == nil && missing(i) == nil) { continue }
            sync(i, again: again)
        }
    }
    static let rejectsStay = "Rejected photos can only move on the same disk. Choose Leave rejects."
    /// Changing where or how picks go also re-files what was already picked, so the folder always matches the screen.
    func changeSending(dest d: URL? = nil, mode m: SendMode? = nil, split s: SplitBy? = nil, moveRejects r: Bool? = nil) {
        guard !cardRemoved else { return }
        if !copyOnly {      // Move works inside one disk only. Said here, before anything changes.
            let was = dest; dest = d ?? dest; let picks = Engine.sameDisk(source, dest), rejects = Engine.sameDisk(source, rejectsFolder); dest = was
            if (m ?? mode) == .move, !picks, d != nil || m != nil || s != nil { say(Engine.OtherDisk().localizedDescription, bad: true); return }
            if r ?? (d != nil && moveRejects), !rejects { say(Self.rejectsStay, bad: true); return }
        }
        if let d, d != dest {
            if toast?.text.contains(destinationPath) == true { toast = nil }
            for (id, problem) in deliveryProblems where problem == .unwritable || problem == .full {
                deliveryProblems[id] = nil
            }
            dest = d; dismissedProblem = nil
        }
        if let s { splitBy = s }
        let defaults = UserDefaults.standard
        defaults.set(splitBy.rawValue, forKey: "splitBy")
        if !copyOnly {
            if let m { mode = m; defaults.set(m.rawValue, forKey: "mode") }; if let r { moveRejects = r; defaults.set(r, forKey: "moveRejects") }
        }
        guard stage == .cull else { return }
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
            do { try fm.createDirectory(at: dest, withIntermediateDirectories: true) }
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
        guard !urls.isEmpty else { say("Pick something first"); return }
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
        guard !urls.isEmpty else { say("Pick something first"); return }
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

    // MARK: bars

    private var sleepWork: DispatchWorkItem?
    func wake(_ s: Double = 1.8) {
        if !awake { awake = true }
        sleepWork?.cancel(); let w = DispatchWorkItem { [weak self] in self?.awake = false }; sleepWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + s, execute: w)
    }

    // MARK: remembering

    func say(_ t: String, bad: Bool = false, long: Bool = false, reveal: Bool = false) {
        let n = Toast(text: t, bad: bad, reveal: reveal); toast = n
        DispatchQueue.main.asyncAfter(deadline: .now() + (bad || long ? 6 : reveal ? 4 : 2.5)) { if self.toast?.id == n.id { self.toast = nil } }
    }
    func save() { scheduleSave() }
    private func scheduleSave() {
        guard stage == .cull else { return }
        saveWork?.cancel(); let w = DispatchWorkItem { [weak self] in self?.saveNow() }; saveWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: w)
    }
    func saveNow() {
        saveWork?.cancel(); guard !items.isEmpty else { return }
        var rec = stale
        for i in items where i.mark != .none || i.stars > 0 || i.album != nil || i.sent != nil {
            rec[i.id] = Record(files: i.files.map(\.path), kind: i.kind, meta: i.meta, stamp: i.stamp, mark: i.mark, stars: i.stars, album: i.album, sent: i.sent)
        }
        let f = SessionFile(source: source.path, dest: dest.path, mode: mode, splitBy: splitBy, moveRejects: moveRejects, albums: albums, current: currentID, total: items.count, sort: sort, section: section, records: rec, hadFirstPick: hadFirstPick)
        if let d = try? JSONEncoder().encode(f) { try? d.write(to: sessionURL(source), options: .atomic) }
        recents.removeAll { $0.path == source.path }
        recents.insert(Recent(path: source.path, total: items.count, seen: items.count - (counts[.left] ?? 0), picked: counts[.picked] ?? 0), at: 0)
        recents = Array(recents.prefix(8))
        if let d = try? JSONEncoder().encode(recents) { try? d.write(to: home.appendingPathComponent("recents.json"), options: .atomic) }
    }
    private func loadRecents() {
        recents = (try? Data(contentsOf: home.appendingPathComponent("recents.json"))).flatMap { try? JSONDecoder().decode([Recent].self, from: $0) } ?? []
    }
    func forget(_ r: Recent) {
        recents.removeAll { $0.path == r.path }; welcomeSelection = min(welcomeSelection, max(0, cards.count + recents.count - 1))
        if let d = try? JSONEncoder().encode(recents) { try? d.write(to: home.appendingPathComponent("recents.json"), options: .atomic) }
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
            if chars == "r", stage == .cull, problem != nil || deliveredCount < picked.count { if !held { resync(again: true) }; return true }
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
        if awake { sleepWork?.cancel(); awake = false; overBar = false }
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
            default: break
            }
            return true
        }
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
        case 53: if zoom.mode != .fit { zoom.reset() } else if view == .grid { setView(lastPhotoView) } else if showSend { showSend = false }; return true
        case 48: toggleBars(); return true
        default: break
        }
        switch chars {
        case "p": noteKey("P"); decide(.pick)
        case "x": noteKey("X"); decide(.reject)
        case "u": clearMark()
        case "0", "1", "2", "3", "4", "5": noteKey(chars); rate(Int(chars)!, advanceImmediately: shift && !alt)
        case "e": setView(.one); exposureMigration()
        case "c": setView(.side)
        case "g": setView(.grid)
        case "-", "=", "+": if view == .grid { resizeGrid(chars == "-" ? -1 : 1) }
        case "f": (NSApp.keyWindow ?? NSApp.windows.first(where: \.canBecomeKey))?.toggleFullScreen(nil)
        case "b": toggleBars()
        case "z": if view != .grid { toggleZoom() }
        case "i": tools.info.toggle()
        case "o": if shift { tools.flip = (tools.flip + 1) % 4 } else { tools.guide = tools.next(tools.guide); say(tools.guide.label) }
        case "r": tools.crop = tools.next(tools.crop); say(tools.crop.label)
        case "w": tools.clipping.toggle(); exposureMigration()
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
    private func toggleBars() {
        pinned.toggle()
        if !pinned { awake = false; overBar = false }
    }
    private func exposureMigration() {
        let defaults = UserDefaults.standard
        let n = defaults.integer(forKey: "exposureMigration")
        guard n < 2 else { return }
        defaults.set(n + 1, forKey: "exposureMigration")
        tell("Exposure marks moved to W. E is now the single view.", record: false)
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

extension String { var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() } }
