import SwiftUI

// The app's small parts: key caps, the four buttons, the switch, bars, panels and messages.

// MARK: key caps

private struct OnPick: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues {
    /// True inside the green main button, so its key cap is drawn to suit.
    var onPick: Bool { get { self[OnPick.self] } set { self[OnPick.self] = newValue } }
}

struct Key: View {
    let t: String
    var active = false
    var large = false
    @Environment(\.onPick) private var onPick
    init(_ t: String, active: Bool = false, large: Bool = false) {
        self.t = t; self.active = active; self.large = large
    }
    static let symbols = ["↓": "arrow.down", "↑": "arrow.up", "←": "arrow.left", "→": "arrow.right", "⏎": "return"]
    var body: some View {
        let side: CGFloat = large ? 32 : 20
        Group {
            if let name = Self.symbols[t] { Image(systemName: name).font(large ? Theme.Icon.capLarge : Theme.Icon.cap) }
            else { Text(t).type(large ? Theme.monoLarge : Theme.mono) }
        }
        .foregroundStyle(active || onPick ? Theme.onPick : Theme.text)
        .padding(.horizontal, 5).frame(minWidth: side).frame(height: side)
        .background(active ? Theme.pick : onPick ? Theme.capOnPick : Theme.raised, in: RoundedRectangle(cornerRadius: Theme.corner))
        .overlay { if !active, !onPick { RoundedRectangle(cornerRadius: Theme.corner).strokeBorder(Theme.lineStrong) } }
        .fixedSize()
    }
    /// How VoiceOver says a key.
    static func spoken(_ t: String) -> String {
        let words = ["↓": "Down arrow", "↑": "Up arrow", "←": "Left arrow", "→": "Right arrow", "⏎": "Return", "Esc": "Escape"]
        return words[t] ?? t.replacingOccurrences(of: "⌘", with: "Command ").replacingOccurrences(of: "⌃", with: "Control ")
    }
}

// MARK: buttons

/// Four kinds: the green main one, a plain one, a ghost, and a ghost in red.
struct Act: ButtonStyle {
    enum Kind { case main, plain, ghost, danger }
    var kind = Kind.plain
    var height: CGFloat = 28
    var pad: CGFloat = 12
    var on = false
    var tint: Color?
    static let main = Act(kind: .main, height: 36, pad: 16)
    static let plain = Act(), ghost = Act(kind: .ghost)
    static let panelPlain = Act(height: 32), panelGhost = Act(kind: .ghost, height: 32)
    static let danger = Act(kind: .danger, height: 32)
    static let line = Act(kind: .ghost, height: 24, pad: 4)         // on the status line
    static let icon = Act(kind: .ghost, height: 24, pad: 0)
    func makeBody(configuration c: Configuration) -> some View { Look(style: self, c: c) }

    private struct Look: View {
        let style: Act
        let c: Configuration
        @State private var over = false
        @Environment(\.isEnabled) private var enabled
        var body: some View {
            let lit = enabled && (over || c.isPressed), shape = RoundedRectangle(cornerRadius: Theme.cornerControl)
            c.label.type(style.kind == .main ? Theme.labelStrong : Theme.label).lineLimit(1)
                .foregroundStyle(ink)
                .environment(\.onPick, style.kind == .main)
                .padding(.horizontal, style.pad).frame(minWidth: 28).frame(height: style.height)
                .background(fill(lit), in: shape)
                .brightness(style.kind == .main && lit ? 0.08 : 0)
                .scaleEffect(style.kind == .main && c.isPressed && !Theme.calm ? 0.985 : 1)
                .animation(Theme.fade(Theme.press), value: c.isPressed)
                .opacity(enabled ? 1 : 0.4)
                .contentShape(shape).onHover { over = $0 }
        }
        private var ink: Color {
            if let t = style.tint { return t }
            switch style.kind {
            case .main: return Theme.onPick
            case .danger: return Theme.drop
            default: return style.on ? Theme.bg : Theme.text
            }
        }
        private func fill(_ lit: Bool) -> Color {
            switch style.kind {
            case .main: return Theme.pick
            case .plain: return lit ? Theme.hover : Theme.raised
            default: return style.on ? Theme.text : lit ? Theme.raised : .clear
            }
        }
    }
}

