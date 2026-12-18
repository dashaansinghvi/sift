import SwiftUI
import UniformTypeIdentifiers

struct Key: View {
    let t: String
    var active = false
    var large = false
    init(_ t: String, active: Bool = false, large: Bool = false) {
        self.t = t; self.active = active; self.large = large
    }
    var body: some View {
        Text(t).font(large ? .system(size: 15, weight: .medium) : Theme.caption)
            .foregroundStyle(active ? Theme.textPrimary : Theme.textSecondary)
            .padding(.horizontal, 4).frame(minWidth: 18, minHeight: large ? 28 : 18)
            .background(RoundedRectangle(cornerRadius: 4).strokeBorder(Theme.hairline))
    }
}
struct Quiet: ButtonStyle {
    var on = false, tint = Theme.textPrimary, big = false
    func makeBody(configuration c: Configuration) -> some View {
        c.label.font(big ? Theme.bodyStrong : Theme.body).foregroundStyle(on ? Theme.ink : tint)
            .padding(.horizontal, big ? 16 : 8).frame(height: big ? 36 : 28)
            .background(RoundedRectangle(cornerRadius: 7).fill(on ? tint : c.isPressed ? Theme.surfaceHover : Theme.surfaceRaised))
            .contentShape(Rectangle())
    }
}

struct ActionLabel: View {
    let text: String
    let key: String
    var flash = false
    var body: some View {
        HStack(spacing: 4) { Text(text); Key(key, active: flash) }.fixedSize(horizontal: true, vertical: false)
    }
}

struct TransferBar: View {
    let fraction: Double
    let tint: Color
    var body: some View {
        GeometryReader { g in
            Capsule().fill(Theme.hairline).overlay(alignment: .leading) {
                Capsule().fill(tint).frame(width: g.size.width * min(1, max(fraction, 0)))
            }
        }.frame(height: 4)
    }
}

// MARK: root

struct Root: View {
    @EnvironmentObject var s: Store
    var body: some View {
        ZStack {
            Theme.canvas.ignoresSafeArea()
            switch s.stage {
            case .welcome: Welcome(dropping: s.dropping)
            case .scanning: if s.scanVisible { Scanning() }
            case .setup: Setup()
            case .cull: Cull()
            }
            if let t = s.toast, s.guideStep == nil || t.bad {
                VStack {
                    Spacer()
                    HStack(spacing: 8) {
                        if t.bad { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Theme.warn) }
                        Text(t.text).lineLimit(2)
                        if t.reveal { Button("Show") { s.revealDest() }.buttonStyle(Quiet()) }
                    }.font(Theme.body).padding(.horizontal, 16).padding(.vertical, 8)
                        .background(Theme.surfaceRaised, in: RoundedRectangle(cornerRadius: 10))
                        .shadow(color: Theme.shadow, radius: 12, y: 4)
                        .padding(.bottom, s.stage == .cull ? (s.barsOn && s.view != .grid ? 128 : 40) : 40)
                }.transition(.opacity)
            }
            if s.dropping {
                Rectangle().strokeBorder(Theme.focus, lineWidth: 2).ignoresSafeArea().allowsHitTesting(false)
                    .transition(.opacity)
            }
            if s.stage != .cull, s.showHelp { Help() }
        }
        .animation(Theme.fade(0.16), value: s.toast?.id)
        .animation(Theme.fade(0.12), value: s.dropping)
        .foregroundStyle(Theme.textPrimary).monospacedDigit().preferredColorScheme(.dark)
        .frame(minWidth: 1180, minHeight: 600)
        .onDrop(of: [.fileURL], isTargeted: $s.dropping) { p in
            guard let provider = p.first else { return false }
            _ = provider.loadObject(ofClass: URL.self) { u, _ in
                if let u { DispatchQueue.main.async { s.open(u) } }
            }
            return true
        }
        .onOpenURL { s.open($0) }
    }
}

struct Scanning: View {
    @EnvironmentObject var s: Store
    var body: some View {
        VStack(spacing: 12) {
            Text(s.sourceName).font(Theme.title)
            if s.scanTotal > 0 {
                TransferBar(fraction: Double(s.scanDone) / Double(s.scanTotal), tint: Theme.textPrimary)
                Text("Reading \(s.scanDone) of \(s.scanTotal)").font(Theme.meta).foregroundStyle(Theme.textSecondary)
            } else {
                ProgressView().progressViewStyle(.linear).controlSize(.small)
                Text("Looking for photos…").font(Theme.meta).foregroundStyle(Theme.textSecondary)
            }
            Button { s.closeSession() } label: { ActionLabel(text: "Cancel", key: "Esc") }.buttonStyle(Quiet())
        }.frame(width: 320)
    }
}

