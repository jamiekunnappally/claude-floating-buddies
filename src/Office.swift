// The office: a little building the bubbles sit in. Drag the building to move them all at once.
// Drag a bubble out to move it on its own; drop it back on the building to put it back.
import AppKit

enum Office {
    static let pad: CGFloat = 16          // space between the walls and the bubbles (room to grab a wall)
    static let ground: CGFloat = 20       // ground floor with the door, below the bubbles
    static let roof: CGFloat = 24
    static let gap: CGFloat = 8           // between stacked bubbles
    static let minWidth: CGFloat = 130
    static let emptyHeight: CGFloat = 34  // room for one bubble when the office is empty
    static let closedSize = NSSize(width: 96, height: 82)   // closed: a plain little building, bubbles hidden inside
    static let defaultName = "Buddies"
    static let maxNameLength = 24
    static let maxWidth: CGFloat = 640    // how wide you can drag the office
    static let edge: CGFloat = 15         // grab this close to a side wall to resize

    // The sign on the roof. You can rename the office; the sign shows the name in capitals.
    static func sign(_ name: String) -> NSAttributedString {
        NSAttributedString(string: name.uppercased(), attributes: [
            .font: NSFont.systemFont(ofSize: 9, weight: .heavy), .foregroundColor: NSColor.white, .kern: 1.5])
    }
    // Width the building needs so the sign fits on the roof (the roof is 14 points narrower on each side at the top).
    static func signWidth(_ name: String) -> CGFloat { ceil(sign(name).size().width) + 44 }

    // Where the building and each bubble go, given the building's bottom-right corner.
    // pillWidths: each bubble's width when not unfurled, so the building doesn't jump when you hover.
    // Width the open office needs for its bubbles and sign, before you widen it.
    static func autoWidth(pillWidths: [CGFloat], name: String) -> CGFloat {
        max(minWidth, (pillWidths.max() ?? 0) + 2 * pad, signWidth(name))
    }

    // openRight: line the bubbles up on the left wall so they unfurl to the right (for an office on the left of the screen).
    static func layout(anchor: NSPoint, sizes: [NSSize], pillWidths: [CGFloat], closed: Bool = false,
                       name: String = defaultName, widthAtLeast: CGFloat = 0,
                       openRight: Bool = false) -> (office: NSRect, bubbles: [NSRect]) {
        if closed {
            let w = max(closedSize.width, signWidth(name))
            return (NSRect(x: anchor.x - w, y: anchor.y, width: w, height: closedSize.height), [])
        }
        let width = max(autoWidth(pillWidths: pillWidths, name: name), widthAtLeast)
        var y = anchor.y + ground
        var frames: [NSRect] = []
        for s in sizes {
            let x = openRight ? anchor.x - width + pad : anchor.x - pad - s.width
            frames.append(NSRect(x: x, y: y, width: s.width, height: s.height))
            y += s.height + gap
        }
        let inner = sizes.isEmpty ? emptyHeight : y - gap - anchor.y - ground
        let height = ground + inner + pad + roof
        return (NSRect(x: anchor.x - width, y: anchor.y, width: width, height: height), frames)
    }
}

let brick = rgb(0.72, 0.35, 0.27)
let slate = rgb(0.27, 0.33, 0.42)
let glass = rgb(0.86, 0.91, 0.96)

