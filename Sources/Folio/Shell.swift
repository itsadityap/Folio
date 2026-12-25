import AppKit

/// A Folio window: a strip of tabs with Home first, and whatever the chosen tab shows.
final class Shell: NSWindowController, NSWindowDelegate, NSMenuItemValidation {
    private(set) static var all: [Shell] = []

    private(set) var docs: [Document] = []
    private(set) var current: Document?      // nil: Home
    private lazy var home = Home()
    private lazy var strip = TabStrip(self)
    private let stage = NSView()
    private var closingAll = false

    init(at origin: NSPoint? = nil) {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1280, height: 860),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: true)
        super.init(window: window)
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.tabbingMode = .disallowed      // Folio draws its own tabs
        window.isRestorable = false
        window.isMovable = true
        window.minSize = NSSize(width: 760, height: 480)
        window.delegate = self
        let root = Fill(Look.surface)
        root.pin(strip, bottom: nil)
        strip.heightAnchor.constraint(equalToConstant: TabStrip.height).isActive = true
        root.pin(stage, top: TabStrip.height)
        window.contentView = root
        window.center()
        if Self.all.isEmpty { window.setFrameAutosaveName("Folio") }
        if let origin { window.setFrameTopLeftPoint(origin) }
        Self.all.append(self)
        select(nil)
    }
    required init?(coder: NSCoder) { fatalError() }

    /// The window to use for something new.
    static var front: Shell {
        (NSApp.mainWindow?.windowController as? Shell) ?? NSApp.orderedWindows.lazy.compactMap { $0.windowController as? Shell }.first ?? all.first ?? Shell()
    }

    static func show(_ doc: Document) {
        let shell = doc.shell ?? front
        if doc.shell == nil { shell.adopt(doc) }
        shell.select(doc)
        shell.showWindow(nil)
    }

    // MARK: Tabs

    private func adopt(_ doc: Document, at i: Int? = nil) { docs.insert(doc, at: i ?? docs.count); doc.shell = self }

    func select(_ doc: Document?) {
        if let current, current !== doc { current.reader.sleep() }
        let view = doc?.reader.view ?? home.view
        if view.superview !== stage {
            stage.subviews.forEach { $0.removeFromSuperview() }
            view.frame = stage.bounds; view.autoresizingMask = [.width, .height]
            stage.addSubview(view)
        }
        current = doc
        refresh()
        if let doc { stage.layoutSubtreeIfNeeded(); doc.reader.shown() } else { home.reload(); window?.makeFirstResponder(nil) }
    }

    /// Titles, unsaved dots and which tab is chosen.
    func refresh() {
        window?.title = current?.displayName ?? "Folio"
        window?.representedURL = nil
        window?.isDocumentEdited = docs.contains(where: \.isDocumentEdited)
        strip.reload()
        current?.reader.refreshBar()
    }

    func remove(_ doc: Document) {
        guard let i = docs.firstIndex(where: { $0 === doc }) else { return }
        docs.remove(at: i)
        doc.shell = nil
        if current === doc { select(docs.isEmpty ? nil : docs[min(i, docs.count - 1)]) } else { refresh() }
    }

    func move(_ doc: Document, to i: Int) {
        guard let from = docs.firstIndex(where: { $0 === doc }), docs.indices.contains(i), from != i else { return }
        docs.remove(at: from); docs.insert(doc, at: i)
        strip.reload()
    }

    /// Gives a tab its own window.
    func detach(_ doc: Document, at point: NSPoint? = nil) {
        guard docs.count > 1 || point == nil else { return }
        doc.reader.sleep()
        remove(doc)
        let shell = Shell(at: point ?? window.map { NSPoint(x: $0.frame.minX + 40, y: $0.frame.maxY - 40) })
        if let size = window?.frame.size, let w = shell.window { w.setFrame(NSRect(x: w.frame.minX, y: w.frame.maxY - size.height, width: size.width, height: size.height), display: false) }
        shell.adopt(doc)
        shell.select(doc)
        shell.showWindow(nil)
    }

    func close(_ doc: Document) {
        doc.canClose(withDelegate: self, shouldClose: #selector(document(_:shouldClose:contextInfo:)), contextInfo: nil)
    }
    @objc private func document(_ doc: NSDocument, shouldClose ok: Bool, contextInfo: UnsafeMutableRawPointer?) {
        guard ok else { closingAll = false; return }
        doc.close()
        guard closingAll else { return }
        if let next = docs.last { close(next) } else { window?.close() }
    }

    @objc func closeTab(_ sender: Any?) { if let current { close(current) } else { window?.performClose(sender) } }
    @objc func goHome(_ sender: Any?) { select(nil) }
    @objc func newWindow(_ sender: Any?) { if let current { detach(current) } }
    @objc func nextTab(_ sender: Any?) { step(1) }
    @objc func previousTab(_ sender: Any?) { step(-1) }
    private func step(_ by: Int) {
        let tabs: [Document?] = [nil] + docs, i = tabs.firstIndex { $0 === current } ?? 0
        select(tabs[(i + by + tabs.count) % tabs.count])
    }

    // MARK: Window

    func windowShouldClose(_ w: NSWindow) -> Bool {
        guard let last = docs.last else { return true }
        closingAll = true      // each tab may ask about unsaved changes
        close(last)
        return false
    }
    func windowWillClose(_ n: Notification) { Self.all.removeAll { $0 === self } }
    func windowDidResignKey(_ n: Notification) { current?.reader.remember() }
    func windowDidEnterFullScreen(_ n: Notification) { strip.inset = 10 }
    func windowWillExitFullScreen(_ n: Notification) { strip.inset = TabStrip.lights }
    func windowWillReturnUndoManager(_ w: NSWindow) -> UndoManager? { current?.undoManager }

    /// Save, Print, Highlight and the rest go to the tab you're looking at, wherever the focus is.
    override func supplementalTarget(forAction action: Selector, sender: Any?) -> Any? {
        if let current {
            if current.reader.responds(to: action) { return current.reader }
            if current.responds(to: action) { return current }
        }
        return super.supplementalTarget(forAction: action, sender: sender)
    }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        switch item.action {
        case #selector(newWindow): return current != nil && docs.count > 1
        case #selector(nextTab), #selector(previousTab): return !docs.isEmpty
        default: return true
        }
    }
}