struct Welcome: View {
    @EnvironmentObject var s: Store
    var dropping = false
    var body: some View {
        VStack(spacing: 16) {
            Spacer(minLength: 0)
            VStack(spacing: 8) {
                Text("Sift").font(Theme.display)
                Text(dropping ? "Let go to open" : "Drop a folder or a card here")
                    .font(Theme.meta).foregroundStyle(Theme.textSecondary)
            }
            Button { s.chooseFolder() } label: { ActionLabel(text: "Open folder", key: "⌘O") }
                .buttonStyle(Quiet(on: true, big: true))
            if s.problem == .unreadable, s.dismissedProblem != .unreadable { ProblemBanner(problem: .unreadable) }
            ScrollView {
                VStack(spacing: 4) {
                    ForEach(Array(s.cards.enumerated()), id: \.element.path) { n, volume in
                        Button { s.openCard(volume) } label: {
                            HStack(spacing: 12) {
                                Image(systemName: "sdcard")
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(Store.volumeName(volume)).font(Theme.bodyStrong)
                                    Text("Camera card · copy only").font(Theme.meta).foregroundStyle(Theme.textSecondary)
                                }
                                Spacer()
                                if n == s.welcomeSelection { ActionLabel(text: "Open", key: "⏎") }
                            }.padding(.horizontal, 12).frame(height: 44)
                        }.buttonStyle(Row(selected: n == s.welcomeSelection))
                    }
                    ForEach(Array(s.welcomeRecents.enumerated()), id: \.element.id) { n, r in
                        let selected = n + s.cards.count == s.welcomeSelection
                        Button { s.open(URL(fileURLWithPath: r.path)) } label: {
                            HStack(spacing: 12) {
                                Image(systemName: "folder").foregroundStyle(Theme.textSecondary)
                                Text((r.path as NSString).lastPathComponent).font(Theme.bodyStrong).lineLimit(1)
                                Spacer()
                                TransferBar(fraction: Double(r.seen) / Double(max(r.total, 1)), tint: Theme.pick)
                                    .frame(width: 64)
                                Text(r.seen >= r.total ? "Done · \(r.picked) picked" : "\(r.total - r.seen) left · \(r.picked) picked")
                                    .font(Theme.meta).foregroundStyle(Theme.textSecondary)
                                if selected { Key("⏎") }
                            }.padding(.horizontal, 12).frame(height: 44)
                        }.buttonStyle(Row(selected: selected)).contextMenu {
                            if r.seen > 0 { Button("Put everything back") { s.open(URL(fileURLWithPath: r.path)) { s.putBack() } } }
                            Button("Remove from this list") { s.forget(r) }
                        }
                    }
                }
            }.frame(maxHeight: CGFloat(min(8, s.recents.count) + s.cards.count) * 48)
            Spacer(minLength: 0)
            Spacer(minLength: 0)
        }.frame(width: 480).frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
struct Row: ButtonStyle {
    var selected = false
    func makeBody(configuration c: Configuration) -> some View {
        c.label.contentShape(Rectangle()).background(
            selected || c.isPressed ? Theme.surfaceHover : Theme.surface,
            in: RoundedRectangle(cornerRadius: 7))
    }
}

// MARK: first look at a folder

struct Setup: View {
    @EnvironmentObject var s: Store
    @FocusState private var editingShoot: Bool
    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            VStack(alignment: .leading, spacing: 8) {
                Text(s.sourceName).font(Theme.display)
                Text(summary).font(Theme.body).foregroundStyle(Theme.textSecondary)
            }
            if s.cardRemoved { ProblemBanner(cardRemoved: true) }
            if s.onCameraCard {
                HStack(spacing: 8) {
                    Text("Shoot name").font(Theme.bodyStrong)
                    TextField("Shoot name", text: Binding(get: { s.shootName }, set: s.renameShoot))
                        .labelsHidden().focused($editingShoot)
                        .onAppear { editingShoot = true }
                        .onSubmit { if !s.cardRemoved { s.start() } }
                        .onExitCommand { s.closeSession() }
                        .font(Theme.body).disabled(s.cardRemoved)
                }
            }
            SendOptions(setup: true)
            HStack(spacing: 12) {
                Button { s.start() } label: { ActionLabel(text: "Start", key: "⏎") }
                    .buttonStyle(Quiet(on: true, big: true)).disabled(s.cardRemoved)
                Button { s.closeSession() } label: { ActionLabel(text: "Back", key: "Esc") }.buttonStyle(Quiet())
            }
        }.padding(32).frame(width: 620, alignment: .leading)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 14))
    }
    var summary: String {
        let p = s.items.filter { $0.kind == .photo }.count, v = s.items.count - p
        var t: [String] = []
        if p > 0 { t.append(Fmt.plural(p, "photo")) }; if v > 0 { t.append(Fmt.plural(v, "video")) }
        let d = s.items.map(\.meta.date)
        if let a = d.min(), let b = d.max() {
            t.append(Fmt.day.string(from: a) == Fmt.day.string(from: b) ? Fmt.dayShort.string(from: a) : "\(Fmt.dayShort.string(from: a)) to \(Fmt.dayShort.string(from: b))")
        }
        return t.joined(separator: ", ") + ". " + Fmt.plural(s.momentTotal, "moment") + " to go through."
    }
}

struct SendOptions: View {
    @EnvironmentObject var s: Store
    var setup = false
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 8) {
                Text("Picks folder").font(Theme.bodyStrong)
                Text(s.destinationPath).lineLimit(1).truncationMode(.middle).help(s.destinationPath)
                Spacer(minLength: 8)
                Button("Change…") { if let u = s.chooseDest() { s.changeSending(dest: u) } }.buttonStyle(Quiet())
            }
            if s.copyOnly {
                Label(s.modeDescription, systemImage: s.onCameraCard ? "sdcard" : "lock")
                    .foregroundStyle(Theme.textSecondary)
            } else {
                HStack(alignment: .top, spacing: 12) {
                    Button("Copy") { s.changeSending(mode: .copy) }.buttonStyle(Quiet(on: s.mode == .copy))
                    Button("Move") { s.changeSending(mode: .move) }.buttonStyle(Quiet(on: s.mode == .move))
                    VStack(alignment: .leading, spacing: 4) {
                        Text(s.modeDescription).fixedSize(horizontal: false, vertical: true)
                        Text(example).font(Theme.caption).foregroundStyle(Theme.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                HStack(spacing: 12) {
                    Button("Leave rejects") { s.changeSending(moveRejects: false) }.buttonStyle(Quiet(on: !s.moveRejects))
                    Button("Move rejects") { s.changeSending(moveRejects: true) }.buttonStyle(Quiet(on: s.moveRejects))
                    Text(s.moveRejects ? "Rejected photos move to ‘\(s.rejectsFolder.lastPathComponent)’." : "Rejected photos stay where they are.")
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            DisclosureGroup("More options") {
                VStack(alignment: .leading, spacing: 8) {
                    if setup {
                        let suggestions = s.suggestedDests()
                        if !suggestions.isEmpty {
                            Menu("Use a nearby picks folder") {
                                ForEach(suggestions, id: \.path) { u in
                                    Button(u.lastPathComponent) { s.changeSending(dest: u) }
                                }
                            }
                        }
                    }
                    Text("Sorted inside by").foregroundStyle(Theme.textSecondary)
                    HStack(spacing: 4) {
                        ForEach(SplitBy.allCases, id: \.self) { b in
                            Button(b.label) { s.changeSending(split: b) }.buttonStyle(Quiet(on: s.splitBy == b))
                        }
                    }
                }.padding(.top, 8)
            }
        }.font(Theme.body)
    }
    private var example: String {
        let original = "\(s.sourceName)/IMG_1.JPG", pick = "\(s.dest.lastPathComponent)/IMG_1.JPG"
        return s.mode == .copy ? "\(original) stays  +  \(pick)" : "\(original) → \(pick)"
    }
}

struct ProblemBanner: View {
    @EnvironmentObject var s: Store
    var problem: Problem?
    var cardRemoved = false
    @StateObject private var pulse = Pulse()
    private final class Pulse: ObservableObject { @Published var active = false }
    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Theme.warn)
            VStack(alignment: .leading, spacing: 4) {
                Text(cardRemoved ? "The card was removed. Put it back to keep going."
                     : problem?.text(destination: s.dest, count: s.problems) ?? "").font(Theme.bodyStrong)
                if problem == .unreadable {
                    Text("Turn on Full Disk Access, then open it again.").font(Theme.meta).foregroundStyle(Theme.textSecondary)
                }
            }
            Spacer(minLength: 4)
            if let problem, !cardRemoved {
                Button(problem.action) { s.resolve(problem) }.buttonStyle(Quiet(tint: Theme.warn))
                Button("Dismiss") { s.dismissedProblem = problem }.buttonStyle(Quiet())
            }
        }.padding(.horizontal, 12).padding(.vertical, 4)
            // Kept to the banner's own box: a background would otherwise bleed up over the top bar.
            .background(cardRemoved && pulse.active ? Theme.surfaceHover : Theme.surface, ignoresSafeAreaEdges: [])
            .overlay(alignment: .bottom) { Theme.warn.opacity(0.35).frame(height: 1) }
            .onChange(of: s.cardPulse) { _, id in
                guard cardRemoved else { return }
                pulse.active = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
                    if s.cardPulse == id { withAnimation(Theme.fade(0.08)) { pulse.active = false } }
                }
            }
    }
}

