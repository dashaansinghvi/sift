import SwiftUI

/// Where sending the picks stands, for the finish panel: its title, its block and its main button all read this one answer.
enum SendState: Equatable {
    case nothing, running(sent: Int, of: Int), busy(String), problem, sent, waiting(String, String)
}
extension Store {
    var sendState: SendState {
        let kept = counts[.picked] ?? 0
        if trashRunning { return .busy(trashWords) }
        if pending > 0 {
            let list = busy; if list.contains(where: { $0.mark == .pick }) { return .running(sent: deliveredCount, of: kept) }
            let w = words(list)
            return .busy(list.isEmpty ? "Finishing" : w.verb == "moved" ? "Moving \(w.who)" : w.verb == "put back" ? "Taking back \(w.who)" : "Finishing \(w.who)")
        }
        if problems > 0 { return .problem }
        let rest = waiting; if !rest.isEmpty { let w = words(rest); return .waiting(w.who, w.verb ?? "finished") }
        return kept == 0 ? .nothing : .sent
    }
    var finishTitle: String { finishTitle(sendState) }
    /// "All done." only when nothing is left, under way, waiting or wrong.
    func finishTitle(_ state: SendState) -> String {
        switch state {
        case .problem: return "\(problemWords.who) \(problemWords.what)."
        case let .running(sent, all): return "\(mode == .copy ? "Copying" : "Moving") \(sent) of \(all)."
        case let .busy(words): return words + "."
        case let .waiting(who, verb): return "\(who) not \(verb) yet."
        case .sent, .nothing: return items.allSatisfy { $0.mark != .none } ? "All done." : "End of the list."
        }
    }
    var finishSummary: String {
        "\(counts[.picked] ?? 0) kept · \(counts[.rejected] ?? 0) dropped · \(counts[.left] ?? 0) left"
            + (sessionMinutes > 0 ? " · \(sessionMinutes) min" : "")
    }
}

struct Done: View {
    @EnvironmentObject var s: Store
    var body: some View {
        let kept = s.counts[.picked] ?? 0, state = s.sendState, title = s.finishTitle(state)
        ZStack {
            Theme.veil.ignoresSafeArea()
            VStack(alignment: .leading, spacing: 24) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        if state == .problem { WarnIcon() }
                        Text(title).type(Theme.title)
                        Spacer(minLength: 0)
                        KeyButton("Back", "Esc") { s.finished = false }.padding(.trailing, -12)
                    }
                    Text(s.finishSummary).type(Theme.mono).foregroundStyle(Theme.text2)
                }
                switch state {
                case .nothing: EmptyView()
                case .busy: if kept > 0, s.deliveredCount == kept { transfer(kept, .sent) }      // the picks are done, only other photos are on their way
                default: transfer(kept, state)
                }
                KeyButton(primary, "⏎", state == .problem ? .panelPlain : .main) { s.finishMain() }
                if kept > 0 {
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 0) { look; send }
                        VStack(alignment: .leading, spacing: 4) { look; HStack(spacing: 0) { send } }
                    }.padding(.horizontal, -8)
                }
                if s.canTrash { KeyButton(s.trashWord, "T", tight) { s.trashRejects() }.padding(.horizontal, -8) }
            }.panel(width: 480)
        }
    }
    private let tight = Act(kind: .ghost, height: 32, pad: 8)
    private var look: some View { KeyButton("Look at my picks", "P", tight) { s.lookAtPicks() } }
    @ViewBuilder private var send: some View {
        if let l = Store.lightroom { KeyButton("Lightroom", "L", tight) { s.openPicks(in: l) } }
        KeyButton("AirDrop", "A", tight) { s.airDrop() }
        if s.finishAction != .show { KeyButton("Finder", "F", tight) { s.revealDest() } }
    }
    private var primary: String {
        switch s.finishAction {
        case .left(let n): return "Go through the \(n) left"
        case .show: return "Show picks in Finder"
        case .done: return "Done"
        }
    }
    private func transfer(_ kept: Int, _ state: SendState) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            switch state {
            case let .running(sent, all):
                let verb = s.mode == .copy ? "Copying" : "Moving"
                Text("\(verb) \(sent) of \(all) to \(s.destinationName)").type(Theme.label).lineLimit(1).truncationMode(.middle)
                TransferBar(fraction: Double(sent) / Double(all), word: verb, value: "\(sent) of \(all)")
                if let name = s.transferName { Text(name).type(Theme.mono).foregroundStyle(Theme.text2).lineLimit(1).truncationMode(.middle) }
            case .problem:
                if let problem = s.problem {
                    Text(problem.text(destination: s.dest, count: s.problems)).type(Theme.body).fixedSize(horizontal: false, vertical: true)
                    if problem == .unwritable { Button(problem.action) { s.resolve(problem) }.buttonStyle(Act.main) }
                    else { KeyButton("Try again", "⌘R", .main) { s.resync(again: true) } }
                }
            case .sent:
                Button { s.revealDest() } label: {
                    (Text(Fmt.plural(kept, "pick")).run(Theme.mono, Theme.pick) + Text(" in ").run(Theme.mono, Theme.text2)
                     + Text(s.destinationPath).run(Theme.mono, Theme.text)).lineLimit(1).truncationMode(.middle)
                }.buttonStyle(Act(kind: .ghost, height: 24, pad: 8)).padding(.horizontal, -8).help("Show picks in Finder")
                Text(s.mode == .copy ? "Copies sent. Originals stayed in place." : "Originals moved to the picks folder.")
                    .type(Theme.small).foregroundStyle(Theme.text2)
            case let .waiting(who, verb):
                Text("\(who) waiting to be \(verb)").type(Theme.label)
                KeyButton(verb == "copied" || verb == "moved" ? "Send again" : "Try again", "⌘R", .panelPlain) { s.resync(again: true) }
            case .nothing, .busy: EmptyView()
            }
        }.padding(12).frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.raised, in: RoundedRectangle(cornerRadius: Theme.cornerControl))
    }
}