/// The row of tabs. Empty space drags the window, like a title bar.
final class TabStrip: Fill {
    static let height: CGFloat = 40, lights: CGFloat = 82
    var inset = TabStrip.lights { didSet { needsLayout = true } }
    private unowned let shell: Shell
    private lazy var home = Tab(shell, nil)
    private var tabs: [Tab] = []
    private lazy var plus = Btn(Look.symbol("plus", 13), tip: "Open a PDF", width: 28, height: 28) { NSDocumentController.shared.openDocument(nil) }
    private lazy var update = Btn(nil, "", tip: "Update Folio", width: nil, height: 26) { if let r = Updater.shared.available { Updater.shared.confirm(r) } }

    init(_ shell: Shell) {
        self.shell = shell
        super.init(Look.strip)
        for v in [home, plus, update] { v.translatesAutoresizingMaskIntoConstraints = true; addSubview(v) }
        NotificationCenter.default.addObserver(self, selector: #selector(showUpdate), name: .updateChanged, object: nil)
        showUpdate()
    }
    required init?(coder: NSCoder) { fatalError() }

    func reload() {
        tabs.filter { t in !shell.docs.contains { $0 === t.doc } }.forEach { $0.removeFromSuperview() }
        tabs = shell.docs.map { d in tabs.first { $0.doc === d } ?? { let t = Tab(shell, d); addSubview(t); return t }() }
        ([home] + tabs).forEach { $0.reload() }
        needsLayout = true
    }

    @objc private func showUpdate() {
        let u = Updater.shared
        update.isHidden = u.available == nil && u.state != .installing
        update.isEnabled = u.state != .installing
        update.title = u.available.map { "Update to \($0.version)" } ?? "Updating…"
        update.imagePosition = .noImage
        update.contentTintColor = Look.accent
        needsLayout = true
    }

    private var tabWidth: CGFloat {
        let room = bounds.width - inset - 96 - 44 - (update.isHidden ? 0 : 130)
        return min(210, max(64, room / CGFloat(max(tabs.count, 1))))
    }

    override func layout() {
        super.layout()
        for b in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {   // level with the tabs
            if let v = window?.standardWindowButton(b), let bar = v.superview { v.setFrameOrigin(NSPoint(x: v.frame.minX, y: bar.bounds.height - Self.height / 2 - v.frame.height / 2)) }
        }
        home.frame = NSRect(x: inset, y: 0, width: 92, height: 34)
        var x = home.frame.maxX + 2
        for t in tabs { t.frame = NSRect(x: x, y: 0, width: tabWidth - 2, height: 34); x += tabWidth }
        plus.frame = NSRect(x: x + 4, y: 4, width: 28, height: 28)
        update.frame = NSRect(x: bounds.width - 134, y: 6, width: 126, height: 26)
    }

    /// Where a tab dragged to this x belongs.
    func index(at x: CGFloat) -> Int { max(0, min(tabs.count - 1, Int((x - home.frame.maxX) / tabWidth))) }

    override var mouseDownCanMoveWindow: Bool { false }   // done by hand, so tabs are never caught up in it
    override func mouseDown(with event: NSEvent) {
        guard let window else { return }
        guard event.clickCount == 2 else { return window.performDrag(with: event) }
        switch UserDefaults.standard.string(forKey: "AppleActionOnDoubleClick") {
        case "Minimize": window.performMiniaturize(nil)
        case "None": break
        default: window.performZoom(nil)
        }
    }
}

final class Tab: Fill {
    let doc: Document?
    private unowned let shell: Shell
    private let name = label("", size: 12.5)
    private let icon = NSImageView()
    private lazy var cross = Btn(Look.symbol("xmark", 9.5), tip: "Close tab", width: 20, height: 20) { [weak self] in self.map { s in s.doc.map(s.shell.close) } }
    private var inside = false { didSet { reload() } }