// MARK: picking

struct Cull: View {
    @EnvironmentObject var s: Store
    var body: some View {
        ZStack {
            if s.view == .grid || s.visible.isEmpty {
                VStack(spacing: 0) {
                    TopBar().zIndex(1)
                    banner
                    StageRow(tools: s.tools) { stage }
                    BottomBar()
                    StatusLine(zoom: s.zoom)
                }.ignoresSafeArea(edges: .top)
            } else {
                VStack(spacing: 0) {
                    // A banner takes its own room, so it never covers the photo or its mark: the picture starts
                    // under the unseen twin of what is drawn above it.
                    if s.hasBanner { Color.clear.frame(height: 44); banner.hidden() }
                    StageRow(tools: s.tools) { stage }
                    StatusLine(zoom: s.zoom)
                }.ignoresSafeArea(edges: .top)
                VStack(spacing: 0) {
                    // The banner sits under the top bar, which stays for as long as the banner does. It is always
                    // the same bar, so an open Send popover does not close when a banner comes or goes.
                    let top = s.barsOn || s.hasBanner
                    TopBar().onHover { s.overBar = $0 }.opacity(top ? 1 : 0).allowsHitTesting(top)
                        .frame(height: top ? 44 : 0).clipped()
                    banner
                    Spacer(minLength: 0).allowsHitTesting(false)
                    VStack(spacing: 0) { Strip(); BottomBar() }.onHover { s.overBar = $0 }
                        .opacity(s.barsOn ? 1 : 0).allowsHitTesting(s.barsOn)
                }.padding(.bottom, 28).ignoresSafeArea(edges: .top)
                    .animation(Theme.fade(s.barsOn ? 0.12 : 0.18), value: s.barsOn)
            }
            if s.finished && s.guideStep == nil { Done().transition(.opacity) }
            if s.showHelp { Help().transition(.opacity) }
            if let step = s.guideStep { FirstRunGuide(step: step) }
        }
        .animation(Theme.fade(0.14), value: s.finished)
        .animation(Theme.fade(s.showHelp ? 0.14 : 0.10), value: s.showHelp)
        .background(WindowButtons(show: s.barsOn || s.finished || s.showHelp || s.hasBanner))
    }
    @ViewBuilder var banner: some View {
        if s.cardRemoved { ProblemBanner(cardRemoved: true) }
        else if let problem = s.bannerProblem { ProblemBanner(problem: problem) }
    }
    @ViewBuilder var stage: some View {
        if s.visible.isEmpty { Nothing() }
        else if s.view == .grid { Grid() }
        else if s.view == .side { SideBySide() }
        else if let c = s.current { One(item: c, zoom: s.zoom) }
    }
}

struct One: View {
    @EnvironmentObject var s: Store
    @ObservedObject var item: Item
    @ObservedObject var zoom: ZoomState
    var body: some View {
        ZStack(alignment: .bottom) {
            if item.kind == .video {
                PlayerView(player: s.video.player, tools: s.tools).onTapGesture { s.video.toggle() }
                    .overlay { fitted { VideoDetails(video: s.video, awake: s.barsOn) }.allowsHitTesting(false) }
                if s.barsOn { Scrubber(v: s.video).padding(.bottom, 124) }
            } else {
                PhotoView(item: item, zoom: zoom, tools: s.tools, onSwipe: { s.go($0) })
                    .opacity(item.mark == .reject ? 0.55 : 1)
            }
        }
        .overlay { fitted { MarkEdge(item: item) } }
        .overlay(alignment: .bottomTrailing) {
            if zoom.mode == .pixels { Navigator(item: item, zoom: zoom).padding(.trailing, 12).padding(.bottom, s.barsOn ? 124 : 12) }
        }
    }
    @ViewBuilder func fitted<V: View>(@ViewBuilder _ content: () -> V) -> some View {
        if zoom.mode == .fit, item.meta.w > 0, item.meta.h > 0 {
            content().aspectRatio(CGFloat(item.meta.w) / CGFloat(item.meta.h), contentMode: .fit)
        } else { content() }
    }
}

struct WindowButtons: NSViewRepresentable {
    let show: Bool
    func makeNSView(context: Context) -> NSView { NSView() }
    func updateNSView(_ v: NSView, context: Context) {
        for b in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] { v.window?.standardWindowButton(b)?.animator().alphaValue = show ? 1 : 0 }
    }
    static func dismantleNSView(_ v: NSView, coordinator: ()) {
        for b in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] { (v.window ?? NSApp.windows.first)?.standardWindowButton(b)?.alphaValue = 1 }
    }
}

