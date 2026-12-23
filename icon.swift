import AppKit
// Three frames, the middle one lifted out.
let out = CommandLine.arguments[1]
for (n, px) in [("16x16",16),("16x16@2x",32),("32x32",32),("32x32@2x",64),("128x128",128),("128x128@2x",256),("256x256",256),("256x256@2x",512),("512x512",512),("512x512@2x",1024)] {
    let r = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: r)
    let k = CGFloat(px) / 1024; NSGraphicsContext.current!.cgContext.scaleBy(x: k, y: k)
    func box(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ rad: CGFloat, _ c: NSColor) { c.setFill(); NSBezierPath(roundedRect: NSRect(x: x, y: y, width: w, height: h), xRadius: rad, yRadius: rad).fill() }
    box(100, 100, 824, 824, 186, NSColor(white: 0.11, alpha: 1))
    box(190, 330, 190, 300, 26, NSColor(white: 0.36, alpha: 1)); box(644, 330, 190, 300, 26, NSColor(white: 0.36, alpha: 1))
    box(402, 392, 220, 346, 28, NSColor(white: 0.96, alpha: 1)); box(402, 300, 220, 34, 17, NSColor(srgbRed: 0.3725, green: 0.8157, blue: 0.5412, alpha: 1))
    try! r.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(out)/icon_\(n).png"))
}
