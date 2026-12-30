import AppKit

/// A glowing microphone for the menu bar, drawn in code because SF Symbols has no such symbol.
enum MenuBarIcon {
    /// A template image, so macOS recolors it for light and dark menu bars.
    static func make() -> NSImage {
        // Flipped: the coordinates below grow downward from the top left corner.
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: true) { _ in
            NSColor.black.set()
            NSBezierPath(roundedRect: NSRect(x: 6.7, y: 4.9, width: 4.6, height: 7), xRadius: 2.3, yRadius: 2.3).fill()

            let stand = NSBezierPath()
            stand.appendArc(withCenter: NSPoint(x: 9, y: 9.6), radius: 4.2, startAngle: 0, endAngle: 180)
            stroke(stand, lines: [(9, 13.8, 9, 16.6), (6.6, 16.7, 11.4, 16.7)], width: 1.3)

            stroke(NSBezierPath(), lines: [
                (2.9, 7.4, 1.1, 7.1), (5.4, 4.2, 4, 2.7), (9, 2.9, 9, 0.9), (12.6, 4.2, 14, 2.7), (15.1, 7.4, 16.9, 7.1),
            ], width: 1.4)
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Carnyx Light"
        return image
    }

    private static func stroke(_ path: NSBezierPath, lines: [(CGFloat, CGFloat, CGFloat, CGFloat)], width: CGFloat) {
        for (x1, y1, x2, y2) in lines {
            path.move(to: NSPoint(x: x1, y: y1))
            path.line(to: NSPoint(x: x2, y: y2))
        }
        path.lineWidth = width
        path.lineCapStyle = .round
        path.stroke()
    }
}