/// A word with its key 8 after it. The cap is silent to VoiceOver: the button names the key as its hint.
struct ActionLabel: View {
    let text: String
    let key: String
    var body: some View {
        HStack(spacing: 8) { Text(text); Key(key).accessibilityHidden(true) }.fixedSize()
    }
}
/// A button that also has a key.
struct KeyButton: View {
    let word: String, key: String, style: Act, run: () -> Void
    init(_ word: String, _ key: String, _ style: Act = .panelGhost, run: @escaping () -> Void) {
        self.word = word; self.key = key; self.style = style; self.run = run
    }
    var body: some View {
        Button(action: run) { ActionLabel(text: word, key: key) }.buttonStyle(style)
            .accessibilityLabel(word).accessibilityHint(Key.spoken(key))
    }
}
struct IconButton: View {
    let symbol: String, word: String, tip: String, style: Act, run: () -> Void
    init(_ symbol: String, _ word: String, tip: String? = nil, style: Act = .icon, run: @escaping () -> Void) {
        self.symbol = symbol; self.word = word; self.tip = tip ?? word; self.style = style; self.run = run
    }
    var body: some View {
        Button(action: run) { Image(systemName: symbol).font(Theme.Icon.button) }.buttonStyle(style)
            .help(tip).accessibilityLabel(word)
    }
}
struct MenuLabel: View {
    let text: String
    var dot = false
    var body: some View {
        HStack(spacing: 4) {
            if dot { Circle().fill(Theme.text).frame(width: 5, height: 5).padding(.trailing, 4) }
            Text(text)
            Image(systemName: "chevron.down").font(Theme.Icon.chevron).foregroundStyle(Theme.text2)
        }.fixedSize()
    }
}

/// One switch, one look for "chosen", everywhere.
struct Segmented<T: Hashable>: View {
    struct Option { let value: T, word: String; var count: Int?; var tip: String?; var spoken: String? }
    let options: [Option], chosen: T
    var pad: CGFloat = 10
    let pick: (T) -> Void
    var body: some View {
        HStack(spacing: 0) {
            ForEach(options, id: \.value) { o in
                Button { pick(o.value) } label: {
                    HStack(spacing: 6) {
                        Text(o.word)
                        if let n = o.count { Text("\(n)").type(Theme.mono).opacity(o.value == chosen ? 0.6 : 1) }
                    }.fixedSize()
                }.buttonStyle(Segment(on: o.value == chosen, pad: pad)).help(o.tip ?? "")
                    .accessibilityLabel(o.spoken ?? o.word).accessibilityAddTraits(o.value == chosen ? .isSelected : [])
            }
        }.padding(2).background(Theme.raised, in: RoundedRectangle(cornerRadius: Theme.cornerControl)).fixedSize()
    }
}
private struct Segment: ButtonStyle {
    let on: Bool, pad: CGFloat
    func makeBody(configuration c: Configuration) -> some View { Look(on: on, pad: pad, c: c) }
    struct Look: View {
        let on: Bool, pad: CGFloat, c: Configuration
        @State private var over = false
        var body: some View {
            c.label.type(Theme.label).foregroundStyle(on ? Theme.bg : over || c.isPressed ? Theme.text : Theme.text2)
                .padding(.horizontal, pad).frame(height: 24)
                .background(on ? Theme.text : .clear, in: RoundedRectangle(cornerRadius: Theme.corner))
                .contentShape(Rectangle()).onHover { over = $0 }
        }
    }
}

// MARK: marks

