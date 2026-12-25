import SwiftUI
import UniformTypeIdentifiers

// MARK: root

struct Root: View {
    @EnvironmentObject var s: Store
    var body: some View {
        ZStack {
            Theme.bg.ignoresSafeArea()
            switch s.stage {
            case .welcome: Welcome(dropping: s.dropping)
            case .scanning: if s.scanVisible { Scanning() }
            case .setup: Setup()
            case .cull: Cull()
            }
            // While choosing, a notice has its own slot on the status line. The finish panel covers that line.
            if let t = s.toast, s.stage != .cull || s.finished && s.guideStep == nil, !s.showHelp {
                NoticePill(toast: t).transition(.opacity)
            }
            if s.dropping {
                Rectangle().strokeBorder(Theme.pick, lineWidth: 2).ignoresSafeArea().allowsHitTesting(false)
                    .transition(.opacity)
            }
            if s.stage != .cull, s.showHelp { Help() }
        }
        .animation(Theme.fade(Theme.fast), value: s.toast?.id)
        .animation(Theme.fade(Theme.barsIn), value: s.dropping)
        .foregroundStyle(Theme.text).type(Theme.body).preferredColorScheme(.dark)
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
            Text(s.sourceName).type(Theme.title).lineLimit(1).truncationMode(.middle)
            if s.scanTotal > 0 {
                TransferBar(fraction: Double(s.scanDone) / Double(s.scanTotal), tint: Theme.text,
                            word: "Reading", value: "\(s.scanDone) of \(s.scanTotal)")
                Text("Reading \(s.scanDone) of \(s.scanTotal)").type(Theme.mono).foregroundStyle(Theme.text2)
            } else {
                SearchBar()
                Text("Looking for photos…").type(Theme.small).foregroundStyle(Theme.text2)
            }
            KeyButton("Cancel", "Esc") { s.closeSession() }
        }.frame(width: 280)
    }
}

struct Welcome: View {
    @EnvironmentObject var s: Store
    var dropping = false
    var body: some View {
        GeometryReader { g in
            VStack(spacing: 24) {
                BrandMark()
                VStack(spacing: 16) {
                    headline
                    Text(dropping ? "Let go to open." : "Drop a folder or a camera card here.")
                        .type(Theme.body).foregroundStyle(Theme.text2)
                }
                KeyButton("Open folder", "⌘O", .main) { s.chooseFolder() }
                if s.problem == .unreadable, s.dismissedProblem != .unreadable { unreadable }
                else if !s.cards.isEmpty || !s.recents.isEmpty { list }
            }.frame(width: 440).padding(.bottom, 24)
                .frame(maxHeight: g.size.height * 0.74, alignment: .top)
                .padding(.top, g.size.height * 0.26)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
    }
    private var headline: some View {
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            Text("Keep the ")
            Text("one").overlay(alignment: Alignment(horizontal: .center, vertical: .firstTextBaseline)) {
                PickBar(height: 3).padding(.trailing, 1.4).alignmentGuide(.firstTextBaseline) { $0[.top] - 4 }
            }
            Text(".")
        }.type(Theme.display).accessibilityElement(children: .combine).accessibilityLabel("Keep the one.")
    }
    private var list: some View {
        ScrollView {
            VStack(spacing: 4) {
                ForEach(Array(s.cards.enumerated()), id: \.element.path) { n, volume in
                    row(n, "sdcard", Store.volumeName(volume)) { s.openCard(volume) } end: {
                        Text("Camera card · copy only").type(Theme.small).foregroundStyle(Theme.text2).fixedSize()
                    }
                }
                ForEach(Array(s.welcomeRecents.enumerated()), id: \.element.id) { n, r in
                    let done = r.seen >= r.total
                    row(n + s.cards.count, "folder", (r.path as NSString).lastPathComponent) { s.open(URL(fileURLWithPath: r.path)) } end: {
                        TransferBar(fraction: Double(r.seen) / Double(max(r.total, 1))).frame(width: 48)
                        Text(done ? "\(r.picked) kept" : "\(r.total - r.seen) left").type(Theme.mono)
                            .foregroundStyle(done ? Theme.pick : Theme.text2).fixedSize()
                    }.contextMenu {
                        if r.seen > 0 { Button("Put everything back") { s.open(URL(fileURLWithPath: r.path)) { s.putBack() } } }
                        Button("Remove from this list") { s.forget(r) }
                    }
                }
            }
        }.frame(maxHeight: CGFloat(min(8, s.recents.count + s.cards.count)) * 48 - 4)
    }
    private func row<V: View>(_ n: Int, _ icon: String, _ name: String, open: @escaping () -> Void, @ViewBuilder end: () -> V) -> some View {
        let on = n == s.welcomeSelection
        return Button(action: open) {
            HStack(spacing: 12) {
                Image(systemName: icon).font(Theme.Icon.row).foregroundStyle(Theme.text2).frame(width: 20)
                Text(name).type(Theme.label).lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 0)
                end()
                if on { Key("⏎").accessibilityHidden(true) }
            }.padding(.horizontal, 12).frame(height: 44)
                .background(on ? Theme.raised : Theme.surface, in: RoundedRectangle(cornerRadius: Theme.cornerControl))
                .contentShape(Rectangle())
        }.buttonStyle(.plain)
            // The pointer moves the same highlight as ↑ and ↓, so ⏎ always opens the row that shows it.
            .onHover { if $0 { s.welcomeSelection = n } }
    }
    private var unreadable: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                WarnIcon()
                VStack(alignment: .leading, spacing: 4) {
                    Text(Problem.unreadable.text(destination: s.dest, count: 0)).type(Theme.label)
                    Text("Turn on Full Disk Access, then open it again.").type(Theme.small).foregroundStyle(Theme.text2)
                }
            }
            HStack(spacing: 8) {
                Button(Problem.unreadable.action) { s.resolve(.unreadable) }.buttonStyle(Act.panelPlain)
                Button("Dismiss") { s.dismissedProblem = .unreadable }.buttonStyle(Act.panelGhost)
            }
        }.padding(16).frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.cornerControl))
    }
}

