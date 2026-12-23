import SwiftUI
import CoreText

enum Brand { static let name = "Sift" }

/// Every colour, type size, corner and duration in the app. Nothing else in Sources types one by hand.
enum Theme {
    // MARK: colour
    static let bg = color(0x0E0E0F)
    static let surface = color(0x17171A)
    static let raised = color(0x222226)
    static let hover = color(0x2C2C31)
    static let line = Color.white.opacity(0.08)
    static let lineStrong = Color.white.opacity(0.16)
    static let text = color(0xEDEDEF)
    static let text2 = color(0x9A9AA2)
    static let text3 = color(0x7C7C86)                  // only on bg
    static let pick = color(0x5FD08A)                   // kept, and the one main button
    static let onPick = color(0x07130B)
    static let capOnPick = Color.black.opacity(0.16)
    static let drop = color(0xF0645A)
    static let focus = color(0x5B9DFF)
    static let warn = color(0xF5A623)
    static let veil = color(0x0E0E0F).opacity(0.92)
    static let markSide = Color.white.opacity(0.36)     // the two outer frames of the mark
    static let droppedOpacity = 0.36
    static let droppedSaturation = 0.25
    static let histogramRed = color(0xBF3333)
    static let histogramGreen = color(0x339E40)
    static let histogramBlue = color(0x3859D9)
    static let clippingBlue = color(0x80ADFF)
    static let cropMask = CGColor(gray: 0, alpha: 0.62)
    static let guideShade = CGColor(gray: 0, alpha: 0.45)
    static let guideLine = CGColor(gray: 1, alpha: 0.85)

    // MARK: type. Five sizes: 34, 22, 15, 13, 12.
    struct Style {
        let font: Font
        var tracking: CGFloat = 0
        var leading: CGFloat = 0
    }
    static let display = Style(font: font("InstrumentSansDisplay-SemiBold", 34, .semibold), tracking: -0.7)
    static let title = Style(font: font("InstrumentSans-SemiBold", 22, .semibold), tracking: -0.2)
    static let body = Style(font: font("InstrumentSans-Regular", 13, .regular), leading: 2)
    static let label = Style(font: font("InstrumentSans-Medium", 13, .medium))
    static let labelStrong = Style(font: font("InstrumentSans-SemiBold", 13, .semibold))
    static let small = Style(font: font("InstrumentSans-Regular", 12, .regular), leading: 1)
    static let mono = Style(font: font("GeistMono-Medium", 12, .medium, mono: true), tracking: 0.1)
    static let monoLarge = Style(font: font("GeistMono-Medium", 15, .medium, mono: true))

    /// Symbols are drawings, not type, and have their own sizes.
    enum Icon {
        static let chevron = Font.system(size: 8, weight: .semibold)
        static let cap = Font.system(size: 10, weight: .semibold)
        static let button = Font.system(size: 11, weight: .semibold)
        static let row = Font.system(size: 13)
        static let capLarge = Font.system(size: 14, weight: .semibold)
        static let play = Font.system(size: 20)
    }

    // MARK: corners
    static let corner: CGFloat = 4          // photos, thumbnails, key caps, segments
    static let cornerControl: CGFloat = 8   // everything 24 to 44 high
    static let cornerPanel: CGFloat = 22

    // MARK: motion
    static let press = 0.09, fast = 0.16, barsIn = 0.12, barsOut = 0.10

    static func fade(_ seconds: Double) -> Animation {
        .easeOut(duration: calm ? min(0.08, seconds) : seconds)
    }
    static var calm: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    /// Falls back to the system face of the same size and weight when a font file is missing.
    private static func font(_ name: String, _ size: CGFloat, _ weight: Font.Weight, mono: Bool = false) -> Font {
        Fonts.missing.contains(name) ? .system(size: size, weight: weight, design: mono ? .monospaced : .default)
                                     : .custom(name, fixedSize: size)
    }
    private static func color(_ value: UInt32) -> Color {
        Color(.sRGB, red: Double((value >> 16) & 255) / 255,
              green: Double((value >> 8) & 255) / 255,
              blue: Double(value & 255) / 255)
    }
}

/// The app's own fonts (SIL Open Font Licence, see Fonts/LICENCE.txt), registered for this process only.
enum Fonts {
    static let names = ["InstrumentSansDisplay-SemiBold", "InstrumentSans-SemiBold", "InstrumentSans-Medium",
                        "InstrumentSans-Regular", "GeistMono-Medium"]
    /// Registering happens once, the first time anything asks. The names that did not resolve stay in here.
    static let missing: Set<String> = {
        let folder = Bundle.main.resourceURL?.appendingPathComponent("Fonts")
        let files = folder.flatMap { try? FileManager.default.contentsOfDirectory(at: $0, includingPropertiesForKeys: nil) } ?? []
        for f in files where f.pathExtension == "ttf" { CTFontManagerRegisterFontsForURL(f as CFURL, .process, nil) }
        return Set(names.filter { CTFontCopyPostScriptName(CTFontCreateWithName($0 as CFString, 13, nil)) as String != $0 })
    }()
    static func register() { _ = missing }
}

extension View {
    func type(_ s: Theme.Style) -> some View { font(s.font).tracking(s.tracking).lineSpacing(s.leading) }
}
extension Text {
    /// For a run inside a longer line of text.
    func run(_ s: Theme.Style, _ c: Color) -> Text { font(s.font).tracking(s.tracking).foregroundColor(c) }
    /// A sentence that names keys: the arrows and ⏎ are drawn as the same symbols as on the key caps.
    init(keys sentence: String) {
        self = sentence.reduce(Text("")) { line, c in
            Key.symbols[String(c)].map { line + Text(Image(systemName: $0)) } ?? line + Text(String(c))
        }
    }
}
