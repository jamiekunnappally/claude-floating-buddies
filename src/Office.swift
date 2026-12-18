// The office: a little building the bubbles sit in. Drag the building to move them all at once.
// Drag a bubble out to move it on its own; drop it back on the building to put it back.
import AppKit

enum Office {
    static let pad: CGFloat = 10          // space between the walls and the bubbles
    static let ground: CGFloat = 20       // ground floor with the door, below the bubbles
    static let roof: CGFloat = 24
    static let gap: CGFloat = 8           // between stacked bubbles
    static let minWidth: CGFloat = 130
    static let emptyHeight: CGFloat = 34  // room for one bubble when the office is empty
    static let closedSize = NSSize(width: 96, height: 82)   // closed: a plain little building, bubbles hidden inside
    static let defaultName = "Buddies"
    static let maxNameLength = 24

    // The sign on the roof. You can rename the office; the sign shows the name in capitals.
    static func sign(_ name: String) -> NSAttributedString {
        NSAttributedString(string: name.uppercased(), attributes: [
            .font: NSFont.systemFont(ofSize: 9, weight: .heavy), .foregroundColor: NSColor.white, .kern: 1.5])
    }
    // Width the building needs so the sign fits on the roof (the roof is 14 points narrower on each side at the top).
    static func signWidth(_ name: String) -> CGFloat { ceil(sign(name).size().width) + 44 }

    // Where the building and each bubble go, given the building's bottom-right corner.
    // pillWidths: each bubble's width when not unfurled, so the building doesn't jump when you hover.
    static func layout(anchor: NSPoint, sizes: [NSSize], pillWidths: [CGFloat], closed: Bool = false,
                       name: String = defaultName) -> (office: NSRect, bubbles: [NSRect]) {
        if closed {
            let w = max(closedSize.width, signWidth(name))
            return (NSRect(x: anchor.x - w, y: anchor.y, width: w, height: closedSize.height), [])
        }
        var y = anchor.y + ground
        var frames: [NSRect] = []
        for s in sizes {
            frames.append(NSRect(x: anchor.x - pad - s.width, y: y, width: s.width, height: s.height))
            y += s.height + gap
        }
        let inner = sizes.isEmpty ? emptyHeight : y - gap - anchor.y - ground
        let width = max(minWidth, (pillWidths.max() ?? 0) + 2 * pad, signWidth(name))
        let height = ground + inner + pad + roof
        return (NSRect(x: anchor.x - width, y: anchor.y, width: width, height: height), frames)
    }
}

let brick = rgb(0.72, 0.35, 0.27)

final class OfficeView: NSView {
    var onMove: () -> Void = {}
    var onMoveEnd: () -> Void = {}
    var onRightClick: (NSEvent) -> Void = { _ in }
    var onDoorClick: () -> Void = {}
    var onRoofClick: () -> Void = {}
    var name = Office.defaultName { didSet { needsDisplay = true } }
    // Closed: drawn as a plain building, with a lit window in each buddy's color and a count of those that need you.
    var closed = false { didSet { needsDisplay = true } }
    var windowColors: [NSColor] = [] { didSet { needsDisplay = true } }
    var needsYou = 0 { didSet { if needsYou != oldValue { needsDisplay = true } } }
    var roofRect: NSRect { NSRect(x: 0, y: bounds.height - Office.roof, width: bounds.width, height: Office.roof) }
    var isDragging = false
    // The sliding doors, plus a little room around them so they're easy to hit.
    var doorRect: NSRect { NSRect(x: bounds.width / 2 - 10, y: 0.5, width: 20, height: 15) }   // shut
    var doorHitRect: NSRect { doorRect.insetBy(dx: -10, dy: -3) }
    // Lit up, with the doors open, while you drag a bubble over it, to show it will go back inside.
    var highlighted = false { didSet { if highlighted != oldValue { needsDisplay = true; updateDoors() } } }

    // How far open the doors are, from 0 (shut) to 1 (open). They open when you hover over them.
    private var doorOpen: CGFloat = 0
    private var hoveringDoor = false
    private var doorTimer: Timer?

