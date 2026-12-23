import SwiftUI

struct Done: View {
    @EnvironmentObject var s: Store
    var body: some View {
        let left = s.counts[.left] ?? 0
        let kept = s.counts[.picked] ?? 0
        ZStack {
            Theme.scrim.ignoresSafeArea()
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(left == 0 ? "All done" : "End of the list").font(Theme.display)
                    Text("\(kept) kept of \(s.items.count) · \(s.counts[.rejected] ?? 0) rejected · \(left) not decided · \(s.sessionMinutes) min")
                        .font(Theme.body).foregroundStyle(Theme.textSecondary)
                }
                transfer(kept: kept)
                Button { s.finishMain() } label: { ActionLabel(text: primary, key: "⏎") }
                    .buttonStyle(Quiet(on: true, big: true))
                if kept > 0 {
                    HStack(spacing: 8) {
                        action("Look at my picks", "P") { s.lookAtPicks() }
                        if let l = Store.lightroom { action("Lightroom", "L") { s.openPicks(in: l) } }
                        action("AirDrop", "A") { s.airDrop() }
                        if s.finishAction != .show { action("Finder", "F") { s.revealDest() } }
                    }
                }
                action("Back to the photos", "Esc") { s.finished = false }
            }.padding(24).frame(width: 520, alignment: .leading)
                .background(Theme.surface, in: RoundedRectangle(cornerRadius: 14))
        }
    }
    private var primary: String {
        switch s.finishAction {
        case .left(let n): return "Go through the \(n) left"
        case .show: return "Show picks in Finder"
        case .done: return "Done"
        }
    }
    @ViewBuilder func transfer(kept: Int) -> some View {
        if kept > 0 {
            let sent = s.deliveredCount
            VStack(alignment: .leading, spacing: 8) {
                if s.pending > 0, sent < kept {
                    Text("\(s.mode == .copy ? "Copying" : "Moving") \(sent) of \(kept) to \(s.dest.lastPathComponent)").font(Theme.bodyStrong)
                    TransferBar(fraction: Double(sent) / Double(kept), tint: Theme.pick)
                    if let name = s.transferName { Text(name).font(Theme.meta).foregroundStyle(Theme.textSecondary) }
                } else if let problem = s.problem, s.problems > 0 {
                    Text("⚠ \(s.problems) not \(s.pastTense)").foregroundStyle(Theme.warn).font(Theme.bodyStrong)
                    Text(problem.text(destination: s.dest, count: s.problems)).font(Theme.body)
                    if problem == .unwritable {
                        Button(problem.action) { s.resolve(problem) }.buttonStyle(Quiet())
                    } else { action("Try again", "⌘R") { s.resync(again: true) } }
                } else if sent == kept {
                    Button { s.revealDest() } label: {
                        Text("✓ \(Fmt.plural(kept, "pick")) in \(s.destinationPath)").lineLimit(1).truncationMode(.middle)
                            .foregroundStyle(Theme.pick).font(Theme.bodyStrong)
                    }.buttonStyle(.plain).help("Show picks in Finder")
                    Text(s.mode == .copy ? "Copies sent. Originals stayed in place." : "Originals moved to the picks folder.")
                        .font(Theme.meta).foregroundStyle(Theme.textSecondary)
                } else {
                    Text("\(Fmt.plural(kept - sent, "pick")) waiting to be \(s.pastTense)").font(Theme.bodyStrong)
                    action("Send again", "⌘R") { s.resync(again: true) }
                }
            }.padding(12).frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.surfaceRaised, in: RoundedRectangle(cornerRadius: 10))
        }
    }
    func action(_ text: String, _ key: String, _ run: @escaping () -> Void) -> some View {
        Button(action: run) { ActionLabel(text: text, key: key) }.buttonStyle(Quiet())
    }
}

struct FirstRunGuide: View {
    @EnvironmentObject var s: Store
    let step: Int
    var body: some View {
        ZStack(alignment: .bottom) {
            Color.clear.contentShape(Rectangle()).ignoresSafeArea().onTapGesture {}
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("\(step) of 3").font(Theme.meta).foregroundStyle(Theme.textSecondary)
                    Spacer()
                    Button { s.endGuide() } label: { ActionLabel(text: "Skip guide", key: "Esc") }.buttonStyle(Quiet())
                }
                switch step {
                case 1:
                    Text("This is a moment.").font(Theme.title)
                    Text("Photos taken within 2 seconds of each other are shown together. Choose the best one, or none.")
                    Button { s.advanceGuide() } label: { ActionLabel(text: "Next", key: "→") }.buttonStyle(Quiet(on: true))
                case 2:
                    Text("Five keys do almost everything.").font(Theme.title)
                    guideKey("↓", s.downWord)
                    guideKey("⏎", s.enterWord)
                    guideKey("↑", "Keep, stay")
                    guideKey("← →", "Next photo")
                    guideKey("⌘Z", "Undo")
                    Text("Try it: press ↓ or ⏎ now.").font(Theme.bodyStrong)
                default:
                    Text("Your picks go here.").font(Theme.title)
                    Text("Picks are \(s.pastTense) to \(s.destinationPath). " +
                         (s.copyOnly ? "Nothing on the card is moved or deleted."
                          : s.mode == .copy ? "Your originals stay where they are." : "⌘Z or ‘Put everything back’ brings your originals back."))
                    HStack(spacing: 8) {
                        Button("Show folder") { s.revealDest(createIfMissing: true) }.buttonStyle(Quiet())
                        Button { s.advanceGuide() } label: { ActionLabel(text: "Start", key: "→") }.buttonStyle(Quiet(on: true))
                    }
                }
            }.font(Theme.body).padding(16).frame(width: 380, alignment: .leading)
                .background(Theme.surface, in: RoundedRectangle(cornerRadius: 14))
                .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Theme.hairline))
                .padding(.bottom, s.barsOn ? 152 : 44)
        }
    }
    func guideKey(_ key: String, _ text: String) -> some View {
        HStack(spacing: 8) { Key(key, large: true).frame(width: 44); Text(text) }
    }
}