/// The one thin line that always stays: the frames of this moment, how far along, what the last key did.
struct StatusLine: View {
    @EnvironmentObject var s: Store
    @ObservedObject var zoom: ZoomState
    var body: some View {
        GeometryReader { g in
            HStack(spacing: 8) {
                leading.frame(maxWidth: .infinity, alignment: .leading)
                if !s.lastAction.isEmpty {
                    HStack(spacing: 4) {
                        if let mark = s.chipMark { Badge(mark: mark) }
                        Text(s.lastAction).lineLimit(1)
                        if !s.lastAction.hasPrefix("Undone"), !s.lastAction.hasPrefix("Nothing"),
                           !s.lastAction.hasPrefix("Exposure"), !s.lastAction.hasPrefix("Redone") { Key("⌘Z") }
                    }.foregroundStyle(Theme.textPrimary)
                        // Chip and hints share one slot, so the one leaving goes at once and never sits under the other.
                        .transition(.asymmetric(insertion: .opacity, removal: .identity))
                } else if s.showKeyHints {
                    ViewThatFits(in: .horizontal) {
                        hints(extras: g.size.width >= 1300)
                        hints(extras: false)
                    }.layoutPriority(1).transition(.identity)
                }
                HStack(spacing: 4) {
                    Spacer(minLength: 0)
                    SendPill(status: true)
                        .overlay {
                            if s.guideStep == 3 {
                                RoundedRectangle(cornerRadius: 4).strokeBorder(Theme.focus, lineWidth: 2).allowsHitTesting(false)
                            }
                        }
                }.frame(maxWidth: .infinity, alignment: .trailing)
            }.padding(.horizontal, 12)
        }.font(Theme.meta).foregroundStyle(Theme.textSecondary)
            .frame(height: 28).background(Theme.surface)
            .overlay(alignment: .top) { StatusPulse() }
            .animation(Theme.fade(0.16), value: s.lastAction.isEmpty)
    }
    private var leading: some View {
        HStack(spacing: 8) {
            if s.isFiltered {
                Button { s.clearFilters() } label: {
                    Text("Filter: \(s.filterText)  ✕").foregroundStyle(Theme.star).lineLimit(1)
                }.buttonStyle(.plain).help("Clear filters (⌃0)")
            }
            if let c = s.current {
                Text(s.position(of: c))
                    .lineLimit(1).help("Moment \(c.moment + 1) of \(s.momentTotal) (photos taken within 2 seconds)")
                if !s.isFiltered {
                    HStack(spacing: 0) { ForEach(s.visible.filter { $0.moment == c.moment }.prefix(8)) { Dot(item: $0, on: $0.id == c.id) } }
                }
                if c.kind == .photo, zoom.mode == .pixels {
                    Text(s.view == .side ? "100% · linked" : "100%").foregroundStyle(Theme.textPrimary).fixedSize()
                }
            }
        }
    }
    private func hints(extras: Bool) -> some View {
        HStack(spacing: 8) {
            switch s.view {
            case .side:
                hint("↓", s.loneMoment ? s.downWord : "None of these"); hint("⏎", s.enterWord); hint("↑", "Keep, stay"); hint("← →", "Next photo")
            case .one:
                hint("↓", "Reject"); hint("↑", "Pick"); hint("⏎", s.enterWord); hint("← →", "Next photo")
            case .grid:
                hint("Arrows", "Move"); hint("P", "Pick"); hint("X", "Reject"); hint("⏎", "Open")
            }
            if extras { hint("⌘Z", "Undo"); hint("?", "All keys") }
        }.fixedSize()
    }
    func hint(_ cap: String, _ label: String) -> some View {
        HStack(spacing: 4) { Key(cap, active: s.flashedKey == cap); Text(label) }
    }
}

struct Dot: View {
    @ObservedObject var item: Item
    let on: Bool
    var body: some View {
        Circle().fill(item.mark == .pick ? Theme.pick : item.mark == .reject ? Theme.rejectedDot : Theme.openDot).frame(width: 7, height: 7)
            .padding(2.5).overlay(Circle().strokeBorder(on ? Theme.white : .clear, lineWidth: 1.2))
    }
}

/// The picture, with the info panel beside it when asked for.
struct StageRow<V: View>: View {
    @EnvironmentObject var s: Store
    @ObservedObject var tools: Tools
    @ViewBuilder let stage: () -> V
    var body: some View {
        HStack(spacing: 0) {
            stage().frame(maxWidth: .infinity, maxHeight: .infinity).clipped()
            if tools.info, let c = s.current { InfoPanel(item: c) }
        }
    }
}

/// The state of the photo, always in the same corner, plus a short flash when a key lands.
struct MarkEdge: View {
    @EnvironmentObject var s: Store
    @ObservedObject var item: Item
    var body: some View {
        EdgeGlow(item: item).id(item.id)
            .overlay(alignment: .topLeading) {
                if item.mark != .none {
                    Label(item.mark == .pick ? "Picked" : "Rejected", systemImage: item.mark == .pick ? "checkmark" : "xmark")
                        .font(Theme.bodyStrong).foregroundStyle(Theme.ink).padding(.horizontal, 8).frame(height: 28)
                        .background(item.mark == .pick ? Theme.pick : Theme.reject, in: Capsule()).padding(12)
                        .transition(.opacity)
                }
            }
            .overlay(alignment: .bottomLeading) {
                if item.stars > 0 {
                    Text(String(repeating: "★", count: item.stars)).font(Theme.bodyStrong)
                        .foregroundStyle(Theme.star).shadow(color: Theme.ink, radius: 3).padding(12)
                }
            }
            .allowsHitTesting(false)
    }
}

/// On at once, gone in 140 ms.
private final class Flash: ObservableObject {
    @Published var visible = false
    @Published var color = Theme.pick
    func go(_ mark: Mark, hold: Double?, current: @escaping () -> Bool) {
        color = mark == .reject ? Theme.reject : Theme.pick
        var immediate = Transaction(animation: nil)
        immediate.disablesAnimations = true
        withTransaction(immediate) { visible = true }
        DispatchQueue.main.asyncAfter(deadline: .now() + (hold ?? 0.01)) {
            if current() { withAnimation(Theme.fade(0.13)) { self.visible = false } }
        }
    }
}

/// The flash on a decided photo that is still on stage. It only answers a key that lands while it is up, so a
/// photo arriving on stage is never flashed.
struct EdgeGlow: View {
    @EnvironmentObject var s: Store
    @ObservedObject var item: Item
    @StateObject private var model = Flash()
    var body: some View {
        Rectangle().strokeBorder(model.color, lineWidth: 4).opacity(model.visible ? 1 : 0)
            .onChange(of: s.flashID) { _, id in
                guard s.decidedIDs.contains(item.id) else { return }
                model.go(item.mark, hold: s.testHold) { s.flashID == id }
            }
            .allowsHitTesting(false)
    }
}

/// The same flash along the top of the status line, for a decision whose photo has already left the stage.
struct StatusPulse: View {
    @EnvironmentObject var s: Store
    @StateObject private var model = Flash()
    var body: some View {
        model.color.frame(height: 2).opacity(model.visible ? 1 : 0)
            .onChange(of: s.pulseID) { _, id in model.go(s.pulseMark, hold: s.testHold) { s.pulseID == id } }
            .allowsHitTesting(false)
    }
}