    init(_ shell: Shell, _ doc: Document?) {
        self.shell = shell; self.doc = doc
        super.init(.clear, radius: 9)
        layer?.maskedCorners = [.layerMinXMaxYCorner, .layerMaxXMaxYCorner]
        icon.image = Look.symbol(doc == nil ? "house" : "doc.text", 12)
        icon.setContentHuggingPriority(.required, for: .horizontal)
        let row = NSStackView(views: doc == nil ? [icon, name] : [icon, name, cross])
        row.spacing = 6; row.distribution = .fill
        name.setContentHuggingPriority(.defaultLow, for: .horizontal)
        pin(row, left: 11, right: doc == nil ? 11 : 6)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self))
        setAccessibilityElement(true)
        setAccessibilityRole(.radioButton)
        if let doc {
            let m = NSMenu()
            m.addItem(ActionItem("Close Tab") { [weak shell] in shell?.close(doc) })
            m.addItem(ActionItem("Move to New Window") { [weak shell] in shell?.detach(doc) })
            m.addItem(ActionItem("Show in Finder") { if let u = doc.fileURL { NSWorkspace.shared.activateFileViewerSelecting([u]) } })
            menu = m
        }
        reload()
    }
    required init?(coder: NSCoder) { fatalError() }

    func reload() {
        let on = shell.current === doc, title = doc.map { ($0.displayName as NSString).deletingPathExtension } ?? "Home"
        name.stringValue = title
        name.font = .systemFont(ofSize: 12.5, weight: on ? .semibold : .regular)
        name.textColor = on ? .labelColor : .secondaryLabelColor
        icon.contentTintColor = on ? Look.accent : .secondaryLabelColor
        color = on ? Look.surface : inside ? Look.hover : .clear
        // Unsaved: a dot, which turns into the cross under the pointer.
        let edited = doc?.isDocumentEdited == true
        cross.image = edited && !inside ? Look.symbol("circle.fill", 7) : Look.symbol("xmark", 9.5)
        toolTip = doc?.fileURL?.path
        setAccessibilityLabel(title + (edited ? ", unsaved changes" : ""))
        setAccessibilityValue(on ? 1 : 0)
    }

    // The tab takes every click except the cross, and dragging it never drags the window.
    override var mouseDownCanMoveWindow: Bool { false }
    override func hitTest(_ point: NSPoint) -> NSView? {
        guard let v = super.hitTest(point) else { return nil }
        return doc != nil && v.isDescendant(of: cross) ? v : self
    }
    override func mouseEntered(with event: NSEvent) { inside = true }
    override func mouseExited(with event: NSEvent) { inside = false }
    override func accessibilityPerformPress() -> Bool { shell.select(doc); return true }
    override func mouseDown(with event: NSEvent) { shell.select(doc) }
    override func otherMouseUp(with event: NSEvent) { if let doc { shell.close(doc) } }   // middle click
    override func mouseDragged(with event: NSEvent) {
        guard let doc, let strip = superview as? TabStrip else { return }
        shell.move(doc, to: strip.index(at: strip.convert(event.locationInWindow, from: nil).x))
    }
    override func mouseUp(with event: NSEvent) {
        guard let doc, let strip = superview, let window else { return }
        let y = strip.convert(event.locationInWindow, from: nil).y
        if y < -60 || y > strip.bounds.height + 60 { shell.detach(doc, at: window.convertPoint(toScreen: event.locationInWindow)) }
    }
}
