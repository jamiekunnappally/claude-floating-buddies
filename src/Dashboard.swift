// Dashboard window: every session from the last day with its status, plus each session's history,
// and a "New Buddy" sheet that opens a new Claude session in a folder with a task filled in.
import AppKit

struct HistoryEvent {
    let ts: Double
    let session: String
    let cwd: String
    let kind: String
    let message: String
    let host: String?
    var app: String? = nil
}

struct SessionRow {
    let session: String
    var cwd: String
    var kind: String
    var message: String
    var stateSince: Double?
    var last: Double
    var host: String?
    var app: String? = nil
}

let statusLabels = ["input": "Needs you", "permission": "Needs permission", "question": "Question", "plan": "Plan to review",
                    "working": "Working",
                    "done": "Done", "ended": "Ended"]

func historyURL(_ dir: URL) -> URL { dir.appendingPathComponent("history.jsonl") }

func loadHistory(_ dir: URL, since: Double) -> [HistoryEvent] {
    guard let text = try? String(contentsOf: historyURL(dir), encoding: .utf8) else { return [] }
    return text.split(separator: "\n").compactMap { line in
        guard let j = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any],
              let ts = j["ts"] as? Double, ts >= since, let sid = j["session_id"] as? String else { return nil }
        return HistoryEvent(ts: ts, session: sid, cwd: (j["cwd"] as? String) ?? "", kind: (j["kind"] as? String) ?? "",
                            message: (j["message"] as? String) ?? "", host: j["host_session"] as? String, app: j["term_app"] as? String)
    }
}

// Keeps the history file to the last 7 days.
func pruneHistory(_ dir: URL) {
    let url = historyURL(dir)
    guard let text = try? String(contentsOf: url, encoding: .utf8) else { return }
    let cutoff = Date().timeIntervalSince1970 - 7 * 86400
    let kept = text.split(separator: "\n").filter { line in
        guard let j = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any],
              let ts = j["ts"] as? Double else { return false }
        return ts >= cutoff
    }
    guard kept.count < text.split(separator: "\n").count else { return }
    try? (kept.joined(separator: "\n") + "\n").write(to: url, atomically: true, encoding: .utf8)
}

func shortDuration(_ seconds: Double) -> String {
    let s = Int(max(0, seconds))
    if s < 60 { return "\(s)s" }
    if s < 3600 { return "\(s / 60)m" }
    if s < 86400 { return "\(s / 3600)h \(s % 3600 / 60)m" }
    return "\(s / 86400)d"
}

final class DashboardController: NSWindowController, NSWindowDelegate, NSTableViewDataSource, NSTableViewDelegate {
    weak var app: AppDelegate?
    let sessionsTable = NSTableView()
    let historyTable = NSTableView()
    let openButton = NSButton(title: "Open Session", target: nil, action: nil)
    let historyLabel = NSTextField(labelWithString: "Select a session to see its history.")
    var rows: [SessionRow] = []
    var allEvents: [HistoryEvent] = []
    var events: [HistoryEvent] = []
    var timer: Timer?
    let timeFormat: DateFormatter = { let f = DateFormatter(); f.dateFormat = "HH:mm:ss"; return f }()

