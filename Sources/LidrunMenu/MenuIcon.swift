import AppKit

/// The menu bar glyph: the app icon's laptop, as a template image so it follows the menu bar colour.
///   off      lid shut flat
///   idle     lid slightly open, outline gap
///   holding  lid open, light filling the gap
enum MenuIcon {
    enum Kind { case off, idle, holding }

    static func image(_ kind: Kind) -> NSImage {
        let size = NSSize(width: 20, height: 16)
        let img = NSImage(size: size, flipped: false) { _ in
            NSColor.black.setFill()
            NSColor.black.setStroke()
            // Base.
            let base = NSBezierPath(roundedRect: NSRect(x: 1.5, y: 3, width: 17, height: 2.6), xRadius: 1.3, yRadius: 1.3)
            base.fill()
            let hinge = NSPoint(x: 18, y: 6.4)
            let len: CGFloat = 16
            let angle: CGFloat = kind == .off ? 0 : (kind == .idle ? 14 : 22) * .pi / 180
            let tip = NSPoint(x: hinge.x - len * cos(angle), y: hinge.y + len * sin(angle))
            // Light in the gap.
            if kind == .holding {
                let wedge = NSBezierPath()
                wedge.move(to: NSPoint(x: hinge.x - 1, y: 6.2))
                wedge.line(to: NSPoint(x: tip.x + 0.8, y: tip.y - 1.2))
                wedge.line(to: NSPoint(x: tip.x + 0.8, y: 6.2))
                wedge.close()
                NSColor.black.withAlphaComponent(0.55).setFill()
                wedge.fill()
                NSColor.black.setFill()
            }
            // Lid.
            let lid = NSBezierPath()
            lid.move(to: NSPoint(x: hinge.x, y: hinge.y - 0.2))
            lid.line(to: tip)
            lid.lineWidth = 2.2
            lid.lineCapStyle = .round
            lid.stroke()
            return true
        }
        img.isTemplate = true
        return img
    }
}