    func updateDoors() {
        let target: CGFloat = (hoveringDoor || highlighted) ? 1 : 0
        guard doorOpen != target, doorTimer == nil else { return }
        doorTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 60, repeats: true) { [weak self] t in
            guard let self else { t.invalidate(); return }
            let target: CGFloat = (self.hoveringDoor || self.highlighted) ? 1 : 0
            let step: CGFloat = 1.0 / 12   // about 0.2 seconds from shut to open
            self.doorOpen = target > self.doorOpen ? min(target, self.doorOpen + step) : max(target, self.doorOpen - step)
            self.needsDisplay = true
            if self.doorOpen == target { t.invalidate(); self.doorTimer = nil }
        }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: doorHitRect, options: [.mouseEnteredAndExited, .activeAlways], owner: self))
    }
    override func mouseEntered(with event: NSEvent) { hoveringDoor = true; updateDoors() }
    override func mouseExited(with event: NSEvent) { hoveringDoor = false; updateDoors() }
    private var dragFrom: NSPoint?
    private var windowFrom: NSPoint?

    override func draw(_ dirtyRect: NSRect) {
        let w = bounds.width, h = bounds.height, roof = Office.roof
        // Walls.
        let walls = NSRect(x: 4, y: 0.5, width: w - 8, height: h - roof - 0.5)
        let body = NSBezierPath(roundedRect: walls, xRadius: 6, yRadius: 6)
        NSColor.windowBackgroundColor.withAlphaComponent(0.88).setFill(); body.fill()
        if highlighted {
            brick.withAlphaComponent(0.15).setFill(); body.fill()
            brick.setStroke(); body.lineWidth = 3; body.stroke()
        } else {
            NSColor.separatorColor.setStroke(); body.lineWidth = 1; body.stroke()
        }
        // Roof, slightly wider than the walls.
        let r = NSBezierPath()
        r.move(to: NSPoint(x: 0, y: h - roof))
        r.line(to: NSPoint(x: w, y: h - roof))
        r.line(to: NSPoint(x: w - 14, y: h - 1))
        r.line(to: NSPoint(x: 14, y: h - 1))
        r.close()
        brick.setFill(); r.fill()
        if closed { drawWindows(walls) }
        // Sign.
        let sign = Office.sign(name)
        let ss = sign.size()
        sign.draw(at: NSPoint(x: (w - ss.width) / 2, y: h - roof + (roof - ss.height) / 2))
        // Sliding doors in the middle of the ground floor. On hover each door slides out to its own side,
        // opening a doorway just wide enough for "Everyone in".
        let shut = doorRect, door = shut.width / 2
        let label = NSAttributedString(string: "Everyone in", attributes: [
            .font: NSFont.systemFont(ofSize: 8.5, weight: .bold), .foregroundColor: NSColor.white])
        let ls = label.size()
        let gap = (ls.width + 10) * doorOpen
        if gap > 0 {
            let way = NSRect(x: shut.midX - gap / 2, y: shut.minY, width: gap, height: shut.height)
            NSGraphicsContext.saveGraphicsState()
            way.clip()
            NSColor(white: 0.15, alpha: 0.9).setFill(); way.fill()
            label.draw(at: NSPoint(x: shut.midX - ls.width / 2, y: shut.minY + (shut.height - ls.height) / 2))
            NSGraphicsContext.restoreGraphicsState()
        }
        for (i, x) in [shut.midX - gap / 2 - door, shut.midX + gap / 2].enumerated() {
            let panel = NSRect(x: x, y: shut.minY, width: door, height: shut.height)
            let p = NSBezierPath(roundedRect: panel, xRadius: 2, yRadius: 2)
            brick.setFill(); p.fill()
            NSColor(white: 1, alpha: 0.25).setFill()                     // glass
            panel.insetBy(dx: 2.5, dy: 3).offsetBy(dx: 0, dy: 1).fill()
            NSColor(white: 1, alpha: 0.85).setFill()                     // handle by the middle
            NSRect(x: i == 0 ? panel.maxX - 2.5 : panel.minX + 1.5, y: shut.minY + 5, width: 1, height: 4).fill()
            NSColor(white: 0, alpha: 0.3).setStroke(); p.lineWidth = 1; p.stroke()
        }
    }

    // Two rows of three windows. Each buddy inside lights one in its color; the rest stay dark.
    func drawWindows(_ walls: NSRect) {
        let size = NSSize(width: 14, height: 11), gapX: CGFloat = 8, gapY: CGFloat = 7
        let gridW = 3 * size.width + 2 * gapX
        let top = walls.maxY - 9
        for i in 0..<6 {
            let row = CGFloat(i / 3), col = CGFloat(i % 3)
            let r = NSRect(x: walls.midX - gridW / 2 + col * (size.width + gapX), y: top - size.height - row * (size.height + gapY),
                           width: size.width, height: size.height)
            let w = NSBezierPath(roundedRect: r, xRadius: 2, yRadius: 2)
            (i < windowColors.count ? windowColors[i].withAlphaComponent(0.85) : NSColor(white: 0.5, alpha: 0.25)).setFill()
            w.fill()
            NSColor(white: 0, alpha: 0.25).setStroke(); w.lineWidth = 1; w.stroke()
            NSColor(white: 1, alpha: 0.5).setFill()                    // window bars
            NSRect(x: r.midX - 0.5, y: r.minY, width: 1, height: r.height).fill()
        }
        if needsYou > 0 {
            let text = NSAttributedString(string: "\(needsYou)", attributes: [
                .font: NSFont.systemFont(ofSize: 10, weight: .bold), .foregroundColor: NSColor.white])
            let ts = text.size()
            let d = max(16, ts.width + 8)
            let badge = NSRect(x: bounds.maxX - d - 1, y: bounds.maxY - 17, width: d, height: 16)
            NSColor.systemRed.setFill(); NSBezierPath(roundedRect: badge, xRadius: 8, yRadius: 8).fill()
            text.draw(at: NSPoint(x: badge.midX - ts.width / 2, y: badge.midY - ts.height / 2))
        }
    }

    override func mouseDown(with event: NSEvent) {
        if event.modifierFlags.contains(.control) { onRightClick(event); return }
        dragFrom = NSEvent.mouseLocation
        windowFrom = window?.frame.origin
        isDragging = false
    }
    override func mouseDragged(with event: NSEvent) {
        guard let from = dragFrom, let origin = windowFrom, let win = window else { return }
        let now = NSEvent.mouseLocation
        let dx = now.x - from.x, dy = now.y - from.y
        if !isDragging && hypot(dx, dy) < 4 { return }
        isDragging = true
        win.setFrameOrigin(NSPoint(x: origin.x + dx, y: origin.y + dy))
        onMove()
    }
    override func mouseUp(with event: NSEvent) {
        guard dragFrom != nil else { return }
        dragFrom = nil
        if isDragging { isDragging = false; onMoveEnd(); return }
        // A click on the roof closes or opens the office.
        if roofRect.contains(convert(event.locationInWindow, from: nil)) { onRoofClick(); return }
        // A click on the door calls everyone back inside.
        if doorHitRect.contains(convert(event.locationInWindow, from: nil)) { onDoorClick() }
    }
    override func rightMouseDown(with event: NSEvent) { onRightClick(event) }
    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .openHand)
        addCursorRect(doorHitRect, cursor: .pointingHand)
        addCursorRect(roofRect, cursor: .pointingHand)
    }
    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        window?.invalidateCursorRects(for: self)
    }
}

final class OfficePanel: NSPanel {
    let view = OfficeView(frame: .zero)

    init() {
        super.init(contentRect: NSRect(x: 0, y: 0, width: 150, height: 80),
                   styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        level = NSWindow.Level(rawValue: NSWindow.Level.floating.rawValue - 1)   // just behind the bubbles
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        hidesOnDeactivate = false
        contentView = view
    }
    override var canBecomeKey: Bool { false }
}