final class OfficeView: NSView {
    var onMove: () -> Void = {}
    var onMoveEnd: () -> Void = {}
    var onRightClick: (NSEvent) -> Void = { _ in }
    var onDoorClick: () -> Void = {}
    var onRoofClick: () -> Void = {}
    // Resizing by a side wall: new width, and where the right wall should be.
    var onResize: (CGFloat, CGFloat) -> Void = { _, _ in }
    var onResizeEnd: () -> Void = {}
    private enum Grab { case move, left, right }
    private var grab = Grab.move { didSet { needsDisplay = true } }
    private var hoverCorner: String?   // "left" or "right": the corner handle under the pointer
    private var frameFrom = NSRect.zero
    // Side walls, and the ground-floor corners beside the door, which bubbles never cover.
    var leftEdge: NSRect { NSRect(x: 0, y: 0, width: Office.edge, height: bounds.height - Office.roof) }
    var rightEdge: NSRect { NSRect(x: bounds.width - Office.edge, y: 0, width: Office.edge, height: bounds.height - Office.roof) }
    var leftCorner: NSRect { NSRect(x: 0, y: 0, width: 34, height: Office.ground) }
    var rightCorner: NSRect { NSRect(x: bounds.width - 34, y: 0, width: 34, height: Office.ground) }
    var name = Office.defaultName { didSet { needsDisplay = true } }
    // "house": brick walls and a pitched roof. "tower": a glass office tower with a flat roof.
    var style = "house" { didSet { if style != oldValue { needsDisplay = true } } }
    var tower: Bool { style == "tower" }
    var trim: NSColor { tower ? slate : brick }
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
        for r in [leftEdge, rightEdge] {
            addTrackingArea(NSTrackingArea(rect: r, options: [.mouseEnteredAndExited, .activeAlways], owner: self, userInfo: ["edge": true]))
        }
        for (r, side) in [(leftCorner, "left"), (rightCorner, "right")] {
            addTrackingArea(NSTrackingArea(rect: r, options: [.mouseEnteredAndExited, .activeAlways], owner: self,
                                           userInfo: ["edge": true, "corner": side]))
        }
    }
    // The cursor only follows cursor rects while this app is active, which it rarely is, so set it on hover too.
    override func mouseEntered(with event: NSEvent) {
        if let side = event.trackingArea?.userInfo?["corner"] as? String { hoverCorner = side; needsDisplay = true }
        if event.trackingArea?.userInfo?["edge"] != nil { if !closed { NSCursor.resizeLeftRight.set() } ; return }
        hoveringDoor = true; updateDoors()
    }
    override func mouseExited(with event: NSEvent) {
        if event.trackingArea?.userInfo?["corner"] != nil { hoverCorner = nil; needsDisplay = true }
        if event.trackingArea?.userInfo?["edge"] != nil {
            let p = convert(event.locationInWindow, from: nil)
            if ![leftEdge, rightEdge, leftCorner, rightCorner].contains(where: { $0.contains(p) }) { NSCursor.arrow.set() }
            return
        }
        hoveringDoor = false; updateDoors()
    }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    private var dragFrom: NSPoint?
    private var windowFrom: NSPoint?

    override func draw(_ dirtyRect: NSRect) {
        let w = bounds.width, h = bounds.height, roof = Office.roof
        // Walls.
        // Clicks pass through fully clear pixels, so give the margin outside the walls a nearly invisible fill.
        NSColor(white: 0, alpha: 0.01).setFill(); bounds.fill()
        let walls = NSRect(x: 4, y: 0.5, width: w - 8, height: h - roof - 0.5)
        let body = NSBezierPath(roundedRect: walls, xRadius: tower ? 2 : 6, yRadius: tower ? 2 : 6)
        if tower {
            // Glass curtain wall: a grid of window panes, with a darker lobby on the ground floor.
            glass.withAlphaComponent(0.93).setFill(); body.fill()
            NSGraphicsContext.saveGraphicsState()
            body.addClip()
            slate.withAlphaComponent(0.18).setFill()
            var x = walls.minX + 12
            while x < walls.maxX { NSRect(x: x, y: walls.minY, width: 1, height: walls.height).fill(); x += 14 }
            var y = walls.minY + Office.ground + 12
            while y < walls.maxY { NSRect(x: walls.minX, y: y, width: walls.width, height: 1).fill(); y += 12 }
            slate.withAlphaComponent(0.22).setFill()
            NSRect(x: walls.minX, y: walls.minY, width: walls.width, height: Office.ground - 1).fill()
            NSGraphicsContext.restoreGraphicsState()
        } else {
            NSColor.windowBackgroundColor.withAlphaComponent(0.88).setFill(); body.fill()
        }
        if highlighted {
            trim.withAlphaComponent(0.15).setFill(); body.fill()
            trim.setStroke(); body.lineWidth = 3; body.stroke()
        } else if tower {
            slate.withAlphaComponent(0.6).setStroke(); body.lineWidth = 1.5; body.stroke()
        } else {
            NSColor.separatorColor.setStroke(); body.lineWidth = 1; body.stroke()
        }
        if tower {
            // Flat roof: a crown band the width of the walls, with a small stepped top and an antenna.
            let crown = NSRect(x: 2, y: h - roof, width: w - 4, height: roof - 6)
            slate.setFill(); NSBezierPath(roundedRect: crown, xRadius: 2, yRadius: 2).fill()
            let step = NSRect(x: w / 2 - 22, y: crown.maxY - 1, width: 44, height: 4)
            slate.setFill(); step.fill()
            NSRect(x: w / 2 - 0.75, y: step.maxY, width: 1.5, height: h - step.maxY).fill()
        } else {
            // Pitched roof, slightly wider than the walls.
            let r = NSBezierPath()
            r.move(to: NSPoint(x: 0, y: h - roof))
            r.line(to: NSPoint(x: w, y: h - roof))
            r.line(to: NSPoint(x: w - 14, y: h - 1))
            r.line(to: NSPoint(x: 14, y: h - 1))
            r.close()
            brick.setFill(); r.fill()
        }
        if closed { drawWindows(walls) } else {
            // Grips on the side walls, to show you can drag them.
            NSColor.tertiaryLabelColor.setFill()
            for x in [walls.minX + 4, walls.maxX - 7] {
                NSBezierPath(roundedRect: NSRect(x: x, y: walls.midY - 11, width: 3, height: 22), xRadius: 1.5, yRadius: 1.5).fill()
            }
            // Resize handles in the bottom corners, on each side of the door.
            let arrow = NSAttributedString(string: "↔", attributes: [
                .font: NSFont.systemFont(ofSize: 11, weight: .bold), .foregroundColor: NSColor.tertiaryLabelColor])
            let asz = arrow.size()
            // Shown only while you hover over a corner, or drag it.
            if hoverCorner == "left" || grab == .left {
                arrow.draw(at: NSPoint(x: walls.minX + 8, y: (Office.ground - asz.height) / 2 + 1))
            }
            if hoverCorner == "right" || grab == .right {
                arrow.draw(at: NSPoint(x: walls.maxX - 8 - asz.width, y: (Office.ground - asz.height) / 2 + 1))
            }
        }
        // Sign.
        let sign = Office.sign(name)
        let ss = sign.size()
        let signBand = tower ? roof - 6 : roof
        sign.draw(at: NSPoint(x: (w - ss.width) / 2, y: h - roof + (signBand - ss.height) / 2))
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
            trim.setFill(); p.fill()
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
        frameFrom = window?.frame ?? .zero
        isDragging = false
        let p = convert(event.locationInWindow, from: nil)
        grab = closed ? .move
            : (leftEdge.contains(p) || leftCorner.contains(p)) ? .left
            : (rightEdge.contains(p) || rightCorner.contains(p)) ? .right : .move
    }
    override func mouseDragged(with event: NSEvent) {
        guard let from = dragFrom, let origin = windowFrom, let win = window else { return }
        let now = NSEvent.mouseLocation
        let dx = now.x - from.x, dy = now.y - from.y
        if grab == .left { onResize(frameFrom.width - dx, frameFrom.maxX); return }
        if grab == .right { onResize(frameFrom.width + dx, frameFrom.maxX + dx); return }
        if !isDragging && hypot(dx, dy) < 4 { return }
        isDragging = true
        win.setFrameOrigin(NSPoint(x: origin.x + dx, y: origin.y + dy))
        onMove()
    }
    override func mouseUp(with event: NSEvent) {
        guard dragFrom != nil else { return }
        dragFrom = nil
        if grab != .move { grab = .move; onResizeEnd(); return }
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
        if !closed {
            for r in [leftEdge, rightEdge, leftCorner, rightCorner] { addCursorRect(r, cursor: .resizeLeftRight) }
        }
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
