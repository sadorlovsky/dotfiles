#!/usr/bin/env swift
// Draws the dotfiles-status menu-bar icons and writes them, base64-encoded, to
// home/dot_local/share/dotfiles-status/icons.json, which the SwiftBar plugin
// reads. Run it by hand after changing a shape or color, from anywhere:
//
//   swift tools/dotfiles-status-icons.swift [preview.png]
//
// Every icon is the same base, a tilde ($HOME) in a rounded frame. The status is
// a colored badge in the corner. Icons without a badge are template images, so
// macOS tints them; badged ones come in two versions, for a dark and a light
// menu bar.
import AppKit

struct Badge {
    let color: UInt32
    var ink: NSColor = .white
    let glyph: [[(CGFloat, CGFloat)]] // strokes, in points from the badge center
}

let badges: [String: Badge] = [
    "update": Badge(color: 0xFF9500, glyph: [[(0, -2.1), (0, 2.1)], [(-1.8, 0.4), (0, 2.2), (1.8, 0.4)]]),
    "drift": Badge(color: 0xFFCC00, ink: .black, glyph: [[(0, -2.3), (0, 0.3)], [(0, 2.2), (0, 2.21)]]),
    "packages": Badge(color: 0xAF52DE, glyph: [[(0, -2.1), (0, 2.1)], [(-2.1, 0), (2.1, 0)]]),
    "local": Badge(color: 0x0A84FF, glyph: [[(0, 2.1), (0, -2.1)], [(-1.8, -0.4), (0, -2.2), (1.8, -0.4)]]),
    "error": Badge(color: 0xFF3B30, glyph: [[(-1.5, -1.5), (1.5, 1.5)], [(1.5, -1.5), (-1.5, 1.5)]]),
    "busy": Badge(color: 0x8E8E93, glyph: [[(-2, 0), (-1.99, 0)], [(0, 0), (0.01, 0)], [(2, 0), (2.01, 0)]]),
    "unknown": Badge(color: 0x8E8E93, glyph: [
        [(-1.3, -1.2), (-0.9, -2.1), (0, -2.4), (0.9, -2.1), (1.3, -1.2), (0.9, -0.4), (0, 0.4)],
        [(0, 2.4), (0, 2.41)],
    ]),
]

let height: CGFloat = 18
let scale: CGFloat = 2

func render(ink: NSColor, alpha: CGFloat = 1, badge: Badge? = nil) -> NSBitmapImageRep {
    let size = NSSize(width: badge == nil ? 18 : 21, height: height)
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: Int(size.width * scale), pixelsHigh: Int(size.height * scale),
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    rep.size = size // 144 dpi: SwiftBar shows the image at its size in points
    NSGraphicsContext.saveGraphicsState()
    defer { NSGraphicsContext.restoreGraphicsState() }
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let ctx = NSGraphicsContext.current!.cgContext
    ctx.translateBy(x: 0, y: height) // y grows downwards from here on
    ctx.scaleBy(x: 1, y: -1)
    ctx.setLineCap(.round)
    ctx.setLineJoin(.round)

    ctx.setStrokeColor(ink.withAlphaComponent(alpha).cgColor)
    ctx.setLineWidth(1.5)
    ctx.addPath(CGPath(roundedRect: CGRect(x: 1.25, y: 2.25, width: 15.5, height: 13.5),
                       cornerWidth: 3.5, cornerHeight: 3.5, transform: nil))
    ctx.strokePath()

    // The tilde moves up a little to stay clear of the badge.
    let c = badge == nil ? CGPoint(x: 9, y: 9) : CGPoint(x: 8.25, y: 7.75)
    ctx.setLineWidth(1.6)
    ctx.move(to: CGPoint(x: c.x - 3.75, y: c.y + 1))
    ctx.addCurve(to: c, control1: CGPoint(x: c.x - 3.1, y: c.y - 1.7), control2: CGPoint(x: c.x - 1.5, y: c.y - 1.3))
    ctx.addCurve(to: CGPoint(x: c.x + 3.75, y: c.y - 1), control1: CGPoint(x: c.x + 1.5, y: c.y + 1.3), control2: CGPoint(x: c.x + 3.1, y: c.y + 1.7))
    ctx.strokePath()

    if let badge {
        let b = CGPoint(x: 15.75, y: 13)
        func circle(_ r: CGFloat) -> CGRect { CGRect(x: b.x - r, y: b.y - r, width: 2 * r, height: 2 * r) }
        ctx.setBlendMode(.clear)
        ctx.fillEllipse(in: circle(5.75))
        ctx.setBlendMode(.normal)
        let rgb = badge.color
        ctx.setFillColor(red: CGFloat(rgb >> 16) / 255, green: CGFloat(rgb >> 8 & 255) / 255, blue: CGFloat(rgb & 255) / 255, alpha: 1)
        ctx.fillEllipse(in: circle(4.5))
        ctx.setStrokeColor(badge.ink.cgColor)
        ctx.setLineWidth(1.3)
        for stroke in badge.glyph {
            ctx.addLines(between: stroke.map { CGPoint(x: b.x + $0.0, y: b.y + $0.1) })
            ctx.strokePath()
        }
    }
    return rep
}

func base64(_ rep: NSBitmapImageRep) -> String {
    rep.representation(using: .png, properties: [:])!.base64EncodedString()
}

let ok = render(ink: .black)
let stale = render(ink: .black, alpha: 0.4)
var icons: [String: [String: String]] = ["ok": ["template": base64(ok)], "stale": ["template": base64(stale)]]
for (name, badge) in badges {
    icons[name] = ["on_dark": base64(render(ink: .white, badge: badge)), "on_light": base64(render(ink: .black, badge: badge))]
}

let repo = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
let out = repo.appendingPathComponent("home/dot_local/share/dotfiles-status/icons.json")
let encoder = JSONEncoder()
encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
try (encoder.encode(icons) + Data("\n".utf8)).write(to: out)
print("wrote \(out.path)")

// Optional contact sheet: every icon on a dark and a light bar, 1x and 4x.
if CommandLine.arguments.count > 1 {
    let names = badges.keys.sorted()
    let sheet = NSImage(size: NSSize(width: 9 * 90, height: 240))
    sheet.lockFocus()
    for (row, dark) in [true, false].enumerated() {
        (dark ? NSColor(white: 0.12, alpha: 1) : NSColor(white: 0.92, alpha: 1)).setFill()
        NSRect(x: 0, y: CGFloat(row) * 120, width: 810, height: 120).fill()
        let ink: NSColor = dark ? .white : .black
        let reps = [render(ink: ink), render(ink: ink, alpha: 0.4)] + names.map { render(ink: ink, badge: badges[$0]!) }
        for (i, rep) in reps.enumerated() {
            let x = CGFloat(i) * 90 + 3, y = CGFloat(row) * 120
            rep.draw(in: NSRect(x: x, y: y + 36, width: rep.size.width * 4, height: rep.size.height * 4), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: false, hints: nil)
            rep.draw(in: NSRect(x: x + 30, y: y + 9, width: rep.size.width, height: rep.size.height), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: false, hints: nil)
        }
    }
    sheet.unlockFocus()
    let png = NSBitmapImageRep(data: sheet.tiffRepresentation!)!.representation(using: .png, properties: [:])!
    try png.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
}