struct Navigator: View {
    let item: Item
    @ObservedObject var zoom: ZoomState
    var body: some View {
        GeometryReader { g in
            let scale = NSApp.keyWindow?.backingScaleFactor ?? 2
            let w = max(1, CGFloat(item.meta.w) / scale), h = max(1, CGFloat(item.meta.h) / scale)
            let fit = min(120 / w, 80 / h), nw = w * fit, nh = h * fit
            let vx = min(1, g.size.width / w), vy = min(1, g.size.height / h)
            let cx = min(max(zoom.center.x, vx / 2), 1 - vx / 2)
            let cy = min(max(zoom.center.y, vy / 2), 1 - vy / 2)
            Thumb(item: item, whole: true).frame(width: nw, height: nh)
                .overlay(alignment: .topLeading) {
                    Rectangle().strokeBorder(Theme.white, lineWidth: 1)
                        .frame(width: vx * nw, height: vy * nh)
                        .offset(x: (cx - vx / 2) * nw, y: (cy - vy / 2) * nh)
                }
                .padding(4).background(Theme.surfaceRaised, in: RoundedRectangle(cornerRadius: 4))
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
        }.allowsHitTesting(false)
    }
}

struct VideoDetails: View {
    @ObservedObject var video: VideoModel
    let awake: Bool
    var body: some View {
        Color.clear.overlay(alignment: .topLeading) {
            Text("VIDEO · \(Fmt.clock(video.length))").font(Theme.caption).padding(8)
                .background(Theme.posterLabel, in: Capsule()).padding(12)
        }.overlay(alignment: .bottom) {
            if !awake {
                GeometryReader { g in
                    Theme.pick.frame(width: g.size.width * (video.length > 0 ? min(1, video.time / video.length) : 0))
                }.frame(height: 2)
            }
        }
    }
}

struct SideBySide: View {
    @EnvironmentObject var s: Store
    var body: some View {
        let list = s.sidePage, focus = s.currentID, more = s.sideRemaining
        GeometryReader { g in
            let cols = columns(list, g.size)
            let rows = max(1, Int(ceil(Double(list.count) / Double(cols))))
            let w = (g.size.width - CGFloat(cols - 1) * 4) / CGFloat(cols)
            let h = (g.size.height - CGFloat(rows - 1) * 4) / CGFloat(rows)
            ZStack(alignment: .topLeading) {
                ForEach(Array(list.enumerated()), id: \.element.id) { index, item in
                    let box = CGRect(x: CGFloat(index % cols) * (w + 4), y: CGFloat(index / cols) * (h + 4), width: w, height: h)
                    Tile(item: item, zoom: s.zoom, on: item.id == focus, alone: list.count == 1,
                         index: index + 1, more: index == list.count - 1 ? more : 0)
                        .frame(width: w, height: h).clipped()
                        .position(x: box.midX, y: box.midY)
                        // A tile arrives at once. Only the one X throws out fades, as the rest close up.
                        .transition(.asymmetric(insertion: .identity, removal: .modifier(
                            active: Departing(progress: 1, store: s, item: item, box: box),
                            identity: Departing(progress: 0, store: s, item: item, box: box))))
                }
            }.frame(width: g.size.width, height: g.size.height)
                .animation(s.compareReflow ? Theme.fade(s.testHold ?? 0.16) : nil, value: list.map(\.id))
                .overlay {
                    if s.guideStep == 1 { GuideFocus().allowsHitTesting(false) }
                }
        }.padding(4)
    }
    private func columns(_ l: ArraySlice<Item>, _ z: CGSize) -> Int {
        let a = l.first.map { $0.meta.h > 0 ? CGFloat($0.meta.w) / CGFloat($0.meta.h) : 1.5 } ?? 1.5
        return (1...max(1, l.count)).max { area($0, l.count, a, z) < area($1, l.count, a, z) } ?? 1
    }
    private func area(_ c: Int, _ n: Int, _ a: CGFloat, _ z: CGSize) -> CGFloat {
        let r = max(1, ceil(CGFloat(n) / CGFloat(c))), w = z.width / CGFloat(c), h = z.height / r
        let k = min(w / a, h); return k * k * a
    }
}

/// The tile X throws out keeps its red edge and ✕ while it fades. It is already off the stage and takes no clicks.
struct Departing: ViewModifier, Animatable {
    var progress: Double
    let store: Store
    let item: Item
    let box: CGRect
    var animatableData: Double { get { progress } set { progress = newValue } }
    func body(content: Content) -> some View {
        content.overlay {
            if progress > 0, item.mark == .reject, store.decidedIDs == [item.id] {
                Rectangle().strokeBorder(Theme.reject, lineWidth: 4)
                    .overlay(alignment: .topLeading) { Badge(mark: .reject).padding(8) }
                    .aspectRatio(item.meta.h > 0 && store.zoom.mode == .fit ? CGFloat(item.meta.w) / CGFloat(item.meta.h) : nil, contentMode: .fit)
                    .frame(width: box.width, height: box.height)
                    .position(x: box.midX, y: box.midY)
                    .transition(.identity)
            }
        }
        .opacity(1 - progress)
        .allowsHitTesting(progress == 0)
    }
}