    init(app: AppDelegate) {
        self.app = app
        let win = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 820, height: 560),
                           styleMask: [.titled, .closable, .resizable, .miniaturizable], backing: .buffered, defer: false)
        win.title = "Claude Buddies"
        win.minSize = NSSize(width: 620, height: 400)
        win.isReleasedWhenClosed = false
        super.init(window: win)
        win.delegate = self
        build()
        win.center()
    }
    required init?(coder: NSCoder) { fatalError() }

    // MARK: layout

    func build() {
        guard let content = window?.contentView else { return }

        let newButton = NSButton(title: "New Buddy…", target: self, action: #selector(newAgent))
        newButton.bezelStyle = .rounded
        newButton.keyEquivalent = "n"
        newButton.keyEquivalentModifierMask = .command
        openButton.bezelStyle = .rounded
        openButton.target = self
        openButton.action = #selector(openSelected)
        openButton.isEnabled = false
        let title = NSTextField(labelWithString: "Sessions from the last 24 hours")
        title.font = .boldSystemFont(ofSize: 13)

        let bar = NSStackView(views: [title, NSView(), openButton, newButton])
        bar.orientation = .horizontal
        bar.spacing = 8

        addColumns(sessionsTable, [("color", "", 18), ("status", "Status", 120), ("folder", "Buddy", 170),
                                   ("detail", "What's happening", 230), ("for", "For", 60), ("last", "Last activity", 125)])
        sessionsTable.target = self
        sessionsTable.doubleAction = #selector(openSelected)
        addColumns(historyTable, [("time", "Time", 70), ("event", "Event", 120), ("hdetail", "Detail", 480)])

        historyLabel.font = .boldSystemFont(ofSize: 12)
        historyLabel.textColor = .secondaryLabelColor

        let top = scroll(sessionsTable)
        let bottom = scroll(historyTable)

        let stack = NSStackView(views: [bar, top, historyLabel, bottom])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        stack.edgeInsets = NSEdgeInsets(top: 12, left: 14, bottom: 14, right: 14)
        stack.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            stack.topAnchor.constraint(equalTo: content.topAnchor),
            stack.bottomAnchor.constraint(equalTo: content.bottomAnchor),
            bar.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -28),
            top.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -28),
            bottom.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -28),
            top.heightAnchor.constraint(equalTo: bottom.heightAnchor, multiplier: 1.1),
            bottom.heightAnchor.constraint(greaterThanOrEqualToConstant: 120),
        ])
    }

    func addColumns(_ table: NSTableView, _ cols: [(String, String, CGFloat)]) {
        for (id, title, width) in cols {
            let c = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(id))
            c.title = title
            c.width = width
            table.addTableColumn(c)
        }
        table.dataSource = self
        table.delegate = self
        table.usesAlternatingRowBackgroundColors = true
        table.rowHeight = 22
        table.style = .inset
    }

    func scroll(_ table: NSTableView) -> NSScrollView {
        let s = NSScrollView()
        s.documentView = table
        s.hasVerticalScroller = true
        s.borderType = .bezelBorder
        return s
    }

    // MARK: data

    func show() {
        reload()
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in self?.reload() }
    }

    func windowWillClose(_ notification: Notification) { timer?.invalidate(); timer = nil }

    func reload() {
        guard let app else { return }
        let now = Date().timeIntervalSince1970
        allEvents = loadHistory(app.dir, since: now - 86400)

        // Last known state of each session: live state files first, then history for ended or quiet ones.
        var bySession: [String: SessionRow] = [:]
        for e in allEvents {
            var r = bySession[e.session] ?? SessionRow(session: e.session, cwd: e.cwd, kind: e.kind, message: e.message,
                                                       stateSince: nil, last: e.ts, host: e.host)
            r.kind = e.kind; r.message = e.message; r.last = e.ts
            if !e.cwd.isEmpty { r.cwd = e.cwd }
            if e.host != nil { r.host = e.host }
            if e.app != nil { r.app = e.app }
            bySession[e.session] = r
        }
        for w in app.load() {
            bySession[w.sessionId] = SessionRow(session: w.sessionId, cwd: w.cwd, kind: w.kind, message: w.message,
                                                stateSince: w.stateSince, last: w.ts, host: w.host, app: w.termApp)
        }
        // Sessions with no live state file that didn't end cleanly are shown as ended.
        let live = Set(app.load().map(\.sessionId))
        for (k, r) in bySession where !live.contains(k) && r.kind != "ended" {
            bySession[k]?.kind = "ended"; bySession[k]?.stateSince = nil
        }

        let rank = ["permission": 0, "question": 0, "plan": 0, "input": 1, "working": 2, "done": 3, "ended": 4]
        let selected = sessionsTable.selectedRow >= 0 && sessionsTable.selectedRow < rows.count
            ? rows[sessionsTable.selectedRow].session : nil
        rows = bySession.values.sorted {
            let a = rank[$0.kind] ?? 5, b = rank[$1.kind] ?? 5
            return a != b ? a < b : $0.last > $1.last
        }
        sessionsTable.reloadData()
        if let selected, let i = rows.firstIndex(where: { $0.session == selected }) {
            sessionsTable.selectRowIndexes([i], byExtendingSelection: false)
        }
        updateHistory()
    }

    func updateHistory() {
        let i = sessionsTable.selectedRow
        guard i >= 0, i < rows.count else {
            events = []; historyTable.reloadData()
            historyLabel.stringValue = "Select a session to see its history."
            openButton.isEnabled = false
            return
        }
        let r = rows[i]
        events = allEvents.filter { $0.session == r.session }.reversed()
        historyTable.reloadData()
        historyLabel.stringValue = "History: \(app?.displayName(session: r.session, project: folderName(r.cwd)) ?? folderName(r.cwd))"
        openButton.isEnabled = r.kind != "ended"
    }

    func folderName(_ cwd: String) -> String { cwd.isEmpty ? "session" : (cwd as NSString).lastPathComponent }

    // MARK: table

    func numberOfRows(in tableView: NSTableView) -> Int { tableView == sessionsTable ? rows.count : events.count }

    func tableViewSelectionDidChange(_ notification: Notification) {
        if (notification.object as? NSTableView) == sessionsTable { updateHistory() }
    }

    func tableView(_ tableView: NSTableView, viewFor column: NSTableColumn?, row: Int) -> NSView? {
        guard let id = column?.identifier.rawValue else { return nil }
        let now = Date().timeIntervalSince1970

        if id == "color" {
            let r = rows[row]
            let color = app?.colorMap[r.session].flatMap { palette.indices.contains($0) ? palette[$0].color : nil }
                ?? NSColor.tertiaryLabelColor
            let dot = NSImageView(image: NSImage(size: NSSize(width: 10, height: 10), flipped: false) { rect in
                color.setFill(); NSBezierPath(ovalIn: rect).fill(); return true
            })
            return dot
        }

        var text = ""
        var color = NSColor.labelColor
        if tableView == sessionsTable {
            let r = rows[row]
            switch id {
            case "status":
                text = statusLabels[r.kind] ?? r.kind
                if ["input", "permission", "question", "plan"].contains(r.kind) { color = .systemOrange }
                if r.kind == "ended" { color = .secondaryLabelColor }
            case "folder": text = app?.displayName(session: r.session, project: folderName(r.cwd)) ?? folderName(r.cwd)
            case "detail": text = r.message; color = .secondaryLabelColor
            case "for": text = r.stateSince.map { shortDuration(now - $0) } ?? ""
            case "last": text = shortDuration(now - r.last) + " ago"; color = .secondaryLabelColor
            default: break
            }
        } else {
            let e = events[row]
            switch id {
            case "time": text = timeFormat.string(from: Date(timeIntervalSince1970: e.ts)); color = .secondaryLabelColor
            case "event": text = statusLabels[e.kind] ?? e.kind
            case "hdetail": text = e.message; color = .secondaryLabelColor
            default: break
            }
        }
        let field = NSTextField(labelWithString: text)
        field.textColor = color
        field.lineBreakMode = .byTruncatingTail
        return field
    }

    // MARK: actions

    @objc func openSelected() {
        let i = sessionsTable.selectedRow
        guard i >= 0, i < rows.count, rows[i].kind != "ended" else { return }
        openSession(rows[i].host, app: rows[i].app)
    }

    @objc func newAgent() {
        guard let window else { return }
        let recent = recentFolders()
        let sheet = NewAgentSheet(folders: recent)
        window.beginSheet(sheet.window!) { _ in _ = sheet }
    }

    // Folders used by sessions this week, most recent first.
    func recentFolders() -> [String] {
        guard let app else { return [] }
        var seen = Set<String>(), out: [String] = []
        for e in loadHistory(app.dir, since: Date().timeIntervalSince1970 - 7 * 86400).reversed()
        where !e.cwd.isEmpty && !seen.contains(e.cwd) && FileManager.default.fileExists(atPath: e.cwd) {
            seen.insert(e.cwd); out.append(e.cwd)
            if out.count == 10 { break }
        }
        return out
    }
}

