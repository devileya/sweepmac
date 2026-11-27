// Icons: an SF Symbol for every section and category, and the app's own icon drawn in code
// (drawn here; no image files).

import AppKit
import SwiftUI

extension Section {
    /// Sidebar / card symbol.
    var symbol: String {
        switch self {
        case .smart: return "desktopcomputer"
        case .cleanup: return "sparkles"
        case .protection: return "hand.raised.fill"
        case .performance: return "gauge.with.dots.needle.67percent"
        case .apps: return "square.grid.2x2.fill"
        case .clutter: return "doc.on.doc.fill"
        case .lens: return "circle.hexagongrid.fill"
        }
    }
}

/// Symbol for an intro category row.
func categorySymbol(_ name: String) -> String {
    [
        "Junk to clear": "bolt.fill", "Startup items to check": "checkmark.shield.fill", "Tasks to run": "slider.horizontal.3",
        "Caches and logs": "trash.fill", "Trash": "trash.circle.fill", "Mail downloads": "paperclip",
        "Startup items": "power.circle.fill", "Browser data": "eye.slash.fill", "Privacy settings": "lock.shield.fill",
        "Housekeeping tasks": "wrench.and.screwdriver.fill", "Login items": "person.crop.circle.badge.checkmark", "Background services": "square.stack.3d.up.fill",
        "Uninstall apps": "xmark.app.fill", "Installed versions": "arrow.triangle.2.circlepath", "Leftover files": "folder.badge.minus",
        "Large files": "externaldrive.fill", "Old downloads": "arrow.down.circle.fill", "Duplicate copies": "doc.on.doc.fill",
        "Folder map": "circle.hexagongrid.fill", "Biggest folders first": "folder.fill", "Hidden folders included": "eye.fill",
    ][name] ?? "circle.fill"
}

/// Draws the app icon: a rounded square with a magenta-to-violet gradient and a white sparkle mark.
func drawAppIcon(size: CGFloat) -> NSImage {
    let img = NSImage(size: NSSize(width: size, height: size))
    img.lockFocus()
    defer { img.unlockFocus() }
    let inset = size * 0.098                       // macOS icon grid: 824/1024 body
    let rect = NSRect(x: inset, y: inset, width: size - 2 * inset, height: size - 2 * inset)
    let radius = rect.width * 0.225
    let body = NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)

    // Soft drop shadow under the body.
    NSGraphicsContext.saveGraphicsState()
    let shadow = NSShadow()
    shadow.shadowColor = NSColor.black.withAlphaComponent(0.35)
    shadow.shadowBlurRadius = size * 0.03
    shadow.shadowOffset = NSSize(width: 0, height: -size * 0.012)
    shadow.set()
    NSColor.black.setFill()
    body.fill()
    NSGraphicsContext.restoreGraphicsState()

    let top = NSColor(srgbRed: 0.93, green: 0.36, blue: 0.82, alpha: 1)      // light magenta
    let mid = NSColor(srgbRed: 0.69, green: 0.13, blue: 0.62, alpha: 1)
    let bottom = NSColor(srgbRed: 0.27, green: 0.20, blue: 0.70, alpha: 1)   // violet
    NSGradient(colors: [top, mid, bottom])?.draw(in: body, angle: -70)

    // Glassy highlight on the upper half.
    NSGraphicsContext.saveGraphicsState()
    body.addClip()
    let gloss = NSBezierPath(ovalIn: NSRect(x: rect.minX - rect.width * 0.2, y: rect.midY, width: rect.width * 1.4, height: rect.height * 0.9))
    NSGradient(colors: [NSColor.white.withAlphaComponent(0.28), NSColor.white.withAlphaComponent(0.0)])?.draw(in: gloss, angle: -90)
    NSGraphicsContext.restoreGraphicsState()
    NSColor.white.withAlphaComponent(0.35).setStroke()
    body.lineWidth = max(1, size * 0.004)
    body.stroke()

    // White disc with the sparkle mark.
    let disc = NSRect(x: size * 0.28, y: size * 0.28, width: size * 0.44, height: size * 0.44)
    NSColor.white.withAlphaComponent(0.20).setFill()
    NSBezierPath(ovalIn: disc.insetBy(dx: -size * 0.04, dy: -size * 0.04)).fill()
    NSColor.white.withAlphaComponent(0.92).setFill()
    NSBezierPath(ovalIn: disc).fill()
    let config = NSImage.SymbolConfiguration(pointSize: size * 0.24, weight: .bold)
    if let sym = NSImage(systemSymbolName: "sparkles", accessibilityDescription: nil)?.withSymbolConfiguration(config) {
        let tinted = NSImage(size: sym.size)
        tinted.lockFocus()
        sym.draw(in: NSRect(origin: .zero, size: sym.size))
        mid.set()
        NSRect(origin: .zero, size: sym.size).fill(using: .sourceAtop)
        tinted.unlockFocus()
        let r = NSRect(x: disc.midX - sym.size.width / 2, y: disc.midY - sym.size.height / 2, width: sym.size.width, height: sym.size.height)
        tinted.draw(in: r)
    }
    return img
}

/// Writes an .iconset folder (all sizes macOS wants) for `iconutil`.
func writeIconset(to dir: String) -> Bool {
    try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
    for base in [16, 32, 128, 256, 512] {
        for scale in [1, 2] {
            let px = base * scale
            let img = drawAppIcon(size: CGFloat(px))
            guard let tiff = img.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff),
                  let png = rep.representation(using: .png, properties: [:]) else { return false }
            let name = scale == 1 ? "icon_\(base)x\(base).png" : "icon_\(base)x\(base)@2x.png"
            guard (try? png.write(to: URL(fileURLWithPath: (dir as NSString).appendingPathComponent(name)))) != nil else { return false }
        }
    }
    return true
}

/// The app icon inside SwiftUI views (menu bar panel header).
struct AppIconImage: View {
    let size: CGFloat
    var body: some View { Image(nsImage: drawAppIcon(size: size * 2)).resizable().frame(width: size, height: size) }
}