struct Tile: View {
    @EnvironmentObject var s: Store
    @ObservedObject var item: Item
    @ObservedObject var zoom: ZoomState
    let on: Bool, alone: Bool
    let index: Int, more: Int
    var body: some View {
        Group {
            if item.kind == .video {
                Thumb(item: item, whole: true).onTapGesture { s.currentID = item.id }
                    .onTapGesture(count: 2) { s.currentID = item.id; s.openCurrentInOne() }
            } else {
                PhotoView(item: item, zoom: zoom, tools: s.tools, clickZooms: alone || on,
                          onClick: { s.currentID = item.id }, onSwipe: { s.goMoment($0) })
            }
        }.overlay {
            if zoom.mode == .fit, item.meta.w > 0, item.meta.h > 0 {
                marks.aspectRatio(CGFloat(item.meta.w) / CGFloat(item.meta.h), contentMode: .fit)
            } else { marks }
        }
        .overlay(alignment: .top) {
            if more > 0 {
                Button { s.showMoreTiles() } label: { ActionLabel(text: "+\(more) more", key: "→") }
                    .buttonStyle(Quiet()).padding(8).help("Show the next photo in this moment")
            }
        }
    }
    var marks: some View {
        // The ring jumps to the next frame on the key, even while the tiles are still gliding.
        Rectangle().strokeBorder(Theme.focus, lineWidth: 3).animation(nil) { $0.opacity(on ? 1 : 0) }
            // Only decided tiles flash, and only ones that stay: a tile X removes is drawn by Departing.
            .overlay { EdgeGlow(item: item).id(item.id) }
            .overlay(alignment: .topLeading) { Badge(mark: item.mark).padding(8) }
            .overlay(alignment: .topTrailing) {
                Text("\(index)").font(Theme.caption).foregroundStyle(Theme.textSecondary)
                    .frame(minWidth: 22, minHeight: 22).background(Theme.posterLabel, in: Capsule()).padding(8)
            }
            .overlay(alignment: .bottomLeading) {
                if item.stars > 0 { Text(String(repeating: "★", count: item.stars)).foregroundStyle(Theme.star).padding(8) }
            }
            .overlay {
                if item.kind == .video {
                    Text("▶").font(Theme.title).padding(8).background(Theme.posterLabel, in: Capsule())
                }
            }.allowsHitTesting(false)
    }
}

struct Grid: View {
    @EnvironmentObject var s: Store
    var body: some View {
        GeometryReader { g in
            let cols = max(1, Int((g.size.width - 24) / (s.gridSize + 8)))
            ScrollViewReader { p in
                ScrollView {
                    LazyVGrid(columns: Array(repeating: GridItem(.fixed(s.gridSize), spacing: 8), count: cols),
                              alignment: .center, spacing: 8, pinnedViews: [.sectionHeaders]) {
                        ForEach(s.sections()) { sec in
                            SwiftUI.Section {
                                ForEach(Array(sec.items.enumerated()), id: \.element.id) { n, i in
                                    let first = n == 0 || sec.items[n - 1].moment != i.moment
                                    VStack(alignment: .leading, spacing: 4) {
                                        Cell(item: i, on: i.id == s.currentID)
                                        if i.momentCount > 1 {
                                            Theme.hairline.frame(height: 2)
                                                .padding(.trailing, n + 1 < sec.items.count && n % cols < cols - 1 && sec.items[n + 1].moment == i.moment ? -8 : 0)
                                            Text(first ? "×\(i.momentCount)" : " ").font(Theme.caption).foregroundStyle(Theme.textSecondary)
                                        } else { Color.clear.frame(height: 18) }
                                    }.id(i.id)
                                }
                            } header: {
                                if !sec.title.isEmpty { header(sec) }
                            }
                        }
                    }.padding(16)
                }
                .onAppear { s.gridColumns = cols; DispatchQueue.main.async { p.scrollTo(s.currentID, anchor: .center) } }
                .onChange(of: cols) { _, n in s.gridColumns = n; p.scrollTo(s.currentID) }
                .onChange(of: s.currentID) { _, n in p.scrollTo(n) }
            }
        }
    }
    private func header(_ sec: Section) -> some View {
        let undecided = sec.items.filter { $0.mark == .none }.count
        let first = sec.items.first.map { Fmt.time.string(from: $0.meta.date) }
        let last = sec.items.last.map { Fmt.time.string(from: $0.meta.date) }
        let range = s.section == .scene && first != last ? sec.title + " to " + (last ?? "") : sec.title
        return HStack(spacing: 8) {
            Text(range).font(Theme.bodyStrong)
            Text("\(sec.items.count)").foregroundStyle(Theme.textSecondary)
            if s.section == .scene, undecided > 0 {
                Button("Reject the \(undecided) undecided") { s.dropAll(sec.items) }.buttonStyle(Quiet())
            }
        }.font(Theme.meta).frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 4).background(Theme.canvas)
    }
}

struct Cell: View {
    @EnvironmentObject var s: Store
    @ObservedObject var item: Item
    let on: Bool
    var body: some View {
        Theme.surface.aspectRatio(1, contentMode: .fit)
            .overlay(Thumb(item: item, whole: true).opacity(item.mark == .reject ? 0.30 : 1)).clipped()
            .overlay(alignment: .topLeading) { Badge(mark: item.mark).padding(6) }
            .overlay(alignment: .bottomLeading) {
                HStack(spacing: 6) {
                    if item.stars > 0 { Text(String(repeating: "★", count: item.stars)).foregroundStyle(Theme.star) }
                    if let a = item.album { Text(a).lineLimit(1) }
                }.font(.system(size: 11, weight: .semibold)).shadow(color: Theme.ink, radius: 3).padding(7)
            }
            .overlay(alignment: .bottomTrailing) {
                if item.kind == .video {
                    Text("▶ \(Fmt.clock(item.meta.duration ?? 0))").font(Theme.caption).padding(4)
                        .background(Theme.posterLabel, in: RoundedRectangle(cornerRadius: 4)).padding(4)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 4))
            .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(on ? Theme.focus : .clear, lineWidth: 3))
            .contentShape(Rectangle())
            .onTapGesture(count: 2) { s.currentID = item.id; s.setView(.one) }
            .simultaneousGesture(TapGesture().onEnded { s.currentID = item.id })
    }
}
struct Badge: View {
    let mark: Mark
    var body: some View {
        if mark != .none {
            Image(systemName: mark == .pick ? "checkmark" : "xmark").font(.system(size: 10, weight: .heavy)).foregroundStyle(Theme.ink).frame(width: 18, height: 18)
                .background(RoundedRectangle(cornerRadius: 4).fill(mark == .pick ? Theme.pick : Theme.reject))
        }
    }
}

