// Menu bar badge + floating mascot overlays for Claude Code sessions that are waiting on you.
// Reads ~/.claude/waiting/*.json, written by waiting-hook.sh from Claude Code hooks.
import AppKit

struct Waiting {
    let file: URL
    let project: String
    let kind: String      // input | permission | done
    let message: String
    let ts: Double
    let since: Double     // when this session's entry first appeared; keeps bubble order stable
    let request: String?  // set while a permission request is waiting for Allow/Deny
    let detail: String?   // short summary of what the tool wants to do
    let host: String?     // the desktop app's session id (local_...), if the session runs there
    let stateSince: Double  // when the session entered its current state
    var cwd: String = ""
    var termApp: String? = nil  // terminal sessions: the bundle id of the app they run in
    var questions: [Question] = []  // a question Claude is asking, with its options
    var id: String { file.lastPathComponent }
    var sessionId: String { file.deletingPathExtension().lastPathComponent }
}

// One of Claude's multiple-choice questions, as the hook recorded it.
struct Question: Equatable {
    let text: String
    let header: String
    let options: [String]
}

let claudeOrange = NSColor(srgbRed: 0.851, green: 0.467, blue: 0.341, alpha: 1)

// Sprite colors. Each session gets one and keeps it; the first is Claude orange.
func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> NSColor { NSColor(srgbRed: r, green: g, blue: b, alpha: 1) }
let palette: [(name: String, color: NSColor)] = [
    ("Orange", claudeOrange), ("Blue", rgb(0.33, 0.55, 0.88)), ("Green", rgb(0.35, 0.68, 0.40)),
    ("Purple", rgb(0.60, 0.45, 0.85)), ("Pink", rgb(0.90, 0.45, 0.65)), ("Teal", rgb(0.20, 0.65, 0.68)),
    ("Yellow", rgb(0.88, 0.70, 0.20)), ("Red", rgb(0.85, 0.30, 0.30)), ("Gray", rgb(0.55, 0.58, 0.62)),
    ("Brown", rgb(0.62, 0.45, 0.32)),
]

// Opens the session in the Claude desktop app when we know its id, otherwise just brings Claude forward.
// Desktop sessions open in the Claude app. Terminal sessions bring their terminal app to the front.
func openSession(_ host: String?, app: String? = nil) {
    if let host, host.range(of: "^local_[A-Za-z0-9-]{1,64}$", options: .regularExpression) != nil,
       let url = URL(string: "claude://code/continue?session=\(host)") {
        NSWorkspace.shared.open(url)
    } else if let app, app.range(of: "^[A-Za-z0-9.-]{1,128}$", options: .regularExpression) != nil,
              let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: app) {
        NSWorkspace.shared.openApplication(at: url, configuration: .init())
    } else {
        openClaudeApp()
    }
}

func openClaudeApp() {
    if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.anthropic.claudefordesktop") {
        NSWorkspace.shared.openApplication(at: url, configuration: .init())
    }
}

// MARK: - Pixel mascot

final class MascotView: NSView {
    // X = body, E = eye, . = empty. 13 wide x 10 tall; top rows leave room for a raised hand.
    static let body = [
        "..XXXXXXXX...",
        "XXXEXXXXEXXX.",
        "XXXXXXXXXXXX.",
        "..XXXXXXXX...",
        "..XXXXXXXX...",
        "..X.X..X.X...",
        "..X.X..X.X...",
    ]
    // Resting: arms out at the sides.
    static let resting = [".............", ".............", "..XXXXXXXX..."] + body
    // Working: hunched over a keyboard (K/k = keys), hands tapping alternately.
    static let typingTop = [
        ".............",
        ".............",
        "..XXXXXXXX...",
        "..XEXXXXEX...",
        "..XXXXXXXX...",
        ".XXXXXXXXXX..",
    ]
    static let keyboard = ["KkKkKkKkKkKK.", "KKKKKKKKKKKK.", "............."]
    static let typingA = typingTop + [".XXXXXXXXX..."] + keyboard   // left hand down
    static let typingB = typingTop + ["..XXXXXXXXX.."] + keyboard   // right hand down
    // Hand up: right arm goes up from the elbow; the hand rocks between two frames to wave.
    static let raisedA = ["..........XX.", "...........X.", "..XXXXXXXX.X."] + raisedBody
    static let raisedB = ["...........XX", "...........X.", "..XXXXXXXX.X."] + raisedBody
    static let raisedBody = [
        "..XXXXXXXX...",
        "XXXEXXXXEXXX.",
        "XXXXXXXXXX...",   // right arm stub gone: it's the one in the air
        "..XXXXXXXX...",
        "..XXXXXXXX...",
        "..X.X..X.X...",
        "..X.X..X.X...",
    ]
    static let px: CGFloat = 3
    static let size = NSSize(width: 13 * px, height: 10 * px + 2)

    var phase: CGFloat = 0
    var kind = "input"
    var blink = false
    var color = claudeOrange

    override func draw(_ dirtyRect: NSRect) {
        let px = MascotView.px
        let grid: [String]
        switch kind {
        case "done": grid = MascotView.resting
        case "working": grid = sin(phase * 1.6) > 0 ? MascotView.typingA : MascotView.typingB
        default: grid = sin(phase * 0.6) > 0 ? MascotView.raisedA : MascotView.raisedB
        }
        for (y, row) in grid.enumerated() {
            for (x, c) in row.enumerated() where c != "." {
                switch c {
                case "E": (blink ? color : NSColor.black).setFill()
                case "K": NSColor(white: 0.35, alpha: 1).setFill()
                case "k": NSColor(white: 0.6, alpha: 1).setFill()
                default: color.setFill()
                }
                NSRect(x: CGFloat(x) * px, y: bounds.height - CGFloat(y + 1) * px - 1,
                       width: px, height: px).fill()
            }
        }
    }
}

// MARK: - Thought bubble (shown in the pill while Claude works)

final class ThoughtView: NSView {
    static let size = NSSize(width: 38, height: 26)
    var phase: CGFloat = 0
    var color = claudeOrange

    override func draw(_ dirtyRect: NSRect) {
        let fill = NSColor(white: 0.5, alpha: 0.12), line = NSColor.separatorColor
        // Two small puffs trailing down toward the mascot, then the cloud.
        let puffs = [NSRect(x: 0, y: 1, width: 4, height: 4), NSRect(x: 4, y: 5, width: 6, height: 6)]
        let cloud = NSBezierPath(roundedRect: NSRect(x: 8, y: 8, width: 29, height: 17), xRadius: 8.5, yRadius: 8.5)
        for r in puffs {
            let p = NSBezierPath(ovalIn: r)
            fill.setFill(); p.fill(); line.setStroke(); p.lineWidth = 1; p.stroke()
        }
        fill.setFill(); cloud.fill(); line.setStroke(); cloud.lineWidth = 1; cloud.stroke()
        // Three dots; one at a time lights up in the session's color.
        let active = Int(phase / 5) % 3
        for i in 0..<3 {
            (i == active ? color : NSColor.tertiaryLabelColor).setFill()
            NSBezierPath(ovalIn: NSRect(x: 14 + CGFloat(i) * 6.5, y: 14.5, width: 4, height: 4)).fill()
        }
    }
}

// MARK: - Speech bubble with a check (shown in the pill when Claude is done)

