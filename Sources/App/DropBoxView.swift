import AppKit

/// The opening window's content: a small, quiet drop target. One line of text, a subtle molecule glyph,
/// a soft rounded outline that brightens while a file hovers, and click to open. Colors follow light and dark mode.
final class DropBoxView: NSView {
    /// Side of the square content area, in points.
    static let side: CGFloat = 280
    var onOpen: (() -> Void)?
    var onDrop: (([URL]) -> Void)?
    /// Returns the supported files among the dragged ones (empty = the drop is refused).
    var acceptedFiles: ((NSDraggingInfo) -> [URL]) = { _ in [] }
    private(set) var isHovering = false { didSet { if isHovering != oldValue { needsDisplay = true } } }
    /// Screenshot hook only (-PDBPeekDropHover YES): draws the hover highlight without a real drag.
    var previewHover = false { didSet { needsDisplay = true } }
    private var pressed = false { didSet { if pressed != oldValue { needsDisplay = true } } }

    override init(frame: NSRect) {
        super.init(frame: frame)
        registerForDraggedTypes([.fileURL])
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityLabel("Drop a structure, or click to open")
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    override var isFlipped: Bool { false }
    override func accessibilityPerformPress() -> Bool { onOpen?(); return true }

    // MARK: Colors (dynamic: resolved against the current light/dark appearance when drawing)
    private static func dynamic(light: NSColor, dark: NSColor) -> NSColor {
        NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
        }
    }
    private let background = dynamic(light: NSColor(calibratedRed: 0.965, green: 0.965, blue: 0.955, alpha: 1),
                                     dark: NSColor(calibratedRed: 0.105, green: 0.115, blue: 0.125, alpha: 1))
    private let outline = dynamic(light: NSColor(calibratedWhite: 0.0, alpha: 0.14), dark: NSColor(calibratedWhite: 1.0, alpha: 0.16))
    private let hoverOutline = dynamic(light: NSColor(calibratedRed: 0.16, green: 0.52, blue: 0.50, alpha: 0.9),
                                       dark: NSColor(calibratedRed: 0.45, green: 0.85, blue: 0.78, alpha: 0.9))
    private let hoverFill = dynamic(light: NSColor(calibratedRed: 0.16, green: 0.52, blue: 0.50, alpha: 0.07),
                                    dark: NSColor(calibratedRed: 0.45, green: 0.85, blue: 0.78, alpha: 0.08))
    private let glyph = dynamic(light: NSColor(calibratedRed: 0.30, green: 0.45, blue: 0.47, alpha: 0.85),
                                dark: NSColor(calibratedRed: 0.62, green: 0.80, blue: 0.79, alpha: 0.85))
    private let caption = dynamic(light: NSColor(calibratedWhite: 0.25, alpha: 1), dark: NSColor(calibratedWhite: 0.82, alpha: 1))

    override func draw(_ dirtyRect: NSRect) {
        background.setFill(); bounds.fill()
        let zone = bounds.insetBy(dx: 22, dy: 22).offsetBy(dx: 0, dy: 4)
        let path = NSBezierPath(roundedRect: zone, xRadius: 26, yRadius: 26)
        let hovering = isHovering || previewHover
        if hovering { hoverFill.setFill(); path.fill() }
        (hovering ? hoverOutline : outline).setStroke()
        path.lineWidth = hovering ? 2 : 1.5
        if !hovering { path.setLineDash([6, 5], count: 2, phase: 0) }
        path.stroke()
        drawGlyph(center: NSPoint(x: bounds.midX, y: bounds.midY + 16), alpha: pressed ? 0.6 : 1)
        let text = NSAttributedString(string: hovering ? "Drop to open" : "Drop a structure", attributes: [
            .font: NSFont.systemFont(ofSize: 14, weight: .medium), .foregroundColor: hovering ? hoverOutline : caption])
        let size = text.size()
        text.draw(at: NSPoint(x: bounds.midX - size.width / 2, y: bounds.midY - 62))
    }

    /// Five small atoms joined by bonds: a simple, abstract molecule, drawn in code.
    private func drawGlyph(center c: NSPoint, alpha: CGFloat) {
        let pts = [NSPoint(x: -30, y: -8), NSPoint(x: -8, y: 12), NSPoint(x: 16, y: 4), NSPoint(x: 30, y: -18), NSPoint(x: -4, y: -22)].map { NSPoint(x: c.x + $0.x, y: c.y + $0.y) }
        let color = glyph.withAlphaComponent(glyph.alphaComponent * alpha)
        color.setStroke()
        let bonds = NSBezierPath(); bonds.lineWidth = 2.5; bonds.lineCapStyle = .round
        for (a, b) in [(0, 1), (1, 2), (2, 3), (1, 4), (0, 4)] { bonds.move(to: pts[a]); bonds.line(to: pts[b]) }
        bonds.stroke()
        color.setFill()
        for (i, p) in pts.enumerated() {
            let r: CGFloat = i == 1 ? 8 : 6
            NSBezierPath(ovalIn: NSRect(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r)).fill()
        }
    }

    // MARK: Click to open
    override func mouseDown(with event: NSEvent) { pressed = true }
    override func mouseDragged(with event: NSEvent) {}
    override func mouseUp(with event: NSEvent) {
        let inside = bounds.contains(convert(event.locationInWindow, from: nil))
        pressed = false
        if inside { onOpen?() }
    }

    // MARK: Drag and drop
    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        let ok = !acceptedFiles(sender).isEmpty; isHovering = ok; return ok ? .copy : []
    }
    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation { isHovering ? .copy : [] }
    override func draggingExited(_ sender: NSDraggingInfo?) { isHovering = false }
    override func draggingEnded(_ sender: NSDraggingInfo) { isHovering = false }
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        isHovering = false
        let files = acceptedFiles(sender)
        guard !files.isEmpty else { return false }
        onDrop?(files); return true
    }
}