struct Strip: View {
    @EnvironmentObject var s: Store
    var body: some View {
        ScrollViewReader { p in
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 2) {
                    ForEach(Array(s.visible.enumerated()), id: \.element.id) { n, i in
                        HStack(spacing: 0) {
                            if n > 0 && s.visible[n - 1].moment != i.moment {
                                Theme.hairline.frame(width: 1, height: 38).frame(width: 12)
                            }
                            StripCell(item: i, on: i.id == s.currentID)
                        }.id(i.id)
                    }
                }.padding(.horizontal, 14)
            }.frame(height: 60)
                .onAppear { DispatchQueue.main.async { p.scrollTo(s.currentID, anchor: .center) } }
                .onChange(of: s.currentID) { _, n in p.scrollTo(n, anchor: .center) }
                .onChange(of: s.filter) { _, _ in DispatchQueue.main.async { p.scrollTo(s.currentID, anchor: .center) } }
        }.background { Theme.chromeBlur }
    }
}
struct StripCell: View {
    @EnvironmentObject var s: Store
    @ObservedObject var item: Item
    let on: Bool
    var body: some View {
        let a = item.meta.h > 0 ? min(1.8, max(0.6, CGFloat(item.meta.w) / CGFloat(item.meta.h))) : 1.5
        Thumb(item: item).opacity(item.mark == .reject ? 0.30 : 1).frame(width: 50 * a, height: 50).clipped()
            .overlay(alignment: .bottomTrailing) { if item.kind == .video { Image(systemName: "play.fill").font(.system(size: 9)).shadow(radius: 2).padding(4) } }
            .overlay(alignment: .bottom) { if item.mark == .pick { Theme.pick.frame(height: 4) } }
            .overlay(Rectangle().strokeBorder(on ? Theme.focus : .clear, lineWidth: 2.5))
            .contentShape(Rectangle()).onTapGesture { s.currentID = item.id }
    }
}

struct Scrubber: View {
    @ObservedObject var v: VideoModel
    var body: some View {
        HStack(spacing: 12) {
            Button { v.toggle() } label: { Label(v.playing ? "Pause" : "Play", systemImage: v.playing ? "pause.fill" : "play.fill") }.buttonStyle(.plain)
            Text(Fmt.clock(v.time)).monospacedDigit()
            GeometryReader { g in
                let k = v.length > 0 ? min(1, v.time / v.length) : 0
                ZStack(alignment: .leading) {
                    Capsule().fill(Theme.rejectedDot).frame(height: 4)
                    Capsule().fill(Theme.white).frame(width: g.size.width * k, height: 4)
                }.frame(maxHeight: .infinity).contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance: 0).onChanged { e in v.seek(min(max(0, e.location.x / g.size.width), 0.999) * v.length) })
            }
            Text(Fmt.clock(v.length)).monospacedDigit()
            Button { v.muted.toggle() } label: { Label(v.muted ? "Unmute" : "Mute", systemImage: v.muted ? "speaker.slash.fill" : "speaker.wave.2.fill") }.buttonStyle(.plain)
        }.font(.system(size: 13)).padding(.horizontal, 16).frame(maxWidth: 620).frame(height: 40)
            .background(RoundedRectangle(cornerRadius: 10).fill(Theme.scrim)).padding(.horizontal, 20)
    }
}

// MARK: bars

struct TopBar: View {
    @EnvironmentObject var s: Store
    var body: some View {
        HStack(spacing: 8) {
            Button { s.closeSession() } label: { Label(s.sourceName, systemImage: "chevron.left").lineLimit(1) }
                .buttonStyle(Quiet()).frame(maxWidth: 144).help("Back to all folders")
            ForEach(Filter.allCases, id: \.self) { f in
                Button("\(f.rawValue.capitalized) \(s.counts[f] ?? 0)") { s.filter = f }
                    .buttonStyle(Quiet(on: s.filter == f, tint: f == .picked ? Theme.pick : Theme.textPrimary))
            }
            Spacer(minLength: 0)
            HStack(spacing: 4) { tab(.one, "One", "E"); tab(.side, "Moment", "C"); tab(.grid, "All", "G") }
            Spacer(minLength: 0)
            SortMenu()
            ToolsMenu(t: s.tools).frame(minHeight: 28)
            Button { s.tools.info.toggle() } label: { ActionLabel(text: "Info", key: "I") }.buttonStyle(Quiet())
            SendPill()
        }.padding(.leading, 80).padding(.trailing, 12).frame(height: 44).background { Theme.chromeBlur }
    }
    func tab(_ v: ViewMode, _ title: String, _ cap: String) -> some View {
        Button { s.setView(v) } label: { ActionLabel(text: title, key: cap) }.buttonStyle(Quiet(on: s.view == v))
    }
}

struct SortMenu: View {
    @EnvironmentObject var s: Store
    var body: some View {
        Menu {
            Picker("Sort by", selection: $s.sort) { ForEach(SortBy.allCases, id: \.self) { Text($0.label).tag($0) } }.pickerStyle(.inline)
            Picker("Sections in All", selection: $s.section) { ForEach(SectionBy.allCases, id: \.self) { Text($0.label).tag($0) } }.pickerStyle(.menu)
            Divider()
            Picker("Marks", selection: $s.filter) {
                ForEach(Filter.allCases, id: \.self) { f in Text(f.rawValue.capitalized).tag(f) }
            }.pickerStyle(.menu)
            Picker("Show", selection: $s.typeFilter) { Text("Photos and videos").tag(TypeFilter.all); Text("Only photos").tag(TypeFilter.photo); Text("Only videos").tag(TypeFilter.video) }.pickerStyle(.menu)
            Picker("Stars", selection: $s.minStars) { Text("Any").tag(0); ForEach(1...5, id: \.self) { Text($0 == 5 ? "★★★★★" : String(repeating: "★", count: $0) + " and up").tag($0) } }.pickerStyle(.menu)
            if !s.albums.isEmpty { Picker("Album", selection: $s.albumFilter) { Text("Any").tag(String?.none); ForEach(s.albums, id: \.self) { Text($0).tag(String?.some($0)) } }.pickerStyle(.menu) }
            if s.isFiltered {
                Divider()
                Button("Clear filters") { s.clearFilters() }
            }
        } label: {
            Label(s.hasDetailFilters ? "Show: \(s.visible.count) of \(s.items.count)" :
                "Show: \(s.filter.rawValue.capitalized) \(s.visible.count)", systemImage: "line.3.horizontal.decrease")
                .font(.system(size: 12.5)).monospacedDigit().foregroundStyle(s.isFiltered ? Theme.star : Theme.textPrimary)
        }.menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
    }
}
struct SendPill: View {
    @EnvironmentObject var s: Store
    var status = false
    private var anchor: SendAnchor { status ? .status : .top }
    private var showing: Binding<Bool> {
        Binding(get: { s.sendAnchor == anchor }, set: { value in
            if value { s.sendAnchor = anchor }
            else if s.sendAnchor == anchor { s.sendAnchor = nil }
        })
    }
    var body: some View {
        Button { showing.wrappedValue.toggle() } label: {
            HStack(spacing: 4) {
                if !status, s.problems > 0 {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Theme.warn)
                    Text("\(s.problems) not sent")
                }
                Text(s.destinationLabel).lineLimit(1).truncationMode(.middle)
                if status { Text("· \(s.counts[.picked] ?? 0) kept").foregroundStyle(Theme.pick).fixedSize() }
            }.padding(.horizontal, 4).frame(minHeight: 28).contentShape(Rectangle())
        }.buttonStyle(.plain).foregroundStyle(Theme.textPrimary)
            .font(status ? Theme.meta : Theme.body)
            .help("Picks folder \(s.destinationPath)")
            .popover(isPresented: showing, arrowEdge: status ? .top : .bottom) {
                VStack(alignment: .leading, spacing: 16) {
                    if let problem = s.bannerProblem { ProblemBanner(problem: problem) }
                    else if let problem = s.problem, s.problems > 0 {
                        HStack(spacing: 8) {
                            Text("⚠ \(s.problems) not \(s.pastTense)").font(Theme.bodyStrong).foregroundStyle(Theme.warn)
                            Spacer(minLength: 4)
                            Button(problem.action) { s.resolve(problem) }.buttonStyle(Quiet())
                        }
                    }
                    SendOptions()
                    Divider()
                    HStack(spacing: 8) {
                        Button("Show in Finder") { s.revealDest() }.buttonStyle(Quiet())
                        if let l = Store.lightroom { Button("Lightroom") { s.openPicks(in: l) }.buttonStyle(Quiet()) }
                        if let p = Store.photoshop { Button("This photo in Photoshop") { s.openCurrent(in: p) }.buttonStyle(Quiet()) }
                        Spacer(minLength: 0)
                        Button("Put everything back") { showing.wrappedValue = false; s.putBack() }.buttonStyle(Quiet(tint: Theme.reject))
                            .help("Every file goes back and every mark is cleared. Undo reverses it.")
                    }
                }.padding(16).frame(width: 620).background(Theme.surface)
            }
    }
}