final class SpeechView: NSView {
    static let size = NSSize(width: 34, height: 26)

    override func draw(_ dirtyRect: NSRect) {
        let fill = NSColor(white: 0.5, alpha: 0.12), line = NSColor.separatorColor
        let body = NSRect(x: 7, y: 4, width: 26, height: 20)
        let bubble = NSBezierPath(roundedRect: body, xRadius: 8, yRadius: 8)
        // Tail pointing back toward the mascot, from the bubble's lower-left side.
        let tail = NSBezierPath()
        tail.move(to: NSPoint(x: 9, y: 12))
        tail.line(to: NSPoint(x: 1, y: 5))
        tail.line(to: NSPoint(x: 12, y: 6))
        tail.close()
        line.setStroke()
        bubble.lineWidth = 1; bubble.stroke()
        // Cover the bubble's outline where the tail joins it, then outline the tail's two outer edges.
        NSColor.windowBackgroundColor.setFill(); tail.fill()
        fill.setFill(); bubble.fill(); tail.fill()
        let edge = NSBezierPath()
        edge.move(to: NSPoint(x: 9, y: 12)); edge.line(to: NSPoint(x: 1, y: 5)); edge.line(to: NSPoint(x: 12, y: 6))
        edge.lineWidth = 1; edge.stroke()
        // Green check.
        let check = NSBezierPath()
        check.move(to: NSPoint(x: 14, y: 14.5))
        check.line(to: NSPoint(x: 18, y: 10.5))
        check.line(to: NSPoint(x: 26, y: 18.5))
        check.lineWidth = 2.5
        check.lineCapStyle = .round
        check.lineJoinStyle = .round
        NSColor.systemGreen.setStroke()
        check.stroke()
    }
}

// MARK: - One floating agent bubble

final class AgentView: NSView {
    static let plainHeight: CGFloat = 56
    static let buttonsHeight: CGFloat = 90

    let mascot = MascotView(frame: NSRect(origin: .zero, size: MascotView.size))
    let title = NSTextField(labelWithString: "")
    let status = NSTextField(labelWithString: "")
    let body = NSTextField(labelWithString: "")
    let close = NSButton(title: "×", target: nil, action: nil)
    let allow = NSButton(title: "Allow", target: nil, action: nil)
    let deny = NSButton(title: "Deny", target: nil, action: nil)
    var kind = "input" {
        didSet {
            mascot.kind = kind
            applyTint()
        }
    }
    var tint = claudeOrange { didSet { applyTint() } }
    let thought = ThoughtView(frame: NSRect(origin: .zero, size: ThoughtView.size))
    let speech = SpeechView(frame: NSRect(origin: .zero, size: SpeechView.size))
    func applyTint() {
        mascot.color = tint
        mascot.needsDisplay = true
        thought.color = tint
        thought.needsDisplay = true
        status.textColor = (kind == "done" || kind == "working") ? .secondaryLabelColor : tint
        allow.bezelColor = tint
        needsDisplay = true
    }
    var onRightClick: (NSEvent) -> Void = { _ in }
    var request: String?            // permission request this bubble can answer
    var host: String?               // desktop session to open on click
    var termApp: String?            // or, for a terminal session, the app to bring to the front
    var folder = "session"          // the session's folder name, for renaming
    var onClick: () -> Void = {}
    var onClose: () -> Void = {}
    var onDecision: (String) -> Void = { _ in }
    // Questions: one button per option, one question at a time. Plans: Approve plan / Keep planning (the allow/deny buttons).
    var onAnswers: ([String: String]) -> Void = { _ in }
    var questions: [Question] = [] { didSet { if questions != oldValue { qIndex = 0; collected = [:]; rebuildOptions() } } }
    private var qIndex = 0
    private var collected: [String: String] = [:]
    private var optionButtons: [NSButton] = []
    var asking: Bool { request != nil && kind == "question" && qIndex < questions.count }
    var showButtons: Bool { request != nil && (kind == "permission" || kind == "plan") }