// MARK: first look at a folder

struct Setup: View {
    @EnvironmentObject var s: Store
    @FocusState private var editingShoot: Bool
    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            VStack(alignment: .leading, spacing: 4) {
                Text(s.sourceName).type(Theme.title).lineLimit(1).truncationMode(.middle)
                Text(summary).type(Theme.mono).foregroundStyle(Theme.text2)
            }
            if s.cardRemoved { ProblemBanner(cardRemoved: true).padding(.horizontal, -12) }
            if s.onCameraCard {
                HStack(spacing: 12) {
                    RowLabel("Shoot name")
                    TextField("Shoot name", text: Binding(get: { s.shootName }, set: s.renameShoot))
                        .textFieldStyle(.plain).labelsHidden().focused($editingShoot)
                        .onAppear { editingShoot = true }
                        .onSubmit { if !s.cardRemoved { s.start() } }
                        .onExitCommand { s.closeSession() }
                        .type(Theme.label).disabled(s.cardRemoved)
                        .padding(.horizontal, 12).frame(height: 32)
                        .background(Theme.raised, in: RoundedRectangle(cornerRadius: Theme.cornerControl))
                        .overlay(RoundedRectangle(cornerRadius: Theme.cornerControl)
                            .strokeBorder(editingShoot ? Theme.focus : Theme.lineStrong, lineWidth: editingShoot ? 2 : 1).allowsHitTesting(false))
                }
            }
            SendOptions(setup: true)
            HStack(spacing: 8) {
                KeyButton("Start", "⏎", .main) { s.start() }.disabled(s.cardRemoved)
                KeyButton("Back", "Esc") { s.closeSession() }
            }
        }.panel(width: 560)
    }
    var summary: String {
        let p = s.items.filter { $0.kind == .photo }.count, v = s.items.count - p
        var t: [String] = []
        if p > 0 { t.append(Fmt.plural(p, "photo")) }; if v > 0 { t.append(Fmt.plural(v, "video")) }
        let d = s.items.map(\.meta.date)
        if let a = d.min(), let b = d.max() { t.append(Fmt.span(a, b)) }
        t.append(Fmt.plural(s.momentTotal, "moment"))
        return t.joined(separator: " · ")
    }
}
extension Fmt {
    /// "4 Jun", "4 to 5 Jun" or "30 May to 2 Jun".
    static func span(_ a: Date, _ b: Date) -> String {
        if day.string(from: a) == day.string(from: b) { return dayShort.string(from: a) }
        let c = Calendar.current, same = c.isDate(a, equalTo: b, toGranularity: .month)
        return (same ? "\(c.component(.day, from: a))" : dayShort.string(from: a)) + " to " + dayShort.string(from: b)
    }
}
struct RowLabel: View {
    let t: String
    init(_ t: String) { self.t = t }
    var body: some View { Text(t).type(Theme.label).foregroundStyle(Theme.text2).lineLimit(1).frame(width: 104, alignment: .leading) }
}

/// Where picks go and how. The same rows in setup and in the picks popover.
struct SendOptions: View {
    @EnvironmentObject var s: Store
    var setup = false
    var body: some View {
        VStack(alignment: .leading, spacing: setup ? 24 : 16) {
            HStack(spacing: 12) {
                RowLabel("Picks folder")
                Text(s.destinationPath).type(Theme.mono).lineLimit(1).truncationMode(.middle).help(s.destinationPath)
                Spacer(minLength: 0)
                Button("Change…") { if let u = s.chooseDest() { s.changeSending(dest: u) } }.buttonStyle(Act.panelGhost).padding(.trailing, -12)
            }
            if s.copyOnly {
                HStack(spacing: 8) {
                    Image(systemName: s.onCameraCard ? "sdcard" : "lock").font(Theme.Icon.row).accessibilityHidden(true)
                    Text(s.modeDescription).type(Theme.body)
                }.foregroundStyle(Theme.text2)
            } else {
                HStack(spacing: 12) {
                    Segmented(options: [.init(value: SendMode.copy, word: "Copy"), .init(value: .move, word: "Move")],
                              chosen: s.mode) { s.changeSending(mode: $0) }
                    sentence(s.modeDescription)
                }
                HStack(spacing: 12) {
                    RowLabel("Dropped photos")
                    Segmented(options: [.init(value: false, word: "Leave"), .init(value: true, word: "Move")],
                              chosen: s.moveRejects) { s.changeSending(moveRejects: $0) }
                    sentence(s.moveRejects ? "Dropped photos move to ‘\(s.rejectsFolder.lastPathComponent)’." : "Dropped photos stay where they are.")
                }
            }
            DisclosureGroup(isExpanded: $s.moreOptions) {
                VStack(alignment: .leading, spacing: 8) {
                    if setup {
                        let suggestions = s.suggestedDests()
                        if !suggestions.isEmpty {
                            Menu {
                                ForEach(suggestions, id: \.path) { u in
                                    Button(u.lastPathComponent) { s.changeSending(dest: u) }
                                }
                            } label: { MenuLabel(text: "Use a nearby picks folder") }
                                .menuStyle(.button).buttonStyle(Act.ghost).menuIndicator(.hidden).fixedSize().padding(.leading, -12)
                        }
                    }
                    Text("Sorted inside by").type(Theme.small).foregroundStyle(Theme.text2)
                    Segmented(options: SplitBy.allCases.map { .init(value: $0, word: $0.label) }, chosen: s.splitBy, pad: setup ? 10 : 8) { s.changeSending(split: $0) }
                }.padding(.top, 8).frame(maxWidth: .infinity, alignment: .leading)
            } label: { Text("More options").type(Theme.label).foregroundStyle(Theme.text2) }
        }
    }
    private func sentence(_ t: String) -> some View {
        Text(t).type(Theme.body).foregroundStyle(Theme.text2).fixedSize(horizontal: false, vertical: true)
    }
}

// MARK: picking