struct BottomBar: View {
    @EnvironmentObject var s: Store
    var body: some View {
        HStack(spacing: 12) {
            if let c = s.current {
                Info(item: c, zoom: s.zoom).layoutPriority(-1)
                Spacer(minLength: 0)
                Controls(item: c)
                Spacer(minLength: 0)
                AlbumMenu(item: c)
            } else { Spacer() }
            Button { s.showHelp = true } label: { ActionLabel(text: "Keys", key: "?") }.buttonStyle(Quiet())
        }.padding(.horizontal, 16).frame(height: 52).background { Theme.chromeBlur }
    }
}
struct Controls: View {
    @EnvironmentObject var s: Store
    @ObservedObject var item: Item
    var body: some View {
        HStack(spacing: 8) {
            if s.view == .side {
                control(s.downWord, "↓") { s.noneOfThese() }
            } else {
                control("Reject", s.view == .grid ? "X" : "↓") { s.decide(.reject, toggle: true) }
            }
            if s.view == .side {
                control("Keep, stay", "↑") {
                    if item.mark == .pick { s.clearMark() } else { s.keepAndStay() }
                }
            } else {
                control("Pick", s.view == .grid ? "P" : "↑") { s.decide(.pick, toggle: true) }
            }
            if s.view == .grid { control("Open", "⏎") { s.openCurrentInOne() } }
            else { control(s.enterWord, "⏎") { s.keepOnly() } }
            Menu {
                Button("Clear stars (0)") { s.rate(0) }
                ForEach(1...5, id: \.self) { n in Button(Fmt.plural(n, "star")) { s.rate(n) } }
            } label: {
                Text(item.stars == 0 ? "Stars" : Fmt.plural(item.stars, "star"))
                    .foregroundStyle(item.stars > 0 ? Theme.star : Theme.textSecondary)
            }.menuStyle(.borderlessButton).fixedSize().frame(minHeight: 28).help("Rate from 1 to 5")
        }.disabled(s.cardRemoved)
    }
    func control(_ word: String, _ cap: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { ActionLabel(text: word, key: cap, flash: s.flashedKey == cap) }.buttonStyle(Quiet())
    }
}

struct Info: View {
    let item: Item
    @ObservedObject var zoom: ZoomState
    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                Text(item.name).font(.system(size: 12.5, weight: .medium)).lineLimit(1)
                if item.hasRaw && item.files.count > 1 { Text("+ RAW").font(.system(size: 11)).foregroundStyle(Theme.textSecondary) }
                if item.momentCount > 1 { Text("\(item.momentIndex + 1) of \(item.momentCount) in this moment").font(.system(size: 12)).foregroundStyle(Theme.textSecondary) }
            }
            Text(line).font(.system(size: 11.5)).foregroundStyle(Theme.textSecondary).lineLimit(1).monospacedDigit()
        }.frame(maxWidth: 300, alignment: .leading)
    }
    var line: String {
        let m = item.meta; var t = [Fmt.time.string(from: m.date)]
        if item.kind == .photo, zoom.mode == .pixels { t.append("100%") }
        if let x = m.shutter, x > 0 { t.append(x >= 0.4 ? String(format: "%.1fs", x) : "1/\(Int((1 / x).rounded()))") }
        if let x = m.f { t.append("f/" + String(format: "%g", (x * 10).rounded() / 10)) }
        if let x = m.iso { t.append("ISO \(x)") }
        if let x = m.focal { t.append("\(Int(x))mm") }
        return t.joined(separator: "   ")
    }
}
struct AlbumMenu: View {
    @EnvironmentObject var s: Store
    @ObservedObject var item: Item
    var body: some View {
        Menu {
            ForEach(Array(s.albums.enumerated()), id: \.element) { n, a in
                Button { s.setAlbum(item.album == a ? nil : a) } label: { Text((item.album == a ? "✓ " : "") + a + (n < 9 ? "   ⌥\(n + 1)" : "")) }
            }
            if !s.albums.isEmpty { Divider() }
            Button("New album…") { s.newAlbum() }
        } label: { Label(item.album ?? "Album", systemImage: "rectangle.stack").font(.system(size: 12.5)) }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().foregroundStyle(item.album == nil ? Theme.textSecondary : Theme.textPrimary).padding(.trailing, 8)
    }
}

// MARK: ends and help

struct Nothing: View {
    @EnvironmentObject var s: Store
    var body: some View {
        VStack(spacing: 12) {
            Text("No photos match these filters").font(Theme.title)
            Text(s.filterText).font(Theme.meta).foregroundStyle(Theme.textSecondary)
            Button { s.clearFilters() } label: { ActionLabel(text: "Clear filters", key: "⌃0") }.buttonStyle(Quiet(big: true))
        }
    }
}