    override init(frame: NSRect) {
        super.init(frame: frame)
        addSubview(mascot)
        addSubview(thought)
        addSubview(speech)

        title.font = .boldSystemFont(ofSize: 12)
        title.lineBreakMode = .byTruncatingTail     // very long titles keep their start (the name), cut at the end
        addSubview(title)

        status.font = .systemFont(ofSize: 11, weight: .semibold)
        status.alignment = .right
        addSubview(status)

        body.font = .systemFont(ofSize: 11)
        body.textColor = .secondaryLabelColor
        body.lineBreakMode = .byTruncatingTail
        addSubview(body)

        close.isBordered = false
        close.font = .systemFont(ofSize: 13)
        close.contentTintColor = .tertiaryLabelColor
        close.target = self
        close.action = #selector(closeTapped)
        addSubview(close)

        for (b, sel) in [(allow, #selector(allowTapped)), (deny, #selector(denyTapped))] {
            b.bezelStyle = .rounded
            b.controlSize = .small
            b.font = .systemFont(ofSize: 11, weight: .medium)
            b.target = self
            b.action = sel
            addSubview(b)
        }
        allow.keyEquivalent = ""
    }
    required init?(coder: NSCoder) { fatalError() }

    override func layout() {
        super.layout()
        let w = bounds.width, h = bounds.height
        status.sizeToFit()
        let sw = status.frame.width
        for v in [title, body, close] as [NSView] { v.isHidden = !expanded }
        for b in optionButtons { b.isHidden = !expanded || !asking }
        let thinking = !expanded && kind == "working"
        let finished = !expanded && kind == "done"
        thought.isHidden = !thinking
        speech.isHidden = !finished
        status.isHidden = thinking || finished
        if !expanded && wide {
            // Wide pill (in a widened office): mascot, then the name and message, then the status or icon at the right.
            title.isHidden = false; body.isHidden = false
            mascot.frame.origin = NSPoint(x: 9, y: (h - MascotView.size.height) / 2)
            var right = w - 14
            if thinking { thought.frame.origin = NSPoint(x: w - 12 - ThoughtView.size.width, y: (h - ThoughtView.size.height) / 2 + 3); right = thought.frame.minX }
            else if finished { speech.frame.origin = NSPoint(x: w - 12 - SpeechView.size.width, y: (h - SpeechView.size.height) / 2 + 2); right = speech.frame.minX }
            else { status.frame = NSRect(x: w - 14 - sw, y: (h - 16) / 2, width: sw, height: 16); right = status.frame.minX }
            title.frame = NSRect(x: 54, y: h / 2 + 1, width: max(0, right - 8 - 54), height: 16)
            body.frame = NSRect(x: 54, y: h / 2 - 16, width: max(0, right - 8 - 54), height: 15)
            allow.isHidden = true; deny.isHidden = true
            return
        }
        if !expanded {
            // Pill: the mascot and its status, or a thought bubble while Claude works.
            mascot.frame.origin = NSPoint(x: 9, y: (h - MascotView.size.height) / 2)
            status.frame = NSRect(x: 54, y: (h - 16) / 2, width: sw, height: 16)
            thought.frame.origin = NSPoint(x: 50, y: (h - ThoughtView.size.height) / 2 + 3)
            speech.frame.origin = NSPoint(x: 50, y: (h - SpeechView.size.height) / 2 + 2)
            allow.isHidden = true; deny.isHidden = true
            return
        }
        mascot.frame.origin = NSPoint(x: 9, y: h - AgentView.plainHeight / 2 - MascotView.size.height / 2)
        status.frame = NSRect(x: w - 26 - sw, y: h - 26, width: sw, height: 16)
        title.frame = NSRect(x: 56, y: h - 26, width: w - 26 - sw - 6 - 56, height: 16)
        body.frame = NSRect(x: 56, y: h - 45, width: w - 66, height: 15)
        close.frame = NSRect(x: w - 22, y: h - 22, width: 16, height: 16)
        allow.isHidden = !showButtons
        deny.isHidden = !showButtons
        let bw: CGFloat = kind == "plan" ? 110 : 72
        deny.frame = NSRect(x: w - 12 - bw, y: 10, width: bw, height: 24)
        allow.frame = NSRect(x: w - 12 - bw - 8 - bw, y: 10, width: bw, height: 24)
        // A question: its text (up to three lines) under the title, then a button per option.
        body.maximumNumberOfLines = asking ? 3 : 1
        body.lineBreakMode = asking ? .byWordWrapping : .byTruncatingTail
        if asking {
            let bh = questionTextHeight(width: w - 66)
            body.frame = NSRect(x: 56, y: h - 34 - bh, width: w - 66, height: bh)
            var y = body.frame.minY - 8 - 24
            for b in optionButtons {
                b.isHidden = false
                b.frame = NSRect(x: 56, y: y, width: w - 56 - 12, height: 24)
                y -= 24 + 6
            }
        } else {
            optionButtons.forEach { $0.isHidden = true }
        }
    }

    // Height of the question text, wrapped to the bubble's width, up to three lines.
    func questionTextHeight(width: CGFloat) -> CGFloat {
        let font = body.font ?? .systemFont(ofSize: 12)
        let r = (body.stringValue as NSString).boundingRect(with: NSSize(width: width - 4, height: 1000),
                                                             options: [.usesLineFragmentOrigin], attributes: [.font: font])
        let line = ceil(font.ascender - font.descender + font.leading)
        return min(ceil(r.height), 3 * line) + 2
    }

    func rebuildOptions() {
        optionButtons.forEach { $0.removeFromSuperview() }
        optionButtons = []
        guard qIndex < questions.count else { return }
        let q = questions[qIndex]
        body.stringValue = q.text
        status.stringValue = questions.count > 1 ? "Question \(qIndex + 1) of \(questions.count)" : "Question"
        for (i, label) in q.options.enumerated() {
            let b = NSButton(title: label, target: self, action: #selector(optionTapped(_:)))
            b.bezelStyle = .rounded
            b.controlSize = .small
            b.font = .systemFont(ofSize: 11, weight: .medium)
            b.tag = i
            b.lineBreakMode = .byTruncatingTail
            b.toolTip = label
            b.isHidden = !expanded
            addSubview(b)
            optionButtons.append(b)
        }
        needsLayout = true
    }

    @objc func optionTapped(_ sender: NSButton) {
        guard qIndex < questions.count else { return }
        let q = questions[qIndex]
        collected[q.text] = q.options[sender.tag]
        qIndex += 1
        if qIndex < questions.count {
            rebuildOptions()
            onResize()
        } else {
            optionButtons.forEach { $0.isEnabled = false }
            body.stringValue = "Answered \"\(q.options[sender.tag])\", sending to Claude…"
            onAnswers(collected)
        }
    }
    var onResize: () -> Void = {}

    func resetButtons() {
        allow.isEnabled = true; deny.isEnabled = true
        allow.title = kind == "plan" ? "Approve plan" : "Allow"
        deny.title = kind == "plan" ? "Keep planning" : "Deny"
    }

    // Size this bubble wants: a small pill, or the full card while hovered.
    static let pillHeight: CGFloat = 44
    // Set by the office when you widen it: the pill stretches to this width and shows the name and message.
    var stretchTo: CGFloat? { didSet { if stretchTo != oldValue { needsLayout = true } } }
    var wide: Bool { (stretchTo ?? 0) > naturalPillSize.width + 40 }
    var pillSize: NSSize {
        let n = naturalPillSize
        return NSSize(width: max(n.width, stretchTo ?? 0), height: n.height)
    }
    var naturalPillSize: NSSize {
        if kind == "working" { return NSSize(width: 50 + ThoughtView.size.width + 12, height: AgentView.pillHeight) }
        if kind == "done" { return NSSize(width: 50 + SpeechView.size.width + 12, height: AgentView.pillHeight) }
        let sw = status.attributedStringValue.size().width
        return NSSize(width: ceil(54 + sw + 16), height: AgentView.pillHeight)
    }
    var wantedSize: NSSize {
        if !expanded { return pillSize }
        // Wide enough for the whole title, from 340 up to 480 points. Longer titles are cut at the end.
        let need = 56 + ceil(title.attributedStringValue.size().width) + 6 + ceil(status.attributedStringValue.size().width) + 26
        let width = max(min(AgentPanel.maxWidth, max(AgentPanel.width, need)), stretchTo ?? 0)
        if asking {
            let text = questionTextHeight(width: width - 66)
            let n = CGFloat(optionButtons.count)
            return NSSize(width: width, height: 34 + text + 8 + n * 24 + max(0, n - 1) * 6 + 12)
        }
        return NSSize(width: width, height: showButtons ? AgentView.buttonsHeight : AgentView.plainHeight)
    }

    // Unfurl on hover. Collapsing waits a moment so the bubble doesn't flicker as it resizes.
    var expanded = false
    var onHover: (Bool) -> Void = { _ in }
    var collapseWork: DispatchWorkItem?
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                       owner: self, userInfo: nil))
    }
    override func mouseEntered(with event: NSEvent) {
        collapseWork?.cancel()
        if !expanded { onHover(true) }
    }
    override func mouseExited(with event: NSEvent) {
        let work = DispatchWorkItem { [weak self] in self?.onHover(false) }
        collapseWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: work)
    }

    override func draw(_ dirtyRect: NSRect) {
        let r = bounds.insetBy(dx: 1, dy: 1)
        let radius = min(14, r.height / 2)
        let path = NSBezierPath(roundedRect: r, xRadius: radius, yRadius: radius)
        NSColor.windowBackgroundColor.withAlphaComponent(0.97).setFill()
        path.fill()
        let calm = kind == "done" || kind == "working"
        (calm ? NSColor.separatorColor : tint).setStroke()
        path.lineWidth = calm ? 1 : 2
        path.stroke()
    }

    // Buttons get their clicks; everywhere else counts as "open Claude".
    override func hitTest(_ point: NSPoint) -> NSView? {
        let local = convert(point, from: superview)
        for b in [close, allow, deny] + optionButtons where !b.isHidden && b.frame.contains(local) { return b }
        return bounds.contains(local) ? self : nil
    }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    // Drag to move the bubble; a click without moving opens the session.
    var onDragEnd: () -> Void = {}
    var onDragMove: () -> Void = {}
    var isDragging = false
    private var dragFrom: NSPoint?
    private var windowFrom: NSPoint?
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
        if !isDragging && hypot(dx, dy) < 4 { return }   // small wobbles still count as a click
        isDragging = true
        win.setFrameOrigin(NSPoint(x: origin.x + dx, y: origin.y + dy))
        onDragMove()
    }
    override func mouseUp(with event: NSEvent) {
        guard dragFrom != nil else { return }
        dragFrom = nil
        if isDragging { isDragging = false; onDragEnd() } else { onClick() }
    }
    override func rightMouseDown(with event: NSEvent) { onRightClick(event) }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .openHand) }
    @objc func closeTapped() { onClose() }
    @objc func allowTapped() { decide("allow") }
    @objc func denyTapped() { decide("deny") }
    func decide(_ d: String) {
        allow.isEnabled = false; deny.isEnabled = false
        if kind == "plan" {
            body.stringValue = d == "allow" ? "Plan approved, sending to Claude…" : "Keeping on planning, sending to Claude…"
            onDecision(d == "allow" ? "approve" : "keep")
        } else {
            body.stringValue = d == "allow" ? "Allowed, sending to Claude…" : "Denied, sending to Claude…"
            onDecision(d)
        }
    }
}