/// One column of rows: top bar, a problem if there is one, the photos, the strip, the status line. No row covers another.
struct Cull: View {
    @EnvironmentObject var s: Store
    var body: some View {
        let free = s.guideStep == nil      // nothing but the guide's own row takes clicks while it is open
        ZStack {
            VStack(spacing: 0) {
                if s.barsOn { TopBar().allowsHitTesting(free).zIndex(1).transition(.opacity) }
                if s.cardRemoved { ProblemBanner(cardRemoved: true) }
                else if let problem = s.bannerProblem { ProblemBanner(problem: problem) }
                StageRow(tools: s.tools) { stage }.allowsHitTesting(free)
                if let step = s.guideStep { FirstRunGuide(step: step) }
                else if s.barsOn, s.view != .grid, !s.visible.isEmpty {
                    if s.view == .one, s.current?.kind == .video { Scrubber(v: s.video) } else { Strip().transition(.opacity) }
                }
                StatusLine(zoom: s.zoom).allowsHitTesting(free)
            }.ignoresSafeArea(edges: .top)
            if s.finished && s.guideStep == nil { Done().transition(.opacity) }
            if s.showHelp { Help().transition(.opacity) }
        }
        .animation(Theme.fade(0.14), value: s.finished)
        .animation(Theme.fade(s.showHelp ? Theme.barsIn : Theme.barsOut), value: s.showHelp)
        .background(WindowButtons(show: s.barsOn || s.finished || s.showHelp))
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
        Group {
            if item.kind == .video {
                PlayerView(player: s.video.player, tools: s.tools).onTapGesture { s.video.toggle() }
            } else {
                PhotoView(item: item, zoom: zoom, tools: s.tools, onSwipe: { s.go($0) })
            }
        }
        .speaks(item)
        .overlay {
            fitted {
                EdgeGlow(item: item).id(item.id)
                    .overlay(alignment: .bottom) { if item.mark == .pick { PickBar().offset(y: 8) } }
                    .overlay(alignment: .bottom) { if item.kind == .video { VideoProgress(video: s.video).offset(y: 12) } }
            }.allowsHitTesting(false)
        }
        .overlay { if zoom.mode == .pixels { Navigator(item: item, zoom: zoom) } }
        // 12 all round, and 12 more under the photo for its pick bar.
        .padding(12).padding(.bottom, 12)
    }
    @ViewBuilder func fitted<V: View>(@ViewBuilder _ content: () -> V) -> some View {
        if zoom.mode == .fit, let a = item.aspect { content().aspectRatio(a, contentMode: .fit) } else { content() }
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

/// The one line that always stays: where you are, what the last key did or what the next can do, where picks go.
struct StatusLine: View {
    @EnvironmentObject var s: Store
    @ObservedObject var zoom: ZoomState
    private var notice: Toast? { s.finished ? nil : s.toast.flatMap { s.guideStep == nil || $0.bad ? $0 : nil } }
    var body: some View {
        HStack(spacing: 16) {
            HStack(spacing: 8) {
                if !s.barsOn, s.isFiltered {
                    Button { s.clearFilters() } label: { HStack(spacing: 6) { Text("Filtered"); Image(systemName: "xmark").font(Theme.Icon.chevron) } }
                        .buttonStyle(Act(height: 24, pad: 8)).help("Clear filters (⌃0)").accessibilityLabel("Clear filters")
                }
                if let c = s.current { WhereAmI(item: c, zoom: zoom) }
            }.frame(minWidth: 150, maxWidth: .infinity, alignment: .leading)
            middle.layoutPriority(1)
            HStack(spacing: 8) {
                PicksButton()
                if !s.barsOn { IconButton("rectangle.topthird.inset.filled", "Show bars", tip: "Show bars (Tab)") { s.toggleBars() } }
            }.frame(minWidth: 150, maxWidth: .infinity, alignment: .trailing)
        }.padding(.horizontal, 12)
            .frame(height: 32).background(Theme.surface).topLine()
            .overlay(alignment: .top) { StatusPulse() }
            .animation(Theme.fade(Theme.fast), value: s.lastAction.isEmpty && notice == nil)
    }
    /// One slot: a notice, the result of the last key, or the hints. The newest message wins. What leaves goes at once.
    @ViewBuilder private var middle: some View {
        let come = AnyTransition.asymmetric(insertion: .opacity, removal: .identity)
        if let t = notice, s.noticeIsNewest || s.lastAction.isEmpty {
            Notice(toast: t).lineLimit(1).truncationMode(.middle).help(t.text).id(t.id).transition(come)
        } else if !s.lastAction.isEmpty {
            HStack(spacing: 6) {
                if let m = s.chipMark { Capsule().fill(m == .reject ? Theme.drop : Theme.pick).frame(width: 3, height: 12).accessibilityHidden(true) }
                Text(s.lastAction).type(Theme.small).foregroundStyle(Theme.text).lineLimit(1)
                if !s.lastAction.hasPrefix("Undone"), !s.lastAction.hasPrefix("Nothing"),
                   !s.lastAction.hasPrefix("Redone") { Key("⌘Z") }
            }.fixedSize().transition(come)
        } else if s.showKeyHints, let c = s.current {
            Hints(item: c).transition(.identity)
        }
    }
}

/// Position, dots, mark, file and camera data. Drops the least useful part first when room is short.
struct WhereAmI: View {
    @EnvironmentObject var s: Store
    @ObservedObject var item: Item
    @ObservedObject var zoom: ZoomState
    var body: some View {
        let more = details
        FitLine {
            (Text("Moment ").run(Theme.small, Theme.text2) + Text("\(item.moment + 1)").run(Theme.mono, Theme.text)
             + Text(" of ").run(Theme.small, Theme.text2) + Text("\(s.momentTotal)").run(Theme.mono, Theme.text))
                .help("Photos taken within 2 seconds are one moment")
                .accessibilityLabel(s.position(of: item)).leaves(at: 3)
            Text("\(item.moment + 1)/\(s.momentTotal)").type(Theme.mono).foregroundStyle(Theme.text).accessibilityHidden(true).leaves(at: -3)
            if let compare = s.compare {
                Text(compare.pinnedID == nil ? "Comparing" : "Pinned").type(Theme.label).foregroundStyle(Theme.text)
                if let p = compare.pinnedID, let pin = s.sideItems.first(where: { $0.id == p }) {
                    AtMost(160) { Text(pin.name).type(Theme.mono).foregroundStyle(Theme.text2).lineLimit(1).truncationMode(.middle) }.help(pin.name).leaves(at: 1)
                }
            }
            dots
            if s.view == .one, item.mark != .none {
                Text(item.mark == .pick ? "Kept" : "Dropped").type(Theme.label).foregroundStyle(item.mark == .pick ? Theme.pick : Theme.drop).leaves(at: 3)
            }
            AtMost(220) { Text(item.name).type(Theme.mono).foregroundStyle(Theme.text).lineLimit(1).truncationMode(.middle) }.help(item.name).leaves(at: 2)
            if !more.isEmpty { text(more).leaves(at: 2) }
            if s.view == .one, item.kind == .photo { text(item.cameraData.map { ($0, Theme.text2) }).leaves(at: 1) }
        }.frame(height: 32)
    }
    @ViewBuilder private var dots: some View {
        let frames = s.compare != nil ? s.sideItems : s.visible.filter { $0.moment == item.moment }
        if frames.count > 8 {
            Text("\((frames.firstIndex { $0.id == item.id } ?? 0) + 1)/\(frames.count)").type(Theme.mono).foregroundStyle(Theme.text).fixedSize().accessibilityHidden(true)
        } else {
            HStack(spacing: 4) { ForEach(frames) { Dot(item: $0, on: $0.id == item.id) } }.padding(.horizontal, 3)
        }
    }
    private var details: [(String, Color)] {
        var t: [(String, Color)] = []
        if item.hasRaw && item.files.count > 1 { t.append(("+ RAW", Theme.text2)) }
        if item.stars > 0 { t.append((item.starText, Theme.text)) }
        if let a = item.album { t.append((a, Theme.text2)) }
        if item.kind == .video { t.append((Fmt.clock(item.meta.duration ?? 0), Theme.text2)) }
        else if zoom.mode == .pixels { t.append((s.view == .side ? "100% linked" : "100%", Theme.text)) }
        return t
    }
    private func text(_ t: [(String, Color)]) -> Text {
        t.enumerated().reduce(Text("")) { $0 + Text(($1.offset > 0 ? "  " : "") + $1.element.0).run(Theme.mono, $1.element.1) }
    }
}
extension Item {
    /// Time, shutter, aperture, ISO and focal length, the ones the file has.
    var cameraData: [String] {
        let m = meta; var t = [Fmt.time.string(from: m.date)]
        if let x = Fmt.shutter(m.shutter) { t.append(x.hasPrefix("1/") ? x : x + "s") }
        if let x = m.f { t.append("f/" + String(format: "%g", (x * 10).rounded() / 10)) }
        if let x = m.iso { t.append("ISO \(x)") }
        if let x = m.focal { t.append("\(Fmt.whole(x)) mm") }
        return t
    }
}

/// What the main keys do here. A click does what the key does.
struct Hints: View {
    @EnvironmentObject var s: Store
    let item: Item
    var body: some View {
        HStack(spacing: 4) {
            switch s.view {
            case .side:
                hint("↓", s.downWord) { s.noneOfThese() }
                hint("⏎", s.enterWord) { s.keepOnly() }
                hint("↑", "Keep, stay") { s.keepAndStay() }
                if s.compare != nil { hint("Esc", "Stop comparing") { s.endCompare() } }
                more
            case .one:
                hint("↓", "Drop") { s.noneOfThese() }
                hint("↑", "Keep") { s.decide(.pick) }
                if !s.loneMoment { hint("⏎", s.enterWord) { s.keepOnly() } } // alone, ⏎ does the same as ↑
                more
            case .grid where !s.chosen.isEmpty:
                if s.chosen.count > 1 { hint("C", "Compare \(s.chosen.count) photos") { s.openSide() } }
                else { hint("V", "Choose another") { s.togglePin() } }
                hint("Esc", "Clear") { s.clearChosen() }
            case .grid:
                hint("P", "Keep") { s.decide(.pick) }
                hint("X", "Drop") { s.decide(.reject) }
                hint("⏎", "Open") { s.openCurrentInOne() }
            }
        }.fixedSize().disabled(s.cardRemoved)
    }
    private func hint(_ cap: String, _ word: String, run: @escaping () -> Void) -> some View {
        Button(action: run) {
            HStack(spacing: 6) {
                Key(cap, active: s.flashedKey == cap).accessibilityHidden(true)
                Text(word).type(Theme.small).foregroundStyle(Theme.text2)
            }
        }.buttonStyle(Act.line).accessibilityLabel(word).accessibilityHint(Key.spoken(cap))
    }
    private var more: some View {
        Menu {
            Menu("Stars") {
                Button("Clear stars (0)") { s.rate(0) }
                ForEach(1...5, id: \.self) { n in Button(Fmt.plural(n, "star")) { s.rate(n) } }
            }
            Menu("Album") {
                ForEach(Array(s.albums.enumerated()), id: \.element) { n, a in
                    Button { s.setAlbum(item.album == a ? nil : a) } label: { Text((item.album == a ? "✓ " : "") + a + (n < 9 ? "   ⌥\(n + 1)" : "")) }
                }
                if !s.albums.isEmpty { Divider() }
                Button("New album…") { s.newAlbum() }
            }
            Button("Clear mark (U)") { s.clearMark() }
            if s.compare == nil {
                Button("Drop the rest of the moment (⌫)") { s.dropMoment() }
                Divider()
                Button("Pin and compare with others (V)") { s.togglePin() }
            } else {
                Divider()
                Button("Stop comparing (Esc)") { s.endCompare() }
            }
        } label: { Image(systemName: "ellipsis").font(Theme.Icon.button).foregroundStyle(Theme.text2) }
            .menuStyle(.button).buttonStyle(Act.icon).menuIndicator(.hidden).fixedSize()
            .help("More for this photo").accessibilityLabel("More for this photo")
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

/// On at once, gone in 140 ms.
private final class Flash: ObservableObject {
    @Published var visible = false
    @Published var color = Theme.pick
    func go(_ mark: Mark, hold: Double?, current: @escaping () -> Bool) {
        color = mark == .reject ? Theme.drop : Theme.pick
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
        RoundedRectangle(cornerRadius: Theme.corner).strokeBorder(model.color, lineWidth: 4).opacity(model.visible ? 1 : 0)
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
                    Rectangle().strokeBorder(Theme.text, lineWidth: 1)
                        .frame(width: vx * nw, height: vy * nh)
                        .offset(x: (cx - vx / 2) * nw, y: (cy - vy / 2) * nh)
                }
                .padding(4).background(Theme.raised, in: RoundedRectangle(cornerRadius: Theme.corner))
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
        }.allowsHitTesting(false).accessibilityHidden(true)
    }
}

/// How far the video is, in the row under it. White, because green under a photo means kept.
struct VideoProgress: View {
    @ObservedObject var video: VideoModel
    var body: some View {
        GeometryReader { g in
            Theme.text.frame(width: g.size.width * (video.length > 0 ? min(1, video.time / video.length) : 0))
        }.frame(height: 2).accessibilityHidden(true)
    }
}

/// Where each photo of a page goes: at its own shape, 12 between neighbours, every row centred.
struct Packing {
    static let gap: CGFloat = 12, rowGap: CGFloat = 8, barRow: CGFloat = 12, moreRow: CGFloat = 24
    private(set) var boxes: [CGRect] = []
    /// `shapes` are width to height. `fill` gives every photo its whole cell, for 100%.
    init(_ shapes: [CGFloat], in z: CGSize, fill: Bool, more: Bool) {
        let n = shapes.count
        guard n > 0, z.width > 0, z.height > 0 else { return }
        let height = z.height - (more ? Self.moreRow : 0)
        func cell(_ c: Int) -> CGSize {
            let r = (n + c - 1) / c
            return CGSize(width: max(1, (z.width - CGFloat(c - 1) * Self.gap) / CGFloat(c)),
                          height: max(1, (height - CGFloat(r - 1) * Self.rowGap) / CGFloat(r) - Self.barRow))
        }
        func area(_ c: Int) -> CGFloat { let b = cell(c), k = min(b.width / shapes[0], b.height); return k * k * shapes[0] }
        let cols = (1...n).max { area($0) < area($1) } ?? 1, box = cell(cols)
        let sizes = shapes.map { a -> CGSize in
            if fill { return box }
            let w = min(box.width, box.height * a); return CGSize(width: w, height: w / a)
        }
        let rows = stride(from: 0, to: n, by: cols).map { Array(sizes[$0..<min(n, $0 + cols)]) }
        let tall = rows.map { $0.map(\.height).max() ?? 0 }
        var y = max(0, (height - tall.reduce(0) { $0 + $1 + Self.barRow } - CGFloat(rows.count - 1) * Self.rowGap) / 2)
        for (row, h) in zip(rows, tall) {
            var x = (z.width - row.reduce(0) { $0 + $1.width } - CGFloat(row.count - 1) * Self.gap) / 2
            for size in row {
                boxes.append(CGRect(x: x, y: y + (h - size.height) / 2, width: size.width, height: size.height))
                x += size.width + Self.gap
            }
            y += h + Self.barRow + Self.rowGap
        }
    }
}

struct SideBySide: View {
    @EnvironmentObject var s: Store
    var body: some View { Tiles(zoom: s.zoom) }
}
private struct Tiles: View {
    @EnvironmentObject var s: Store
    @ObservedObject var zoom: ZoomState
    var body: some View {
        let list = Array(s.sidePage), focus = s.currentID, more = s.sideRemaining
        GeometryReader { g in
            let boxes = Packing(list.map { $0.aspect ?? 1.5 }, in: g.size, fill: zoom.mode != .fit, more: more > 0).boxes
            ZStack(alignment: .topLeading) {
                ForEach(Array(zip(list, boxes)), id: \.0.id) { item, box in
                    Tile(item: item, zoom: zoom, on: item.id == focus, alone: list.count == 1)
                        .frame(width: box.width, height: box.height)
                        .position(x: box.midX, y: box.midY)
                        // A tile arrives at once. Only the one X throws out fades, as the rest close up.
                        .transition(.asymmetric(insertion: .identity, removal: .modifier(
                            active: Departing(progress: 1, store: s, item: item, box: box),
                            identity: Departing(progress: 0, store: s, item: item, box: box))))
                }
                if more > 0, let last = boxes.last {
                    KeyButton("+\(more) more", "→", Act(height: 24, pad: 8)) { s.showMoreTiles() }
                        .help("Show the next photo in this moment")
                        .frame(width: last.width, height: 24, alignment: .trailing)
                        .position(x: last.midX, y: last.maxY + Packing.barRow + 12)
                }
            }.frame(width: g.size.width, height: g.size.height)
                .animation(s.compareReflow ? Theme.fade(s.testHold ?? Theme.fast) : nil, value: list.map(\.id))
                .overlay {
                    if s.guideStep == 1 { GuideFocus().padding(-6).allowsHitTesting(false) }
                }
        }.padding(12)
    }
}

/// The tile X throws out keeps its red edge while it fades. It is already off the stage and takes no clicks.
struct Departing: ViewModifier, Animatable {
    var progress: Double
    let store: Store
    let item: Item
    let box: CGRect
    var animatableData: Double { get { progress } set { progress = newValue } }
    func body(content: Content) -> some View {
        content.overlay {
            if progress > 0, item.mark == .reject, store.decidedIDs == [item.id] {
                RoundedRectangle(cornerRadius: Theme.corner).strokeBorder(Theme.drop, lineWidth: 4)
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
    var body: some View {
        Group {
            if item.kind == .video {
                Thumb(item: item, whole: true)
                    .overlay {
                        Image(systemName: "play.fill").font(Theme.Icon.play).foregroundStyle(Theme.text)
                            .frame(width: 44, height: 44).background(Theme.bg.opacity(0.6), in: Circle())
                    }
                    .clipShape(RoundedRectangle(cornerRadius: Theme.corner)).contentShape(Rectangle())
                    .onTapGesture { s.currentID = item.id }
                    .onTapGesture(count: 2) { s.currentID = item.id; s.openCurrentInOne() }
            } else {
                PhotoView(item: item, zoom: zoom, tools: s.tools, clickZooms: alone || on,
                          onClick: { s.currentID = item.id }, onSwipe: { s.goMoment($0) })
            }
        }
        .dropped(item.mark == .reject)
        .speaks(item)
        // The ring jumps to the next frame on the key, even while the tiles are still gliding.
        .overlay { CurrentRing().animation(nil) { $0.opacity(on ? 1 : 0) } }
        // Only decided tiles flash, and only ones that stay: a tile X removes is drawn by Departing.
        .overlay { EdgeGlow(item: item).id(item.id) }
        .overlay(alignment: .bottom) { if item.mark == .pick { PickBar().offset(y: 8) } }
    }
}

struct Grid: View {
    @EnvironmentObject var s: Store
    private static let side: CGFloat = 24, gap: CGFloat = 12
    var body: some View {
        GeometryReader { g in
            let cols = max(1, Int((g.size.width - 2 * Self.side + Self.gap) / (s.gridSize + Self.gap)))
            let captions = s.items.contains { $0.stars > 0 || $0.album != nil || $0.kind == .video }
            ScrollViewReader { p in
                ScrollView {
                    LazyVGrid(columns: Array(repeating: GridItem(.fixed(s.gridSize), spacing: Self.gap), count: cols),
                              alignment: .leading, spacing: 16, pinnedViews: [.sectionHeaders]) {
                        ForEach(s.sections()) { sec in
                            SwiftUI.Section {
                                ForEach(Array(sec.items.enumerated()), id: \.element.id) { n, i in
                                    Cell(item: i, on: i.id == s.currentID, size: s.gridSize, captions: captions)
                                        .background { tray(sec.items, n, cols) }
                                        .id(i.id)
                                }
                            } header: {
                                if !sec.title.isEmpty { header(sec) }
                            }
                        }
                    }.padding(.horizontal, Self.side).padding(.vertical, 16)
                }
                .onAppear { s.gridColumns = cols; DispatchQueue.main.async { p.scrollTo(s.currentID, anchor: .center) } }
                .onChange(of: cols) { _, n in s.gridColumns = n; p.scrollTo(s.currentID) }
                .onChange(of: s.currentID) { _, n in p.scrollTo(n) }
            }
        }
    }
    /// The frames of one moment lie on one plate, which runs on through the gap to the next frame in the row.
    @ViewBuilder private func tray(_ list: [Item], _ n: Int, _ cols: Int) -> some View {
        if list[n].momentCount > 1 {
            let before = n % cols > 0 && list[n - 1].moment == list[n].moment
            let after = n % cols < cols - 1 && n + 1 < list.count && list[n + 1].moment == list[n].moment
            let l = before ? 0 : Theme.cornerControl, r = after ? 0 : Theme.cornerControl
            UnevenRoundedRectangle(topLeadingRadius: l, bottomLeadingRadius: l, bottomTrailingRadius: r, topTrailingRadius: r)
                .fill(Theme.surface)
                // 4 at the ends, not 6, so the plates of two moments side by side do not touch.
                .padding(.leading, before ? -6 : -4).padding(.trailing, after ? -6 : -4).padding(.vertical, -6)
                .accessibilityHidden(true)
        }
    }
    private func header(_ sec: Section) -> some View {
        let undecided = sec.items.filter { $0.mark == .none }.count
        let first = sec.items.first.map { Fmt.time.string(from: $0.meta.date) }
        let last = sec.items.last.map { Fmt.time.string(from: $0.meta.date) }
        let range = s.section == .scene && first != last ? sec.title + " to " + (last ?? "") : sec.title
        return HStack(spacing: 8) {
            Text(range).type(Theme.labelStrong)
            Text("\(sec.items.count)").type(Theme.mono).foregroundStyle(Theme.text2)
            Spacer(minLength: 0)
            if s.section == .scene, undecided > 0 {
                Button("Drop the \(undecided) left") { s.dropAll(sec.items) }.buttonStyle(Act.ghost).padding(.trailing, -12)
            }
        }.frame(maxWidth: .infinity, alignment: .leading).frame(height: 36).bottomLine()
            .background(Theme.bg.padding(.horizontal, -Self.side))
    }
}

struct Cell: View {
    @EnvironmentObject var s: Store
    @ObservedObject var item: Item
    let on: Bool, size: CGFloat, captions: Bool
    var body: some View {
        let box = CGSize(width: size, height: (size * 2 / 3).rounded()), a = item.aspect ?? 1.5
        let w = min(box.width, box.height * a)
        VStack(spacing: 0) {
            Thumb(item: item, whole: true).frame(width: w, height: w / a)
                .clipShape(RoundedRectangle(cornerRadius: Theme.corner))
                .dropped(item.mark == .reject)
                .overlay { if on { CurrentRing() } }
                .overlay { if s.chosen.contains(item.id) { ChosenRing() } }
                .frame(width: box.width, height: box.height)
            PickBar(height: 3).frame(width: w).opacity(item.mark == .pick ? 1 : 0).padding(.top, 4)
            if captions {
                HStack(spacing: 6) {
                    if item.stars > 0 { Text(item.starText).type(Theme.mono).fixedSize() }
                    if let a = item.album { Text(a).type(Theme.small).foregroundStyle(Theme.text2).lineLimit(1) }
                    Spacer(minLength: 0)
                    if item.kind == .video { Text(Fmt.clock(item.meta.duration ?? 0)).type(Theme.mono).foregroundStyle(Theme.text2).fixedSize() }
                }.frame(height: 16).padding(.top, 2)
            }
        }
        .contentShape(Rectangle())
        .speaks(item).accessibilityAddTraits(s.chosen.contains(item.id) ? .isSelected : [])
        .onTapGesture(count: 2) { s.currentID = item.id; s.setView(.one) }
        .simultaneousGesture(TapGesture().onEnded {
            let keys = NSEvent.modifierFlags
            s.gridClick(item, add: keys.contains(.command), range: keys.contains(.shift))
        })
    }
}

struct Strip: View {
    @EnvironmentObject var s: Store
    var body: some View {
        // Its own list, not the one in the store: the cells are made later, and by then that one can be shorter.
        let list = s.visible
        ScrollViewReader { p in
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 2) {
                    ForEach(Array(list.enumerated()), id: \.element.id) { n, i in
                        let on = i.id == s.currentID
                        StripCell(item: i, on: on)
                            .padding(.leading, n > 0 && list[n - 1].moment != i.moment ? 10 : 0)
                            .zIndex(on ? 1 : 0).id(i.id)
                    }
                }.padding(.horizontal, 12)
            }.frame(height: 56)
                .onAppear { DispatchQueue.main.async { p.scrollTo(s.currentID, anchor: .center) } }
                .onChange(of: s.currentID) { _, n in p.scrollTo(n, anchor: .center) }
                .onChange(of: s.filter) { _, _ in DispatchQueue.main.async { p.scrollTo(s.currentID, anchor: .center) } }
        }.background(Theme.surface).topLine()
    }
}
struct StripCell: View {
    @EnvironmentObject var s: Store
    @ObservedObject var item: Item
    let on: Bool
    var body: some View {
        Thumb(item: item).frame(width: 40 * min(1.8, max(0.6, item.aspect ?? 1.5)), height: 40)
            .clipShape(RoundedRectangle(cornerRadius: Theme.corner))
            .dropped(item.mark == .reject)
            .overlay { if on { CurrentRing() } }
            // 4 under, not 3, so the ring round a kept photo does not cut into its bar.
            .overlay(alignment: .bottom) { if item.mark == .pick { PickBar(height: 3).offset(y: 7) } }
            .contentShape(Rectangle()).speaks(item).onTapGesture { s.currentID = item.id }
    }
}

/// Takes the strip's place while a video plays in One.
struct Scrubber: View {
    @ObservedObject var v: VideoModel
    var body: some View {
        HStack(spacing: 12) {
            IconButton(v.playing ? "pause.fill" : "play.fill", v.playing ? "Pause" : "Play") { v.toggle() }
            Text(Fmt.clock(v.time)).type(Theme.mono)
            GeometryReader { g in
                let k = v.length > 0 ? min(1, v.time / v.length) : 0
                ZStack(alignment: .leading) {
                    Capsule().fill(Theme.lineStrong).frame(height: 3)
                    Capsule().fill(Theme.text).frame(width: g.size.width * k, height: 3)
                }.frame(maxHeight: .infinity).contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance: 0).onChanged { e in v.seek(min(max(0, e.location.x / g.size.width), 0.999) * v.length) })
            }.accessibilityElement().accessibilityLabel("Position").accessibilityValue("\(Fmt.clock(v.time)) of \(Fmt.clock(v.length))")
            Text(Fmt.clock(v.length)).type(Theme.mono)
            IconButton(v.muted ? "speaker.slash.fill" : "speaker.wave.2.fill", v.muted ? "Unmute" : "Mute") { v.muted.toggle() }
        }.frame(maxWidth: 620).frame(height: 32).padding(.horizontal, 12)
            .frame(maxWidth: .infinity).frame(height: 56).background(Theme.surface).topLine()
    }
}

// MARK: bars

struct TopBar: View {
    @EnvironmentObject var s: Store
    var body: some View {
        GeometryReader { g in
            HStack(spacing: 8) {
                AtMost(g.size.width < 1300 ? 120 : 180) {
                    Button { s.closeSession() } label: {
                        HStack(spacing: 6) { Image(systemName: "chevron.left").font(Theme.Icon.cap); Text(s.sourceName).truncationMode(.middle) }
                    }.buttonStyle(Act(kind: .ghost, pad: 8)).help("Back to all folders").accessibilityLabel("Back to all folders").accessibilityValue(s.sourceName)
                }.padding(.trailing, 8)
                Segmented(options: Filter.allCases.map { f in
                    let n = s.counts[f] ?? 0
                    return .init(value: f, word: f.label, count: n, spoken: "Show \(f.label.lowercased()), \(n)")
                }, chosen: s.filter) { s.filter = $0 }
                if s.hasDetailFilters {
                    Button { s.clearFilters() } label: {
                        HStack(spacing: 6) { Text(s.detailText); Image(systemName: "xmark").font(Theme.Icon.chevron) }
                    }.buttonStyle(Act(height: 24, pad: 8)).help("Clear filters (⌃0)").accessibilityLabel("Clear filters").accessibilityValue(s.detailText)
                }
                Spacer(minLength: 8)
                Segmented(options: [.init(value: ViewMode.one, word: "One", tip: "One photo (E)", spoken: "One photo"),
                                    .init(value: .side, word: "Moment", tip: "The moment (C)", spoken: "The moment"),
                                    .init(value: .grid, word: "All", tip: "All photos (G)", spoken: "All photos")],
                          chosen: s.view) { if $0 == .side, s.compare == nil { s.openSide() } else { s.setView($0) } }
                Spacer(minLength: 8)
                HStack(spacing: 0) {
                    SortMenu()
                    ToolsMenu(t: s.tools)
                    InfoButton(t: s.tools)
                    IconButton("questionmark", "All keys", tip: "All keys (?)", style: Act(kind: .ghost, pad: 0)) { s.showHelp = true }
                }.layoutPriority(1)
            }.padding(.leading, s.fullScreen ? 12 : 80).padding(.trailing, 12).frame(height: 44)
        }.frame(height: 44).background(Theme.surface).bottomLine()
    }
}
private struct InfoButton: View {
    @ObservedObject var t: Tools
    var body: some View {
        Button("Info") { t.info.toggle() }.buttonStyle(Act(kind: .ghost, on: t.info)).fixedSize().help("Photo information (I)")
            .accessibilityLabel("Photo information").accessibilityAddTraits(t.info ? .isSelected : [])
    }
}

struct SortMenu: View {
    @EnvironmentObject var s: Store
    var body: some View {
        Menu {
            Picker("Sort by", selection: $s.sort) { ForEach(SortBy.allCases, id: \.self) { Text($0.label).tag($0) } }.pickerStyle(.inline)
            Picker("Sections in All", selection: $s.section) { ForEach(SectionBy.allCases, id: \.self) { Text($0.label).tag($0) } }.pickerStyle(.menu)
            Divider()
            Picker("Show", selection: $s.typeFilter) { Text("Photos and videos").tag(TypeFilter.all); Text("Only photos").tag(TypeFilter.photo); Text("Only videos").tag(TypeFilter.video) }.pickerStyle(.menu)
            Picker("Stars", selection: $s.minStars) { Text("Any").tag(0); ForEach(1...5, id: \.self) { Text($0 == 5 ? "★★★★★" : String(repeating: "★", count: $0) + " and up").tag($0) } }.pickerStyle(.menu)
            if !s.albums.isEmpty { Picker("Album", selection: $s.albumFilter) { Text("Any").tag(String?.none); ForEach(s.albums, id: \.self) { Text($0).tag(String?.some($0)) } }.pickerStyle(.menu) }
            if s.isFiltered {
                Divider()
                Button("Clear filters") { s.clearFilters() }
            }
        } label: { MenuLabel(text: "Filter") }
            .menuStyle(.button).buttonStyle(Act.ghost).menuIndicator(.hidden).fixedSize().help("Sort and filter")
    }
}

/// How many are kept and where they go. Opens the same choices as setup.
struct PicksButton: View {
    @EnvironmentObject var s: Store
    var body: some View {
        let kept = s.counts[.picked] ?? 0
        Button { s.showSend.toggle() } label: {
            HStack(spacing: 8) {
                if s.problems > 0 {
                    HStack(spacing: 4) { WarnIcon(); Text("\(s.problems) \(s.problemWords.what)").type(Theme.label).foregroundStyle(Theme.warn) }.fixedSize()
                }
                (Text("\(kept)").run(Theme.mono, Theme.pick) + Text(" kept").run(Theme.small, Theme.pick)).fixedSize()
                AtMost(260) { Text(s.destinationLabel).type(Theme.small).foregroundStyle(Theme.text2).truncationMode(.middle) }
            }
        }.buttonStyle(Act(kind: .ghost, height: 24, pad: 8)).padding(.trailing, s.barsOn ? -8 : 0)
            .help("Picks folder \(s.destinationPath)")
            .accessibilityLabel("Picks folder")
            .accessibilityValue("\(kept) kept, \(s.pastTense) to \(s.destinationName)" + (s.problems > 0 ? ", \(s.problems) \(s.problemWords.what)" : ""))
            .overlay {
                if s.guideStep == 3 {
                    RoundedRectangle(cornerRadius: Theme.cornerControl).strokeBorder(Theme.focus, lineWidth: 2)
                        .padding(.trailing, s.barsOn ? -8 : 0).allowsHitTesting(false)
                }
            }
            .popover(isPresented: $s.showSend, arrowEdge: .top) {
                PicksPopover()
            }
    }
}
struct PicksPopover: View {
    @EnvironmentObject var s: Store
    var body: some View {
        // With every row showing it can be taller than a small screen leaves. Then it scrolls.
        ViewThatFits(in: .vertical) { rows; ScrollView { rows } }.frame(maxHeight: 530).fixedSize(horizontal: false, vertical: true)
            .frame(width: 440).background(Theme.surface).foregroundStyle(Theme.text)
    }
    private var rows: some View {
        VStack(alignment: .leading, spacing: 16) {
            // With a banner up the problem is already on screen, action and all.
            if s.problems > 0, let problem = s.problem, s.bannerProblem == nil {
                HStack(spacing: 8) {
                    WarnIcon()
                    Text("\(s.problems) \(s.problemWords.what)").type(Theme.label).foregroundStyle(Theme.warn)
                    Spacer(minLength: 0)
                    Button(problem.action) { s.resolve(problem) }.buttonStyle(Act.panelPlain)
                }
            }
            SendOptions()
            Theme.line.frame(height: 1)
            HStack(spacing: 0) {
                Button("Show in Finder") { s.revealDest() }.buttonStyle(Act.panelGhost)
                if let l = Store.lightroom { Button("Lightroom") { s.openPicks(in: l) }.buttonStyle(Act.panelGhost) }
                if let p = Store.photoshop { Button("This photo in Photoshop") { s.openCurrent(in: p) }.buttonStyle(Act.panelGhost) }
            }.fixedSize().padding(.leading, -12)
            if s.canTrash {
                Button(s.trashWord) { s.trashRejects() }.keyboardShortcut("t", modifiers: []).buttonStyle(Act.panelGhost).fixedSize().padding(.leading, -12)
                    .help("Asks once. RAW, JPEG and sidecar files go together. ⌘Z brings them back.")
            }
            Theme.line.frame(height: 1)
            HStack(spacing: 4) {
                Button("Put everything back") { s.showSend = false; s.putBack() }.buttonStyle(Act.danger).fixedSize()
                Text("Every file goes back and every mark is cleared. ⌘Z undoes it.").type(Theme.small).foregroundStyle(Theme.text2)
                    .fixedSize(horizontal: false, vertical: true)
            }.padding(.leading, -12)
        }.padding(16).frame(width: 440)
    }
}

// MARK: ends and help

struct Nothing: View {
    @EnvironmentObject var s: Store
    var body: some View {
        VStack(spacing: 12) {
            Text("No photos match these filters.").type(Theme.title)
            Text(s.filterText).type(Theme.small).foregroundStyle(Theme.text2)
            KeyButton("Clear filters", "⌃0", .panelPlain) { s.clearFilters() }
        }
    }
}