/// The guide has its own row, in the strip's place, so it never covers the photos it talks about.
struct FirstRunGuide: View {
    @EnvironmentObject var s: Store
    let step: Int
    var body: some View {
        HStack(alignment: .center, spacing: 24) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text(title).type(Theme.title)
                    Text("\(step)/3").type(Theme.mono).foregroundStyle(Theme.text2).accessibilityLabel("Step \(step) of 3")
                }
                switch step {
                case 1:
                    Text("Photos taken within 2 seconds of each other are shown together. Choose the best one, or none.")
                        .type(Theme.body).foregroundStyle(Theme.text2)
                case 2:
                    HStack(spacing: 24) { key("↓", s.downWord); key("⏎", s.enterWord) }
                    Text(keys: "↑ keeps one and stays. ← → move. ⌘Z undoes.").type(Theme.small).foregroundStyle(Theme.text2)
                default:
                    (Text("Picks are \(s.pastTense) to ").run(Theme.body, Theme.text2) + Text(s.destinationPath).run(Theme.mono, Theme.text)
                     + Text(". " + (s.copyOnly ? "Nothing \(s.onCameraCard ? "on the card" : "in this folder") is moved or deleted."
                                    : s.mode == .copy ? "Your originals stay where they are." : "⌘Z or ‘Put everything back’ brings your originals back.")).run(Theme.body, Theme.text2))
                        .lineSpacing(2)
                }
            }.frame(maxWidth: 600, alignment: .leading)
            Spacer(minLength: 0)
            HStack(spacing: 8) {
                switch step {
                case 1:
                    KeyButton("Skip", "Esc") { s.endGuide() }
                    KeyButton("Next", "→", .main) { s.advanceGuide() }
                case 2:
                    Text(keys: "Press ↓ or ⏎ now.").type(Theme.body)
                    KeyButton("Skip", "Esc") { s.endGuide() }
                default:
                    Button("Show folder") { s.revealDest(createIfMissing: true) }.buttonStyle(Act.panelPlain)
                    KeyButton("Start", "→", .main) { s.advanceGuide() }
                }
            }.fixedSize()
        }.padding(.horizontal, 24).frame(height: 112).background(Theme.surface).topLine()
    }
    private var title: String { step == 1 ? "This is a moment." : step == 2 ? "Two keys do the work." : "Your picks go here." }
    private func key(_ k: String, _ word: String) -> some View {
        HStack(spacing: 8) { Key(k, large: true); Text(word).type(Theme.label) }.fixedSize()
    }
}

struct GuideFocus: View {
    @StateObject private var pulse = Pulse()
    private final class Pulse: ObservableObject { @Published var opacity = 1.0 }
    var body: some View {
        RoundedRectangle(cornerRadius: Theme.cornerControl).strokeBorder(Theme.focus, lineWidth: 2).opacity(pulse.opacity)
            .onAppear {
                withAnimation(.easeOut(duration: Theme.calm ? 0 : 0.3)) { pulse.opacity = 0.35 }
            }
    }
}