final class AgentPanel: NSPanel {
    static let width: CGFloat = 340
    static let maxWidth: CGFloat = 480
    let view: AgentView

    init() {
        let frame = NSRect(x: 0, y: 0, width: AgentPanel.width, height: AgentView.plainHeight)
        view = AgentView(frame: frame)
        super.init(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        isMovableByWindowBackground = false
        hidesOnDeactivate = false
        contentView = view
    }
    override var canBecomeKey: Bool { false }

    var wantedSize: NSSize { view.wantedSize }
}

// MARK: - App

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    // CLAUDE_WAITING_DIR is only for testing with sample data.
    let dir = ProcessInfo.processInfo.environment["CLAUDE_WAITING_DIR"].map { URL(fileURLWithPath: $0) }
        ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude/waiting")
    var lastCount = -1
    var panels: [String: AgentPanel] = [:]
    var order: [String] = []
    var tick: CGFloat = 0
    var overlaysOn: Bool {
        get { UserDefaults.standard.object(forKey: "overlays") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "overlays") }
    }

    func applicationDidFinishLaunching(_ n: Notification) {
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        pruneHistory(dir)
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
        refresh()
        Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in self?.refresh() }
        Timer.scheduledTimer(withTimeInterval: 1.0 / 20, repeats: true) { [weak self] _ in self?.animate() }
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                               object: nil, queue: .main) { [weak self] _ in self?.layoutPanels() }
    }

    func load() -> [Waiting] {
        let files = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
        let now = Date().timeIntervalSince1970
        var out: [Waiting] = []
        for f in files where f.pathExtension == "json" {
            guard let data = try? Data(contentsOf: f),
                  let j = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { continue }
            let ts = (j["ts"] as? Double) ?? 0
            if now - ts > 12 * 3600 { try? FileManager.default.removeItem(at: f); continue } // stale
            let cwd = (j["cwd"] as? String) ?? ""
            out.append(Waiting(file: f,
                               project: cwd.isEmpty ? "session" : (cwd as NSString).lastPathComponent,
                               kind: (j["kind"] as? String) ?? "input",
                               message: (j["message"] as? String) ?? "",
                               ts: ts,
                               since: (j["since"] as? Double) ?? ts,
                               request: j["request"] as? String,
                               detail: j["detail"] as? String,
                               host: j["host_session"] as? String,
                               stateSince: (j["state_since"] as? Double) ?? ts,
                               cwd: cwd,
                               termApp: j["term_app"] as? String,
                               questions: ((j["questions"] as? [[String: Any]]) ?? []).compactMap { q in
                                   guard let text = q["question"] as? String, let opts = q["options"] as? [String], !opts.isEmpty
                                   else { return nil }
                                   return Question(text: text, header: (q["header"] as? String) ?? "", options: Array(opts.prefix(4)))
                               }))
        }
        return out.sorted { $0.since < $1.since }
    }

    var workingOn: Bool {
        get { UserDefaults.standard.object(forKey: "working") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "working") }
    }

    func refresh() {
        let w = load()
        updateBadge(w.filter { $0.kind != "working" })   // badge counts only sessions that need you
        updatePanels(overlaysOn ? w.filter { workingOn || $0.kind != "working" } : [])
    }

    func updateBadge(_ w: [Waiting]) {
        guard w.count != lastCount, let button = item.button else { return }
        lastCount = w.count
        let needsInput = w.contains { $0.kind != "done" }
        let symbol = w.isEmpty ? "sparkle" : (needsInput ? "exclamationmark.bubble.fill" : "checkmark.bubble.fill")
        let img = NSImage(systemSymbolName: symbol, accessibilityDescription: "Claude sessions waiting")
        img?.isTemplate = true
        button.image = img
        button.imagePosition = .imageLeading
        button.title = w.isEmpty ? "" : " \(w.count)"
        button.contentTintColor = needsInput ? .systemOrange : nil
    }

    // MARK: overlays

    func updatePanels(_ w: [Waiting]) {
        let ids = Set(w.map(\.id))
        var changed = false
        for (id, p) in panels where !ids.contains(id) {
            p.orderOut(nil); panels[id] = nil; changed = true
        }
        for s in w {
            let p: AgentPanel
            if let existing = panels[s.id] { p = existing } else {
                p = AgentPanel()
                let file = s.file
                let clickSession = s.sessionId
                p.view.onClick = { [weak self, weak p] in
                    // A question or plan waiting in the bubble: let it go, so Claude shows it in the app right away.
                    if let self, let p, let req = p.view.request, p.view.kind == "question" || p.view.kind == "plan" {
                        self.answer(session: clickSession, request: req, decision: "app")
                    }
                    openSession(p?.view.host, app: p?.view.termApp)
                }
                p.view.onClose = { [weak self] in try? FileManager.default.removeItem(at: file); self?.refresh() }
                let sid = s.sessionId
                p.view.onDecision = { [weak self, weak p] d in
                    guard let self, let req = p?.view.request else { return }
                    self.answer(session: sid, request: req, decision: d)
                }
                p.view.onAnswers = { [weak self, weak p] answers in
                    guard let self, let req = p?.view.request else { return }
                    self.answer(session: sid, request: req, decision: "answer", answers: answers)
                }
                p.view.onResize = { [weak self] in self?.layoutPanels() }
                p.view.tint = palette[colorIndex(for: sid)].color
                p.view.onRightClick = { [weak self, weak p] event in
                    guard let self, let p else { return }
                    self.showBubbleMenu(for: sid, event: event, in: p.view)
                }
                p.view.onDragEnd = { [weak self, weak p] in
                    guard let self, let f = p?.frame else { return }
                    var pins = self.pins
                    self.office.view.highlighted = false
                    if self.overOffice(f) {
                        pins[sid] = nil            // dropped on the office: back inside
                    } else {
                        // Remember the corner nearest the screen edge, so the bubble unfurls toward the middle:
                        // on the left half, its bottom-left corner [x, y, 1]; on the right half, its bottom-right corner [x, y].
                        let a = self.area(at: NSPoint(x: f.midX, y: f.midY), fallback: NSScreen.main ?? NSScreen.screens[0])
                        pins[sid] = f.midX < a.midX ? [f.minX, f.minY, 1] : [f.maxX, f.minY]
                    }
                    if pins.count > 500 { pins = pins.filter { k, _ in self.panels.keys.contains("\(k).json") } }
                    self.pins = pins
                    self.layoutPanels()
                }
                p.view.onDragMove = { [weak self, weak p] in
                    guard let self, let f = p?.frame else { return }
                    self.office.view.highlighted = self.overOffice(f)
                }
                p.view.onHover = { [weak self, weak p] on in
                    p?.view.expanded = on
                    p?.view.needsLayout = true
                    self?.layoutPanels()
                }
                panels[s.id] = p
                changed = true
            }
            let label = ["done": "Done", "permission": "Needs permission", "working": "Working",
                         "question": "Question", "plan": "Plan to review"][s.kind] ?? "Needs you"
            p.view.title.stringValue = displayName(session: s.sessionId, project: s.project)
            p.view.host = s.host
            p.view.termApp = s.termApp
            p.view.folder = s.project
            if p.view.status.stringValue != label && !(s.kind == "question" && p.view.asking) { p.view.status.stringValue = label; p.view.needsLayout = true; changed = true }
            let newRequest = ["permission", "question", "plan"].contains(s.kind) ? s.request : nil
            if p.view.request != newRequest || p.view.kind != s.kind {
                let before = p.wantedSize
                p.view.request = newRequest
                p.view.kind = s.kind
                p.view.resetButtons()
                // Only overwrite the text when the state changes, so "sending…" stays until the hook answers.
                p.view.body.stringValue = s.message
                p.view.questions = s.kind == "question" ? s.questions : []
                p.view.needsLayout = true
                if p.wantedSize != before { changed = true }
            }
            if p.view.allow.isEnabled && p.view.kind != "question" {
                if let tool = s.message.components(separatedBy: "use ").last, s.kind == "permission", let d = s.detail {
                    p.view.body.stringValue = "\(tool): \(d)"
                } else {
                    p.view.body.stringValue = s.message
                }
            }
        }
        if changed { order = w.map(\.id); layoutPanels() }
    }

    // MARK: colors

    var colorMap: [String: Int] {
        get { UserDefaults.standard.dictionary(forKey: "colors") as? [String: Int] ?? [:] }
        set { UserDefaults.standard.set(newValue, forKey: "colors") }
    }

    func colorIndex(for session: String) -> Int {
        if let i = colorMap[session], palette.indices.contains(i) { return i }
        // New session: the color used least by the bubbles on screen, earliest in the list on ties.
        let inUse = panels.keys.compactMap { colorMap[($0 as NSString).deletingPathExtension] }
        let pick = palette.indices.min { a, b in
            let ca = inUse.filter { $0 == a }.count, cb = inUse.filter { $0 == b }.count
            return ca != cb ? ca < cb : a < b
        } ?? 0
        var m = colorMap
        m[session] = pick
        if m.count > 500 { m = m.filter { k, _ in panels.keys.contains("\(k).json") || k == session } }
        colorMap = m
        return pick
    }

    func showBubbleMenu(for session: String, event: NSEvent, in view: NSView) {
        let menu = NSMenu()
        let project = panels["\(session).json"].map { ($0.view.folder) } ?? "session"
        let rename = NSMenuItem(title: "Rename…", action: #selector(renameBuddy(_:)), keyEquivalent: "")
        rename.target = self
        rename.representedObject = [session, project]
        menu.addItem(rename)
        menu.addItem(.separator())
        let current = colorIndex(for: session)
        for (i, c) in palette.enumerated() {
            let mi = NSMenuItem(title: c.name, action: #selector(pickColor(_:)), keyEquivalent: "")
            mi.target = self
            mi.representedObject = [session, i] as [Any]
            mi.state = i == current ? .on : .off
            let sw = NSImage(size: NSSize(width: 12, height: 12), flipped: false) { r in
                c.color.setFill(); NSBezierPath(ovalIn: r).fill(); return true
            }
            mi.image = sw
            menu.addItem(mi)
        }
        if pins[session] != nil {
            menu.addItem(.separator())
            let back = NSMenuItem(title: "Put back in the office", action: #selector(unpin(_:)), keyEquivalent: "")
            back.target = self
            back.representedObject = session
            menu.addItem(back)
        }
        NSMenu.popUpContextMenu(menu, with: event, for: view)
    }

    // MARK: positions

    // Bubbles you've taken out of the office: session id -> [x, y] of the bubble's bottom-right corner.
    var pins: [String: [Double]] {
        get { UserDefaults.standard.dictionary(forKey: "pins") as? [String: [Double]] ?? [:] }
        set { UserDefaults.standard.set(newValue, forKey: "pins") }
    }

    @objc func unpin(_ sender: NSMenuItem) {
        guard let session = sender.representedObject as? String else { return }
        var p = pins; p[session] = nil; pins = p
        layoutPanels()
    }

    @objc func unpinAll() { pins = [:]; layoutPanels() }

    // Always shown; greyed out when every agent on screen is already in the office.
    func allInOfficeItem() -> NSMenuItem {
        let pins = self.pins
        let anyOut = panels.keys.contains { pins[($0 as NSString).deletingPathExtension] != nil }
        let item = NSMenuItem(title: "Put all buddies in the office", action: #selector(unpinAll), keyEquivalent: "")
        item.target = self
        item.isEnabled = anyOut
        if !anyOut { item.action = nil }
        return item
    }

    @objc func pickColor(_ sender: NSMenuItem) {
        guard let info = sender.representedObject as? [Any], let session = info[0] as? String, let i = info[1] as? Int else { return }
        var m = colorMap
        m[session] = i
        colorMap = m
        if let p = panels["\(session).json"] { p.view.tint = palette[i].color }
    }

    func answer(session: String, request: String, decision: String, answers: [String: String]? = nil) {
        let url = dir.appendingPathComponent("\(session).answer")
        var obj: [String: Any] = ["request": request, "decision": decision]
        if let answers { obj["answers"] = answers }
        let data = try? JSONSerialization.data(withJSONObject: obj)
        try? data?.write(to: url, options: .atomic)
    }

    // MARK: office

    // The office's bottom-right corner, once you've moved it. Before that it sits in the bottom-right of the main display.
    var officeAnchor: NSPoint? {
        get { (UserDefaults.standard.array(forKey: "office") as? [Double]).flatMap { $0.count == 2 ? NSPoint(x: $0[0], y: $0[1]) : nil } }
        set { UserDefaults.standard.set(newValue.map { [Double($0.x), Double($0.y)] }, forKey: "office") }
    }

    lazy var office: OfficePanel = {
        let o = OfficePanel()
        o.view.onMove = { [weak self] in self?.layoutPanels(animated: false) }
        o.view.onDoorClick = { [weak self] in self?.unpinAll() }
        o.view.onRoofClick = { [weak self] in self?.toggleOffice() }
        o.view.onResize = { [weak self] width, right in
            self?.resizing = (width, right)
            self?.layoutPanels(animated: false)
        }
        o.view.onResizeEnd = { [weak self, weak o] in
            guard let self, let o else { return }
            self.resizing = nil
            // Remember the width, unless you dragged it back to (about) its normal size.
            let auto = Office.autoWidth(pillWidths: self.panels.filter { k, _ in
                self.pins[(k as NSString).deletingPathExtension] == nil }.map { $0.value.view.naturalPillSize.width }, name: self.officeName)
            self.officeWidth = o.frame.width > auto + 8 ? o.frame.width : nil
            self.officeAnchor = NSPoint(x: o.frame.maxX, y: o.frame.minY)
            self.layoutPanels()
        }
        o.view.onMoveEnd = { [weak self, weak o] in
            guard let self, let f = o?.frame else { return }
            self.officeAnchor = NSPoint(x: f.maxX, y: f.minY)
            self.layoutPanels()
        }
        o.view.onRightClick = { [weak self, weak o] event in
            guard let self, let o else { return }
            let menu = NSMenu()
            let back = NSMenuItem(title: "Send the office home", action: #selector(self.resetOffice), keyEquivalent: "")
            back.target = self
            back.isEnabled = self.officeAnchor != nil
            menu.autoenablesItems = false
            menu.addItem(back)
            menu.addItem(self.homeMenuItem())
            menu.addItem(self.allInOfficeItem())
            if self.officeWidth != nil {
                let narrow = NSMenuItem(title: "Make the office narrow again", action: #selector(self.resetOfficeWidth), keyEquivalent: "")
                narrow.target = self
                menu.addItem(narrow)
            }
            menu.addItem(.separator())
            let look = NSMenuItem(title: "Building", action: nil, keyEquivalent: "")
            let sub = NSMenu()
            for (title, value) in [("House", "house"), ("Office tower", "tower")] {
                let item = NSMenuItem(title: title, action: #selector(self.pickOfficeStyle(_:)), keyEquivalent: "")
                item.target = self
                item.representedObject = value
                item.state = self.officeStyle == value ? .on : .off
                sub.addItem(item)
            }
            look.submenu = sub
            menu.addItem(look)
            let rename = NSMenuItem(title: "Rename the office…", action: #selector(self.renameOffice), keyEquivalent: "")
            rename.target = self
            menu.addItem(rename)
            NSMenu.popUpContextMenu(menu, with: event, for: o.view)
        }
        return o
    }()

    @objc func resetOffice() { officeAnchor = nil; layoutPanels() }

    // The office's home: a corner of the main display. New installs start bottom right.
    static let homeCorners = [("Bottom right", "bottom-right"), ("Bottom left", "bottom-left"),
                              ("Top right", "top-right"), ("Top left", "top-left")]
    var officeHome: String {
        get { let v = UserDefaults.standard.string(forKey: "officeHome") ?? ""
              return AppDelegate.homeCorners.contains { $0.1 == v } ? v : "bottom-right" }
        set { UserDefaults.standard.set(newValue, forKey: "officeHome") }
    }
    // The main display (the one with the menu bar), minus the menu bar and Dock.
    var homeArea: NSRect { (NSScreen.screens.first ?? NSScreen.main)?.visibleFrame ?? .zero }

    func homeMenuItem() -> NSMenuItem {
        let item = NSMenuItem(title: "Home corner", action: nil, keyEquivalent: "")
        let sub = NSMenu()
        for (title, value) in AppDelegate.homeCorners {
            let c = NSMenuItem(title: title, action: #selector(pickHome(_:)), keyEquivalent: "")
            c.target = self
            c.representedObject = value
            c.state = officeHome == value ? .on : .off
            sub.addItem(c)
        }
        item.submenu = sub
        return item
    }
    // Picking a corner also sends the office there.
    @objc func pickHome(_ sender: NSMenuItem) {
        guard let value = sender.representedObject as? String else { return }
        officeHome = value
        officeAnchor = nil
        layoutPanels()
    }

    // Closed office: the buddies inside are hidden, and the building shows a window for each.
    var officeClosed: Bool {
        get { UserDefaults.standard.bool(forKey: "officeClosed") }
        set { UserDefaults.standard.set(newValue, forKey: "officeClosed") }
    }
    @objc func toggleOffice() { officeClosed.toggle(); layoutPanels() }

    // How wide you've dragged the office, if you have. While dragging, `resizing` holds the live size.
    var resizing: (width: CGFloat, right: CGFloat)?
    var officeWidth: CGFloat? {
        get { (UserDefaults.standard.object(forKey: "officeWidth") as? Double).map { CGFloat($0) } }
        set { UserDefaults.standard.set(newValue.map { Double($0) }, forKey: "officeWidth") }
    }
    @objc func resetOfficeWidth() { officeWidth = nil; layoutPanels() }

    // How the office looks: "house" or "tower".
    var officeStyle: String {
        get { UserDefaults.standard.string(forKey: "officeStyle") == "tower" ? "tower" : "house" }
        set { UserDefaults.standard.set(newValue, forKey: "officeStyle") }
    }
    @objc func pickOfficeStyle(_ sender: NSMenuItem) {
        guard let value = sender.representedObject as? String else { return }
        officeStyle = value
        layoutPanels()
    }

    var officeName: String {
        get { UserDefaults.standard.string(forKey: "officeName") ?? Office.defaultName }
        set { UserDefaults.standard.set(newValue, forKey: "officeName") }
    }

    // Asks for a name. Returns nil on Cancel, or the trimmed name (possibly empty), at most 24 characters.
    func askForName(title: String, info: String, current: String, placeholder: String) -> String? {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = info
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 240, height: 24))
        field.stringValue = current
        field.placeholderString = placeholder
        alert.accessoryView = field
        alert.addButton(withTitle: "Rename")
        alert.addButton(withTitle: "Cancel")
        alert.window.initialFirstResponder = field
        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertFirstButtonReturn else { return nil }
        return String(field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines).prefix(Office.maxNameLength))
    }

    @objc func renameOffice() {
        guard let name = askForName(title: "Rename the office",
                                    info: "This name goes on the sign. Leave it empty to go back to \"\(Office.defaultName)\".",
                                    current: officeName, placeholder: Office.defaultName) else { return }
        officeName = name.isEmpty ? Office.defaultName : name
        layoutPanels()
    }

    // MARK: buddy names

    // Names you've given buddies: session id -> name. Like colors, a name lasts as long as the session.
    var buddyNames: [String: String] {
        get { UserDefaults.standard.dictionary(forKey: "names") as? [String: String] ?? [:] }
        set { UserDefaults.standard.set(newValue, forKey: "names") }
    }

    // "Name · folder" for a named buddy, otherwise just the folder.
    func displayName(session: String, project: String) -> String {
        guard let n = buddyNames[session], !n.isEmpty else { return project }
        return "\(n) · \(project)"
    }

    @objc func renameBuddy(_ sender: NSMenuItem) {
        guard let info = sender.representedObject as? [String], info.count == 2 else { return }
        let (session, project) = (info[0], info[1])
        guard let name = askForName(title: "Rename this buddy",
                                    info: "Shown with the folder name (\(project)) when you hover. Leave it empty to remove the name.",
                                    current: buddyNames[session] ?? "", placeholder: project) else { return }
        var names = buddyNames
        names[session] = name.isEmpty ? nil : name
        if names.count > 500 { names = names.filter { k, _ in panels.keys.contains("\(k).json") } }
        buddyNames = names
        refresh()
    }

    // A dragged bubble counts as dropped on the office if any part of it touches the building, or comes within 30 points.
    func overOffice(_ bubble: NSRect) -> Bool {
        office.isVisible && office.frame.insetBy(dx: -30, dy: -30).intersects(bubble)
    }

    func area(at point: NSPoint, fallback: NSScreen) -> NSRect {
        (NSScreen.screens.first { $0.frame.insetBy(dx: -1, dy: -1).contains(point) } ?? fallback).visibleFrame
    }

    func layoutPanels(animated: Bool = true) {
        guard let screen = NSScreen.main else { return }
        let pins = self.pins
        let ids = order.filter { panels[$0] != nil }
        let isOut = { (id: String) in (pins[(id as NSString).deletingPathExtension]?.count ?? 0) >= 2 }
        let inside = ids.filter { !isOut($0) }

        // The office and the bubbles sitting in it.
        if ids.isEmpty {
            office.orderOut(nil)
        } else {
            let closed = officeClosed
            let name = officeName
            // Width: what the bubbles and sign need, or wider if you've dragged the office wider.
            let auto = Office.autoWidth(pillWidths: inside.map { panels[$0]!.view.naturalPillSize.width }, name: name)
            let chosen = resizing?.width ?? officeWidth
            let officeW = max(auto, min(Office.maxWidth, chosen ?? 0))
            for id in ids {
                panels[id]!.view.stretchTo = (!closed && chosen != nil && !isOut(id)) ? officeW - 2 * Office.pad : nil
            }
            let sizes = inside.map { panels[$0]!.wantedSize }
            let pills = inside.map { panels[$0]!.view.pillSize.width }
            var anchor: NSPoint
            if let r = resizing {
                anchor = NSPoint(x: r.right, y: office.frame.minY)
            } else if office.view.isDragging {
                anchor = NSPoint(x: office.frame.maxX, y: office.frame.minY)
            } else {
                anchor = officeAnchor ?? NSPoint(x: homeArea.maxX - 16, y: homeArea.minY + 16)
            }
            let atHome = officeAnchor == nil && resizing == nil && !office.view.isDragging
            office.view.closed = closed
            office.view.name = name
            office.view.style = officeStyle
            office.view.windowColors = inside.map { panels[$0]!.view.tint }
            office.view.needsYou = inside.filter { ["input", "permission", "question", "plan"].contains(panels[$0]!.view.kind) }.count
            var (frame, frames) = Office.layout(anchor: anchor, sizes: sizes, pillWidths: pills, closed: closed, name: name,
                                                widthAtLeast: officeW)
            if atHome && officeHome != "bottom-right" {
                // Home in another corner: line the building up 16 points from that corner's edges.
                let a = homeArea
                if officeHome.hasSuffix("left") { anchor.x += (a.minX + 16) - frame.minX }
                if officeHome.hasPrefix("top") { anchor.y += (a.maxY - 16) - frame.maxY }
                (frame, frames) = Office.layout(anchor: anchor, sizes: sizes, pillWidths: pills, closed: closed, name: name,
                                                widthAtLeast: officeW)
            }
            if !office.view.isDragging {
                // Keep the whole building on screen (not while you're resizing it, so the wall stays under the pointer).
                let a = area(at: anchor, fallback: screen)
                let dx = min(max(frame.minX, a.minX), a.maxX - frame.width) - frame.minX
                let dy = min(max(frame.minY, a.minY), max(a.minY, a.maxY - frame.height)) - frame.minY
                if (dx != 0 || dy != 0) && resizing == nil {
                    anchor.x += dx; anchor.y += dy
                    (frame, frames) = Office.layout(anchor: anchor, sizes: sizes, pillWidths: pills, closed: closed, name: name,
                                                    widthAtLeast: officeW)
                }
                if !office.isVisible {
                    office.alphaValue = 0
                    office.setFrame(frame, display: false)
                    office.orderFrontRegardless()
                }
                if animated {
                    NSAnimationContext.runAnimationGroup { ctx in
                        ctx.duration = 0.25
                        office.animator().setFrame(frame, display: true)
                        office.animator().alphaValue = 1
                    }
                } else {
                    office.setFrame(frame, display: true); office.alphaValue = 1
                }
            }
            if closed {
                for id in inside { tuckAway(panels[id]!) }
            } else {
                // Open toward the middle of the screen: on the left half, line bubbles up on the left wall so they open right.
                let openRight = frame.midX < area(at: NSPoint(x: frame.midX, y: frame.midY), fallback: screen).midX
                if openRight {
                    frames = Office.layout(anchor: NSPoint(x: frame.maxX, y: frame.minY), sizes: sizes, pillWidths: pills,
                                           closed: closed, name: name, widthAtLeast: frame.width, openRight: true).bubbles
                }
                for (id, f) in zip(inside, frames) { place(panels[id]!, f, animated: animated) }
            }
        }

        // Bubbles you've taken out: keep each bottom-right corner where you left it, on whichever screen that is.
        for id in ids where isOut(id) {
            let p = panels[id]!, size = p.wantedSize
            let pin = pins[(id as NSString).deletingPathExtension]!
            let corner = NSPoint(x: pin[0], y: pin[1])
            let a = area(at: corner, fallback: screen)
            let fromLeft = pin.count > 2 && pin[2] == 1
            var frame = NSRect(x: fromLeft ? corner.x : corner.x - size.width, y: corner.y, width: size.width, height: size.height)
            frame.origin.x = min(max(frame.minX, a.minX), a.maxX - size.width)
            frame.origin.y = min(max(frame.minY, a.minY), a.maxY - size.height)
            place(p, frame, animated: animated)
        }
    }

    // Fade a bubble out into the closed office.
    func tuckAway(_ p: AgentPanel) {
        guard p.isVisible, !p.view.isDragging else { return }
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.2
            p.animator().alphaValue = 0
        }, completionHandler: { [weak self, weak p] in
            // Only hide it if the office is still closed and the bubble is still inside.
            guard let self, let p, self.officeClosed, p.alphaValue == 0 else { return }
            p.orderOut(nil)
        })
    }

    func place(_ p: AgentPanel, _ frame: NSRect, animated: Bool) {
        if p.view.isDragging { return }
        if !p.isVisible {
            p.alphaValue = 0
            p.setFrame(frame.offsetBy(dx: 40, dy: 0), display: false)
            p.orderFrontRegardless()
        }
        if animated {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.25
                p.animator().setFrame(frame, display: true)
                p.animator().alphaValue = 1
            }
        } else {
            p.setFrame(frame, display: true); p.alphaValue = 1
        }
    }

    func animate() {
        guard !panels.isEmpty else { return }
        tick += 1
        for (i, p) in panels.values.enumerated() {
            let m = p.view.mascot
            m.phase = tick * 0.35 + CGFloat(i)          // offset so they don't hop in sync
            m.blink = Int(tick + CGFloat(i * 17)) % 70 < 2  // occasional blink
            m.needsDisplay = true
            if !p.view.thought.isHidden {
                p.view.thought.phase = tick + CGFloat(i * 3)
                p.view.thought.needsDisplay = true
            }
        }
    }

    // MARK: dashboard

    lazy var dashboard = DashboardController(app: self)
    @objc func showDashboard() { dashboard.show() }
    @objc func newAgent() { dashboard.show(); dashboard.newAgent() }

    // MARK: menu

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let w = load()
        if w.isEmpty {
            menu.addItem(withTitle: "No sessions waiting", action: nil, keyEquivalent: "")
        } else {
            let now = Date().timeIntervalSince1970
            for s in w {
                let icon = ["done": "✓", "permission": "🔐", "working": "⌨️"][s.kind] ?? "💬"
                let mins = Int((now - s.ts) / 60)
                let age = mins < 1 ? "just now" : "\(mins)m ago"
                let mi = NSMenuItem(title: "\(icon)  \(displayName(session: s.sessionId, project: s.project)) — \(s.message)  (\(age))",
                                    action: #selector(openItem(_:)), keyEquivalent: "")
                mi.target = self
                mi.representedObject = [s.host ?? "", s.termApp ?? ""]
                menu.addItem(mi)
            }
            menu.addItem(.separator())
            let clear = NSMenuItem(title: "Clear all", action: #selector(clearAll), keyEquivalent: "")
            clear.target = self
            menu.addItem(clear)
        }
        menu.addItem(.separator())
        let dash = NSMenuItem(title: "Dashboard…", action: #selector(showDashboard), keyEquivalent: "d")
        dash.target = self
        menu.addItem(dash)
        let new = NSMenuItem(title: "New Buddy…", action: #selector(newAgent), keyEquivalent: "n")
        new.target = self
        menu.addItem(new)
        menu.addItem(.separator())
        menu.addItem(allInOfficeItem())
        if officeAnchor != nil {
            let home = NSMenuItem(title: "Send the office home", action: #selector(resetOffice), keyEquivalent: "")
            home.target = self
            menu.addItem(home)
        }
        menu.addItem(homeMenuItem())
        let rename = NSMenuItem(title: "Rename the office…", action: #selector(renameOffice), keyEquivalent: "")
        rename.target = self
        menu.addItem(rename)
        let toggle = NSMenuItem(title: "Show floating buddies", action: #selector(toggleOverlays), keyEquivalent: "")
        toggle.target = self
        toggle.state = overlaysOn ? .on : .off
        menu.addItem(toggle)
        let wt = NSMenuItem(title: "Show working buddies", action: #selector(toggleWorking), keyEquivalent: "")
        wt.target = self
        wt.state = workingOn ? .on : .off
        menu.addItem(wt)
        let open = NSMenuItem(title: "Open Claude", action: #selector(openClaude), keyEquivalent: "o")
        open.target = self
        menu.addItem(open)
        menu.addItem(NSMenuItem(title: "Quit", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
    }

    @objc func openClaude() { openClaudeApp() }
    @objc func openItem(_ sender: NSMenuItem) {
        let target = sender.representedObject as? [String] ?? []
        openSession(target.first.flatMap { $0.isEmpty ? nil : $0 }, app: target.last.flatMap { $0.isEmpty ? nil : $0 })
    }
    @objc func toggleOverlays() { overlaysOn.toggle(); refresh() }
    @objc func toggleWorking() { workingOn.toggle(); refresh() }
    @objc func clearAll() {
        for s in load() { try? FileManager.default.removeItem(at: s.file) }
        lastCount = -1
        refresh()
    }
}

// Hidden test mode: ClaudeBuddies --snapshot-dashboard out.png renders the dashboard to a PNG and exits.
if let i = CommandLine.arguments.firstIndex(of: "--snapshot-dashboard"), i + 1 < CommandLine.arguments.count {
    let app = AppDelegate()
    let d = DashboardController(app: app)
    d.reload()
    if !d.rows.isEmpty { d.sessionsTable.selectRowIndexes([0], byExtendingSelection: false); d.updateHistory() }
    let v = d.window!.contentView!
    v.layoutSubtreeIfNeeded()
    if let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) {
        v.cacheDisplay(in: v.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: CommandLine.arguments[i + 1]))
    }
    exit(0)
}

// Hidden test mode: ClaudeBuddies --snapshot out.png renders sample bubbles to a PNG and exits.
if let i = CommandLine.arguments.firstIndex(of: "--snapshot"), i + 1 < CommandLine.arguments.count {
    // (title, body, kind, request)
    let samples: [(String, String, String, String?)] = [
        ("api-server · Working", "Working… (last: Bash)", "working", nil),
        ("docs-site · Done", "Finished, waiting for you", "done", nil),
        ("web-app · Needs permission", "Bash: Run the unit tests", "permission", "r1"),
        ("data-pipeline-nightly-2026-q4 · Needs you", "Claude is asking you a question", "input", nil)]
    // Pills as they sit on screen, plus the permission bubble unfurled as if hovered.
    var views = samples.enumerated().map { (n, smp) -> AgentView in
        let v = AgentView(frame: .zero)
        let parts = smp.0.components(separatedBy: " · ")
        v.title.stringValue = parts[0]; v.status.stringValue = parts.count > 1 ? parts[1] : ""
        v.body.stringValue = smp.1; v.kind = smp.2; v.request = smp.3
        v.mascot.phase = n % 2 == 0 ? 1 : -1
        v.tint = palette[[1, 2, 0, 3][n % 4]].color
        return v
    }
    let hovered = AgentView(frame: .zero)
    hovered.title.stringValue = "web-app"; hovered.status.stringValue = "Needs permission"
    hovered.body.stringValue = "Bash: Run the unit tests"; hovered.kind = "permission"; hovered.request = "r1"
    hovered.expanded = true; hovered.mascot.phase = 1
    // CLAUDE_SNAPSHOT_HOVER=question or plan shows that kind of bubble instead.
    switch ProcessInfo.processInfo.environment["CLAUDE_SNAPSHOT_HOVER"] {
    case "question":
        hovered.title.stringValue = "data-pipeline"; hovered.kind = "question"; hovered.request = "r2"
        hovered.questions = [Question(text: "Which storage format should the nightly export use?", header: "Format",
                                      options: ["Parquet", "CSV", "Keep both for now"])]
    case "plan":
        hovered.title.stringValue = "docs-site"; hovered.kind = "plan"; hovered.request = "r3"
        hovered.status.stringValue = "Plan to review"; hovered.body.stringValue = "Claude has a plan for you to review"
        hovered.resetButtons()
    default: break
    }
    views.append(hovered)
    let pills = Array(views.dropLast())
    let width = max(AgentPanel.width, hovered.wantedSize.width) + 20
    let (officeFrame, pillFrames) = Office.layout(anchor: NSPoint(x: width - 10, y: 10), sizes: pills.map(\.wantedSize),
                                                  pillWidths: pills.map(\.pillSize.width))
    let total = officeFrame.maxY + 18 + hovered.wantedSize.height + 10
    let canvas = NSView(frame: NSRect(x: 0, y: 0, width: width, height: total))
    canvas.wantsLayer = true
    canvas.layer?.backgroundColor = NSColor(white: 0.85, alpha: 1).cgColor
    let building = OfficeView(frame: officeFrame)
    canvas.addSubview(building)
    for (v, f) in zip(pills, pillFrames) { v.frame = f; canvas.addSubview(v); v.layoutSubtreeIfNeeded() }
    let hs = hovered.wantedSize
    hovered.frame = NSRect(x: width - 10 - hs.width, y: officeFrame.maxY + 18, width: hs.width, height: hs.height)
    canvas.addSubview(hovered)
    hovered.layoutSubtreeIfNeeded()
    let rep = canvas.bitmapImageRepForCachingDisplay(in: canvas.bounds)!
    canvas.cacheDisplay(in: canvas.bounds, to: rep)
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[i + 1]))
    exit(0)
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