// MARK: - New agent

final class NewAgentSheet: NSWindowController {
    let folderPopup = NSPopUpButton()
    let taskView = NSTextView()
    var folders: [String]
    var chosen: String?

    init(folders: [String]) {
        self.folders = folders
        let win = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 480, height: 280),
                           styleMask: [.titled], backing: .buffered, defer: false)
        super.init(window: win)
        build()
    }
    required init?(coder: NSCoder) { fatalError() }

    func build() {
        guard let content = window?.contentView else { return }
        let heading = NSTextField(labelWithString: "New Buddy")
        heading.font = .boldSystemFont(ofSize: 14)
        let note = NSTextField(wrappingLabelWithString: "Opens a new Claude session in this folder with your task filled in.")
        note.textColor = .secondaryLabelColor

        rebuildPopup()
        folderPopup.target = self
        folderPopup.action = #selector(folderChanged)

        taskView.isRichText = false
        taskView.font = .systemFont(ofSize: 13)
        taskView.isVerticallyResizable = true
        taskView.textContainerInset = NSSize(width: 4, height: 4)
        let taskScroll = NSScrollView()
        taskScroll.documentView = taskView
        taskScroll.hasVerticalScroller = true
        taskScroll.borderType = .bezelBorder
        taskView.autoresizingMask = [.width]

        let cancel = NSButton(title: "Cancel", target: self, action: #selector(cancel))
        cancel.keyEquivalent = "\u{1b}"
        let start = NSButton(title: "Start", target: self, action: #selector(startAgent))
        start.keyEquivalent = "\r"
        start.keyEquivalentModifierMask = .command
        let buttons = NSStackView(views: [NSView(), cancel, start])

        let stack = NSStackView(views: [heading, note, label("Folder"), folderPopup, label("Task"), taskScroll, buttons])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 6
        stack.edgeInsets = NSEdgeInsets(top: 16, left: 18, bottom: 16, right: 18)
        stack.setCustomSpacing(12, after: note)
        stack.setCustomSpacing(12, after: folderPopup)
        stack.setCustomSpacing(12, after: taskScroll)
        stack.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            stack.topAnchor.constraint(equalTo: content.topAnchor),
            stack.bottomAnchor.constraint(equalTo: content.bottomAnchor),
            folderPopup.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -36),
            taskScroll.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -36),
            taskScroll.heightAnchor.constraint(equalToConstant: 80),
            note.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -36),
            buttons.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -36),
        ])
        window?.initialFirstResponder = taskView
    }

    func label(_ s: String) -> NSTextField {
        let l = NSTextField(labelWithString: s)
        l.font = .systemFont(ofSize: 12, weight: .semibold)
        return l
    }

    func rebuildPopup() {
        folderPopup.removeAllItems()
        var list = folders
        if let c = chosen, !list.contains(c) { list.insert(c, at: 0) }
        for f in list {
            folderPopup.addItem(withTitle: (f as NSString).abbreviatingWithTildeInPath)
            folderPopup.lastItem?.representedObject = f
        }
        if !list.isEmpty { folderPopup.menu?.addItem(.separator()) }
        folderPopup.addItem(withTitle: "Choose a folder…")
        if let c = chosen, let i = list.firstIndex(of: c) { folderPopup.selectItem(at: i) }
        else if list.isEmpty { chosen = nil }
        else { folderPopup.selectItem(at: 0) }
    }

    @objc func folderChanged() {
        guard folderPopup.selectedItem?.representedObject == nil else { return }
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.prompt = "Choose"
        panel.beginSheetModal(for: window!) { [weak self] resp in
            guard let self else { return }
            if resp == .OK, let url = panel.url { self.chosen = url.path }
            self.rebuildPopup()
        }
    }

    @objc func cancel() { close(sheet: false) }

    @objc func startAgent() {
        guard let folder = folderPopup.selectedItem?.representedObject as? String else { NSSound.beep(); return }
        let task = taskView.string.trimmingCharacters(in: .whitespacesAndNewlines)
        var c = URLComponents()
        c.scheme = "claude"
        c.host = "code"
        c.path = "/new"
        c.queryItems = [URLQueryItem(name: "folder", value: folder)] + (task.isEmpty ? [] : [URLQueryItem(name: "q", value: task)])
        if let url = c.url { NSWorkspace.shared.open(url) }
        close(sheet: true)
    }

    func close(sheet ok: Bool) {
        guard let w = window, let parent = w.sheetParent else { window?.close(); return }
        parent.endSheet(w, returnCode: ok ? .OK : .cancel)
    }
}