/// Kept. The only "kept" mark in the app: a green bar under the photo.
struct PickBar: View {
    var height: CGFloat = 4
    var body: some View { Capsule().fill(Theme.pick).frame(height: height).accessibilityHidden(true) }
}
/// The ring round the current photo: 2 wide, 2 outside it.
struct CurrentRing: View {
    var body: some View {
        RoundedRectangle(cornerRadius: Theme.corner + 2).strokeBorder(Theme.focus, lineWidth: 2)
            .padding(-4).allowsHitTesting(false).accessibilityHidden(true)
    }
}
/// Chosen in All to be compared: white, as everything chosen is, and just outside the ring of the current photo.
struct ChosenRing: View {
    var body: some View {
        RoundedRectangle(cornerRadius: Theme.corner + 4).strokeBorder(Theme.text, lineWidth: 2)
            .padding(-6).allowsHitTesting(false).accessibilityHidden(true)
    }
}
extension View {
    func dropped(_ yes: Bool) -> some View {
        opacity(yes ? Theme.droppedOpacity : 1).saturation(yes ? Theme.droppedSaturation : 1)
    }
    /// What VoiceOver says for a photo, wherever it is shown.
    func speaks(_ i: Item) -> some View {
        accessibilityElement(children: .ignore).accessibilityLabel(i.name).accessibilityValue(i.spokenState)
    }
}
extension Item {
    var spokenState: String {
        [mark == .pick ? "kept" : mark == .reject ? "dropped" : "not decided",
         stars > 0 ? Fmt.plural(stars, "star") : nil, kind == .video ? "video" : nil].compactMap { $0 }.joined(separator: ", ")
    }
    /// Width to height, when the file says.
    var aspect: CGFloat? { meta.w > 0 && meta.h > 0 ? CGFloat(meta.w) / CGFloat(meta.h) : nil }
    var starText: String { String(repeating: "★", count: stars) }
}

struct Dot: View {
    @ObservedObject var item: Item
    let on: Bool
    var body: some View {
        Group {
            switch item.mark {
            case .none: Circle().fill(Theme.text.opacity(0.6))
            case .pick: Circle().fill(Theme.pick)
            case .reject: Circle().strokeBorder(Theme.text2, lineWidth: 1)
            }
        }.frame(width: 6, height: 6)
            .overlay { if on { Circle().strokeBorder(Theme.text, lineWidth: 1).padding(-3) } }
            .accessibilityHidden(true)
    }
}

/// The icon's three frames, the middle one lifted, from the same numbers as icon.swift.
struct BrandMark: View {
    var body: some View {
        Canvas { c, z in
            let k = z.width / 644
            func box(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat, _ color: Color) {
                c.fill(Path(roundedRect: CGRect(x: (x - 190) * k, y: (738 - y - h) * k, width: w * k, height: h * k), cornerRadius: r * k), with: .color(color))
            }
            box(190, 330, 190, 300, 26, Theme.markSide); box(644, 330, 190, 300, 26, Theme.markSide)
            box(402, 392, 220, 346, 28, Theme.text); box(402, 300, 220, 34, 17, Theme.pick)
        }.frame(width: 96, height: 96 * 438 / 644).accessibilityHidden(true)
    }
}

struct TransferBar: View {
    let fraction: Double
    var tint = Theme.pick
    var word: String?
    var value = ""
    var body: some View {
        GeometryReader { g in
            Capsule().fill(Theme.lineStrong).overlay(alignment: .leading) {
                Capsule().fill(tint).frame(width: g.size.width * min(1, max(fraction, 0)))
            }
        }.frame(height: 3)
            .accessibilityElement().accessibilityLabel(word ?? "").accessibilityValue(value).accessibilityHidden(word == nil)
    }
}
/// For work with no end known yet: a block that travels, or stands still under Reduce Motion.
struct SearchBar: View {
    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 60, paused: Theme.calm)) { t in
            GeometryReader { g in
                let p = Theme.calm ? 0 : t.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.2) / 1.2
                Capsule().fill(Theme.lineStrong).overlay(alignment: .leading) {
                    Capsule().fill(Theme.text).frame(width: g.size.width * 0.3).offset(x: g.size.width * (Theme.calm ? 0 : 1.3 * p - 0.3))
                }.clipShape(Capsule())
            }
        }.frame(height: 3).accessibilityHidden(true)
    }
}

// MARK: layout