struct GuideFocus: View {
    @StateObject private var pulse = Pulse()
    private final class Pulse: ObservableObject { @Published var opacity = 1.0 }
    var body: some View {
        RoundedRectangle(cornerRadius: 4).strokeBorder(Theme.focus, lineWidth: 2).opacity(pulse.opacity)
            .onAppear {
                let duration = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0.0 : 0.3
                withAnimation(.easeOut(duration: duration)) { pulse.opacity = 0.35 }
            }
    }
}

struct Help: View {
    @EnvironmentObject var s: Store
    private let main = [
        ("↓", "None of these. Next moment."),
        ("⏎", "Only this one. Drop the rest, next moment."),
        ("↑", "Keep this one and stay in the moment."),
        ("← →", "Move between frames."),
        ("⌘Z", "Undo, as far back as you like.")
    ]
    private let decide = [
        ("P X U", "Pick, reject, clear mark"),
        ("1–5, 0", "Set or clear stars"),
        ("⇧1–5", "Rate and advance"),
        ("⌥1–9", "Choose an album"),
        ("⌫ ⌦", "Drop the rest of the moment"),
        ("⇧⌘Z", "Redo the last undone decision")
    ]
    private let look = [
        ("Space, Z", "Fit or 100% for photos"),
        ("E C G", "One, Moment, All"),
        ("⇧← ⇧→", "Previous or next moment"),
        ("F", "Full screen"),
        ("Tab B", "Show or hide bars"),
        ("I", "Photo information"),
        ("− =, ⌘− ⌘=", "Resize thumbnails in All")
    ]
    private let check = [
        ("O ⇧O", "Grid, turn spiral"),
        ("R", "Crop preview"),
        ("W S", "Exposure marks, focus marks"),
        ("J K L, Space", "Video back, play or pause, forward"),
        (", . M", "Step video frames, mute")
    ]
    private let filter = [
        ("⌃A ⌃U ⌃P ⌃X", "All, Left, Picked, Rejected"),
        ("⌃1–5, ⌃0", "Minimum stars, clear filters"),
        ("⌃V", "Cycle photos and videos")
    ]
    var body: some View {
        ZStack {
            Theme.scrim.ignoresSafeArea().onTapGesture { s.showHelp = false }
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("The five keys").font(Theme.title)
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(main, id: \.0) { row($0, large: true) }
                    }
                    Text("In One, ↑ picks and ↓ rejects. In All, arrows move and Return or Space opens one photo.")
                        .font(Theme.meta).foregroundStyle(Theme.textSecondary)
                    Rectangle().fill(Theme.hairline).frame(height: 1)
                    HStack(alignment: .top, spacing: 12) {
                        group("Decide", decide)
                        group("Look", look)
                        VStack(alignment: .leading, spacing: 12) { group("Check", check); group("Filter", filter) }
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text("⌘O opens a folder. ? or / opens all keys. Esc backs out of zoom or All, closes overlays, or cancels a scan.")
                        Text("Welcome: ↑ ↓ ⏎ ⌫. Finish: ⏎ continues, P shows picks, L opens Lightroom, A opens AirDrop, F opens Finder, Esc goes back.")
                        Text("Press ? or Esc to close.")
                    }.font(Theme.meta).foregroundStyle(Theme.textSecondary)
                    HStack(spacing: 12) {
                        Toggle("Hide key hints", isOn: Binding(get: { !s.showKeyHints }, set: { s.showKeyHints = !$0 }))
                            .toggleStyle(.checkbox)
                        Spacer()
                        Button("Show the guide again") { s.showGuide() }.buttonStyle(Quiet()).disabled(s.stage != .cull)
                    }
                }.padding(24)
            }.frame(width: 760).frame(maxHeight: 660).padding(.vertical, 16).background(Theme.surface, in: RoundedRectangle(cornerRadius: 14))
        }
    }
    func group(_ title: String, _ list: [(String, String)]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(Theme.bodyStrong)
            ForEach(list, id: \.0) { row($0) }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
    func row(_ r: (String, String), large: Bool = false) -> some View {
        HStack(spacing: 4) {
            Key(r.0, large: large)
            Text(r.1).font(large ? Theme.bodyStrong : Theme.meta).fixedSize(horizontal: false, vertical: true)
        }
    }
}
