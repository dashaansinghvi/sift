import SwiftUI

enum Theme {
    static let canvas = color(0x0E0E0F)
    static let surface = color(0x17171A)
    static let surfaceRaised = color(0x222226)
    static let surfaceHover = color(0x2C2C31)
    static let hairline = Color.white.opacity(0.08)
    static let textPrimary = color(0xEDEDEF)
    static let textSecondary = color(0x9A9AA2)
    static let textTertiary = color(0x5E5E66)
    static let focus = color(0x5B9DFF)
    static let pick = color(0x5FD08A)
    static let reject = color(0xF0645A)
    static let star = color(0xF5C451)
    static let warn = color(0xF5A623)
    static let scrim = Color.black.opacity(0.78)
    static let shadow = Color.black.opacity(0.4)
    static let ink = Color.black
    static let white = Color.white
    static let posterLabel = Color.black.opacity(0.5)
    static let rejectedDot = Color.white.opacity(0.25)
    static let openDot = Color.white.opacity(0.6)
    static let histogramRed = color(0xBF3333)
    static let histogramGreen = color(0x339E40)
    static let histogramBlue = color(0x3859D9)
    static let clippingBlue = color(0x80ADFF)
    static let cropMask = CGColor(gray: 0, alpha: 0.62)
    static let guideShade = CGColor(gray: 0, alpha: 0.45)
    static let guideLine = CGColor(gray: 1, alpha: 0.85)

    static let display = Font.system(size: 28, weight: .semibold)
    static let title = Font.system(size: 20, weight: .semibold)
    static let body = Font.system(size: 13)
    static let bodyStrong = Font.system(size: 13, weight: .semibold)
    static let meta = Font.system(size: 12)
    static let caption = Font.system(size: 11, weight: .medium)

    static var chromeBlur: some View {
        Rectangle().fill(.ultraThinMaterial).overlay(surface.opacity(0.7))
    }

    static func fade(_ seconds: Double) -> Animation {
        .easeOut(duration: NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? min(0.08, seconds) : seconds)
    }

    private static func color(_ value: UInt32) -> Color {
        Color(red: Double((value >> 16) & 255) / 255,
              green: Double((value >> 8) & 255) / 255,
              blue: Double(value & 255) / 255)
    }
}