struct Help: View {
    @EnvironmentObject var s: Store
    typealias Line = (keys: [String], word: String)
    static let decide: [Line] = [
        (["P", "X", "U"], "Keep, drop, clear"),
        (["1", "-", "5", "0"], "Stars, clear stars"),
        (["⇧1", "-", "⇧5"], "Rate and go on"),
        (["⌥1", "-", "⌥9"], "Album"),
        (["⌫"], "Drop the rest of the moment"),
        (["⇧⌘Z"], "Redo")
    ]
    static let look: [Line] = [
        (["Space", "Z"], "Fit or 100%"),
        (["E", "C", "G"], "One, Moment, All"),
        (["⇧←", "⇧→"], "Previous, next moment"),
        (["F"], "Full screen"),
        (["Tab", "B"], "Show or hide bars"),
        (["I"], "Photo information"),
        (["−", "="], "Thumbnail size in All")
    ]
    static let check: [Line] = [
        (["O", "⇧O"], "Grid, turn spiral"),
        (["V"], "Pin, compare with others"),
        (["⌘ click", "C"], "In All: choose, compare"),
        (["R"], "Crop preview"),
        (["W", "S"], "Exposure, focus"),
        (["J", "K", "L"], "Video back, play, forward"),
        ([",", ".", "M"], "Step a frame, mute")
    ]
    static let filter: [Line] = [
        (["⌃A", "⌃U"], "All, Left"),
        (["⌃P", "⌃X"], "Kept, Dropped"),
        (["⌃1", "-", "⌃5"], "Stars and up"),
        (["⌃V"], "Photos, videos, both"),
        (["⌃0"], "Clear filters"),
        (["⌘O"], "Open a folder"),
        (["Esc"], "Back out, close, cancel"),
        (["?", "/"], "This list")
    ]
    var body: some View {
        GeometryReader { g in
            ZStack {
                Theme.veil.ignoresSafeArea().onTapGesture { s.showHelp = false }
                ViewThatFits(in: .vertical) {
                    content
                    ScrollView { content }
                }.frame(width: 920)
                    .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.cornerPanel))
                    .clipShape(RoundedRectangle(cornerRadius: Theme.cornerPanel))
                    .overlay(RoundedRectangle(cornerRadius: Theme.cornerPanel).strokeBorder(Theme.line).allowsHitTesting(false))
                    .frame(maxHeight: max(0, g.size.height - 48))
            }.frame(width: g.size.width, height: g.size.height)
        }
    }
    private var content: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("Keys.").type(Theme.title)
                Spacer(minLength: 0)
                KeyButton("Close", "Esc") { s.showHelp = false }.padding(.trailing, -12)
            }
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top, spacing: 32) {
                    big("↓", "None of these", "Drops the whole moment.")
                    big("⏎", "Only this one", "Keeps this one, drops the rest.")
                }
                HStack(spacing: 16) {
                    row((["↑"], "Keep, stay")); row((["←", "→"], "Move")); row((["⌘Z"], "Undo, as far back as you like"))
                }
                quiet("In One, ↑ keeps and ↓ drops. In All, arrows move and ⏎ or Space opens the photo.")
            }
            Theme.line.frame(height: 1)
            HStack(alignment: .top, spacing: 0) {
                group("Decide", Self.decide); Spacer(minLength: 24); group("Look", Self.look); Spacer(minLength: 24)
                group("Check", Self.check); Spacer(minLength: 24); group("Filter and more", Self.filter)
            }
            VStack(alignment: .leading, spacing: 4) {
                quiet("Welcome: ↑ ↓ choose, ⏎ opens, ⌫ removes from the list.")
                quiet("Finish: ⏎ goes on, P picks, L Lightroom, A AirDrop, F Finder, T dropped photos to the Trash, Esc back.")
            }
            HStack(spacing: 12) {
                Toggle(isOn: Binding(get: { !s.showKeyHints }, set: { s.showKeyHints = !$0 })) { Text("Hide key hints").type(Theme.label) }
                    .toggleStyle(.checkbox)
                Spacer(minLength: 0)
                Button("Show the guide again") { s.showGuide() }.buttonStyle(Act.panelGhost).disabled(s.stage != .cull).padding(.trailing, -12)
            }
        }.padding(32)
    }
    private func quiet(_ t: String) -> some View { Text(keys: t).type(Theme.small).foregroundStyle(Theme.text2) }
    private func big(_ key: String, _ word: String, _ what: String) -> some View {
        HStack(spacing: 12) {
            Key(key, large: true)
            VStack(alignment: .leading, spacing: 0) { Text(word).type(Theme.label); quiet(what) }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
    private func group(_ title: String, _ list: [Line]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).type(Theme.labelStrong).padding(.bottom, 2)
            ForEach(list, id: \.word) { row($0) }
        }.fixedSize()
    }
    private func row(_ l: Line) -> some View {
        HStack(spacing: 8) { caps(l.keys); Text(l.word).type(Theme.small).fixedSize() }
    }
    private func caps(_ keys: [String]) -> some View {
        HStack(spacing: 4) {
            ForEach(Array(keys.enumerated()), id: \.offset) { _, k in
                if k == "-" { Text("to").type(Theme.small).foregroundStyle(Theme.text2) } else { Key(k) }
            }
        }.fixedSize()
    }
}