/// As wide as its content, but never wider than this. Text inside is cut, not wrapped.
struct AtMost: Layout {
    let width: CGFloat
    init(_ width: CGFloat) { self.width = width }
    private func ask(_ p: ProposedViewSize) -> ProposedViewSize { .init(width: min(p.width ?? width, width), height: p.height) }
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        subviews.first?.sizeThatFits(ask(proposal)) ?? .zero
    }
    func placeSubviews(in b: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: b.origin, proposal: .init(b.size))
    }
}
/// One line of parts, 8 apart. When room is short, whole parts leave in steps: 1 first, then 2, then 3.
/// Every part is measured once, so a key press stays cheap (`ViewThatFits` lays out every version of the line).
struct FitLine: Layout {
    struct Leaves: LayoutValueKey { static let defaultValue = 9 }
    struct Fit { var sizes: [CGSize], steps: [Int] }
    func makeCache(subviews: Subviews) -> Fit { .init(sizes: subviews.map { $0.sizeThatFits(.unspecified) }, steps: subviews.map { $0[Leaves.self] }) }
    func updateCache(_ c: inout Fit, subviews: Subviews) { c = makeCache(subviews: subviews) }
    /// A part with a minus step is the short stand-in: it shows only from that step on.
    static func shown(_ part: Int, at step: Int) -> Bool { part < 0 ? step >= -part : step < part }
    static func length(_ c: Fit, _ step: Int) -> CGFloat {
        let w = zip(c.sizes, c.steps).filter { shown($0.1, at: step) }.map(\.0.width)
        return w.reduce(0, +) + 8 * CGFloat(max(0, w.count - 1))
    }
    static func step(_ c: Fit, in width: CGFloat) -> Int { (0..<3).first { length(c, $0) <= width + 0.5 } ?? 3 }
    func sizeThatFits(proposal p: ProposedViewSize, subviews: Subviews, cache c: inout Fit) -> CGSize {
        CGSize(width: Self.length(c, Self.step(c, in: p.width ?? .infinity)), height: c.sizes.map(\.height).max() ?? 0)
    }
    func placeSubviews(in b: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache c: inout Fit) {
        let step = Self.step(c, in: b.width)
        var x = b.minX
        for (i, v) in subviews.enumerated() {
            let on = Self.shown(c.steps[i], at: step)
            v.place(at: CGPoint(x: on ? x : -9999, y: b.midY), anchor: .leading, proposal: .init(c.sizes[i]))
            if on { x += c.sizes[i].width + 8 }
        }
    }
}
extension View {
    /// The step at which this part leaves a `FitLine`. Minus: the step at which it comes in.
    func leaves(at step: Int) -> some View { layoutValue(key: FitLine.Leaves.self, value: step) }
    func panel(width: CGFloat) -> some View {
        padding(32).frame(width: width, alignment: .leading)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.cornerPanel))
            .overlay(RoundedRectangle(cornerRadius: Theme.cornerPanel).strokeBorder(Theme.line).allowsHitTesting(false))
    }
    func topLine() -> some View { overlay(alignment: .top) { Theme.line.frame(height: 1) } }
    func bottomLine() -> some View { overlay(alignment: .bottom) { Theme.line.frame(height: 1) } }
}

// MARK: messages

struct WarnIcon: View {
    var body: some View { Image(systemName: "exclamationmark.triangle.fill").font(Theme.Icon.row).foregroundStyle(Theme.warn).accessibilityLabel("Problem") }
}

/// A short message: on the status line while choosing, in a pill at the bottom elsewhere.
struct Notice: View {
    @EnvironmentObject var s: Store
    let toast: Toast
    var body: some View {
        HStack(spacing: 8) {
            if toast.bad { WarnIcon() }
            Text(toast.text).type(Theme.small).foregroundStyle(Theme.text)
            if toast.reveal { Button("Show") { s.revealDest() }.buttonStyle(Act(kind: .ghost, height: 24, pad: 8)) }
        }
    }
}
struct NoticePill: View {
    let toast: Toast
    var body: some View {
        Notice(toast: toast).lineLimit(2).padding(.horizontal, 12).padding(.vertical, 8)
            .background(Theme.raised, in: RoundedRectangle(cornerRadius: Theme.cornerControl)).padding(.bottom, 24)
            .frame(maxHeight: .infinity, alignment: .bottom)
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
            WarnIcon()
            Text(cardRemoved ? "The card was removed. Put it back to keep going."
                 : problem?.text(destination: s.dest, count: s.problems) ?? "").type(Theme.label)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            if let problem, !cardRemoved {
                Button(problem.action) { s.resolve(problem) }.buttonStyle(Act.plain)
                Button("Dismiss") { s.dismissedProblem = problem }.buttonStyle(Act.ghost)
            }
        }.padding(.horizontal, 12).padding(.vertical, 6).frame(minHeight: 40)
            // Kept to the banner's own box: a background would otherwise bleed up over the top bar.
            .background(cardRemoved && pulse.active ? Theme.hover : Theme.surface, ignoresSafeAreaEdges: [])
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
