import AppKit
import PDFKit

/// What a tab shows: a bar on top, navigation on the left, the pages, and tools on the right.
final class ReaderController: NSViewController, NSMenuItemValidation, NSTextFieldDelegate {
    static let modes: [(mode: PDFDisplayMode, name: String, icon: String)] = [
        (.singlePageContinuous, "Scroll", "scroll"),
        (.singlePage, "Single Page", "doc"),
        (.twoUpContinuous, "Two Pages, Scroll", "square.split.2x2"),
        (.twoUp, "Two Pages", "book"),
    ]
    enum Tool { case highlight, underline, strike, note }

    let pages = PageView()
    private lazy var sidebar = Sidebar(self)
    private lazy var tools = ToolsPane(self)
    private let hint = Fill(Look.accent, radius: 16), hintText = label("", size: 12.5, weight: .medium)
    private lazy var bubble = SelectionBar(self)
    private var book: Book?
    private var loaded = false
    /// The tool that's switched on, if any.
    private(set) var tool: Tool? { didSet { toolChanged() } }
    private(set) var hits: [Hit] = []
    private(set) var hit = -1
    private var query = "", searching: Task<Void, Never>?

    private unowned let doc: Document
    var pdf: PDFDocument { doc.pdf }

    // Bar
    private let pageField = NSTextField(), pageCount = label("", color: .secondaryLabelColor)
    private lazy var save = Btn(Look.symbol("square.and.arrow.down"), tip: "Save (⌘S)") { [unowned self] in doc.save(nil) }
    private lazy var zoomLabel: Btn = Btn(nil, "100%", tip: "Zoom", width: 58) { [unowned self] in popUp(zoomMenu(), under: zoomLabel) }
    private lazy var modeButton: Btn = Btn(Look.symbol("scroll"), tip: "Page view") { [unowned self] in popUp(modeMenu(), under: modeButton) }
    private lazy var toolsButton = Btn(Look.symbol("sidebar.right"), tip: "Tools") { [unowned self] in flipTools(nil) }

    init(_ document: Document) { doc = document; super.init(nibName: nil, bundle: nil) }
    required init?(coder: NSCoder) { fatalError() }

    override func loadView() {
        pages.owner = self
        pages.backgroundColor = Look.canvas
        let center = NSView()
        center.pin(pages)
        center.pin(hint, top: nil, left: nil, bottom: 18, right: nil)
        hint.centerXAnchor.constraint(equalTo: center.centerXAnchor).isActive = true
        hint.heightAnchor.constraint(equalToConstant: 32).isActive = true
        hint.pin(hintText, top: nil, left: 16, bottom: nil, right: 16)
        hintText.centerYAnchor.constraint(equalTo: hint.centerYAnchor).isActive = true
        hintText.textColor = NSColor(name: nil) { $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? .black : .white }
        hint.isHidden = true
        center.addSubview(bubble)
        bubble.isHidden = true

        let body = NSStackView(views: [sidebar.view, Fill.line(vertical: true), center, Fill.line(vertical: true), tools])
        body.spacing = 0; body.distribution = .fill; body.alignment = .top
        for v in body.arrangedSubviews { v.heightAnchor.constraint(equalTo: body.heightAnchor).isActive = true }
        center.setContentHuggingPriority(.init(1), for: .horizontal)
        center.setContentCompressionResistancePriority(.init(1), for: .horizontal)
        center.widthAnchor.constraint(greaterThanOrEqualToConstant: 240).isActive = true
        addChild(sidebar)

        let root = Fill(Look.surface), bar = makeBar(), line = Fill.line()
        root.pin(bar, left: 10, bottom: nil, right: 10)
        bar.heightAnchor.constraint(equalToConstant: 46).isActive = true
        root.pin(line, top: 46, bottom: nil)
        root.pin(body, top: 47)
        root.frame = NSRect(x: 0, y: 0, width: 1200, height: 800)
        view = root
        tools.isHidden = UserDefaults.standard.bool(forKey: "toolsHidden")

        let n = NotificationCenter.default
        n.addObserver(self, selector: #selector(pageChanged), name: .PDFViewPageChanged, object: pages)
        n.addObserver(self, selector: #selector(scaleChanged), name: .PDFViewScaleChanged, object: pages)
        n.addObserver(self, selector: #selector(selectionChanged), name: .PDFViewSelectionChanged, object: pages)
        n.addObserver(self, selector: #selector(hideBubble), name: .PDFViewVisiblePagesChanged, object: pages)
    }

    private func makeBar() -> NSView {
        pageField.alignment = .center; pageField.font = .monospacedDigitSystemFont(ofSize: 13, weight: .regular)
        pageField.bezelStyle = .roundedBezel; pageField.target = self; pageField.action = #selector(typedPage)
        pageField.widthAnchor.constraint(equalToConstant: 52).isActive = true
        pageField.setAccessibilityLabel("Page")
        pageCount.setContentCompressionResistancePriority(.required, for: .horizontal)
        func gap() -> NSView { let v = NSView(); let l = Fill.line(vertical: true); v.pin(l, left: 7, right: 7); v.heightAnchor.constraint(equalToConstant: 20).isActive = true; return v }
        let left = NSStackView(views: [save, Btn(Look.symbol("printer"), tip: "Print (⌘P)") { [unowned self] in doc.printDocument(nil) },
                                       Btn(Look.symbol("arrow.uturn.backward"), tip: "Undo (⌘Z)") { [unowned self] in doc.undoManager?.undo() }])
        let middle = NSStackView(views: [Btn(Look.symbol("chevron.up"), tip: "Previous page") { [unowned self] in pages.goToPreviousPage(nil) },
                                         Btn(Look.symbol("chevron.down"), tip: "Next page") { [unowned self] in pages.goToNextPage(nil) }, pageField, pageCount, gap(),
                                         Btn(Look.symbol("minus"), tip: "Zoom out (⌘−)") { [unowned self] in zoomOut(nil) }, zoomLabel,
                                         Btn(Look.symbol("plus"), tip: "Zoom in (⌘+)") { [unowned self] in zoomIn(nil) },
                                         Btn(Look.symbol("arrow.left.and.right.square"), tip: "Fit to window (⌘9)") { [unowned self] in zoomToFit(nil) }, gap(), modeButton])
        let right = NSStackView(views: [Btn(Look.symbol("magnifyingglass"), tip: "Search (⌘F)") { [unowned self] in find(nil) }, toolsButton])
        for s in [left, middle, right] { s.spacing = 2 }
        middle.setCustomSpacing(6, after: pageField)
        let bar = NSView()
        bar.pin(left, right: nil); bar.pin(right, left: nil); bar.pin(middle, left: nil, right: nil)
        middle.centerXAnchor.constraint(equalTo: bar.centerXAnchor).isActive = true
        return bar
    }

    /// The tab came to the front.
    func shown() {
        if !loaded { loaded = true; load() } else if pages.document == nil { display() }
        view.window?.makeFirstResponder(pages)
        sidebar.restore()
        refreshBar()
    }

    /// The tab went to the back: lets go of the drawn pages. Highlights and undo live in the document, so they stay.
    func sleep() {
        remember()
        _ = stopMarking()
        hideBubble()
        pages.document = nil
    }

    /// After opening, or Revert.
    func load() {
        let first = book == nil
        if let url = doc.fileURL { book = first ? History.shared.open(url, pages: pdf.pageCount) : place() }
        hits = []; hit = -1; query = ""
        display()
    }

    /// Shows the document at the place it was left.
    private func display() {
        let b = book ?? Book(path: "")
        pages.document = pdf
        pages.displaysAsBook = b.cover
        pages.displayMode = PDFDisplayMode(rawValue: b.mode) ?? .singlePageContinuous
        if let s = b.scale { pages.scaleFactor = s } else { pages.autoScales = true }
        pageCount.stringValue = "/ \(pdf.pageCount)"
        DispatchQueue.main.async { [self] in   // after the view has its real size
            guard pages.document === pdf else { return }
            if let page = pdf.page(at: b.top) { pages.go(to: PDFDestination(page: page, at: NSPoint(x: b.x, y: b.y ?? page.bounds(for: .cropBox).maxY))) }
            pageChanged(); scaleChanged(); modeChanged()
            if !pdf.isEncrypted, let page = pdf.page(at: 0) { History.shared.saveCover(page, for: b.id) }   // no pictures of protected files
        }
    }

    func closed() {
        guard loaded else { return }
        remember()
        searching?.cancel()
        sidebar.clear()
        pages.document = nil   // PDFKit can hold on to a closed view, and with it the whole book
    }

    // MARK: Place in the book

    @objc private func pageChanged() {
        guard let page = pages.currentPage, page.document === pdf else { return }
        pageField.stringValue = "\(pdf.index(for: page) + 1)"
    }
    @objc private func scaleChanged() { zoomLabel.title = "\(Int((pages.scaleFactor * 100).rounded()))%"; hideBubble() }
    func refreshBar() { save.isEnabled = doc.isDocumentEdited }

    private func place() -> Book? {
        guard var b = book else { return nil }
        if let d = pages.currentDestination, let page = d.page, page.document === pages.document, let i = pages.document?.index(for: page), i != NSNotFound {
            (b.top, b.x, b.y) = (i, d.point.x, d.point.y)
        }
        if let page = pages.currentPage, page.document === pdf { b.page = pdf.index(for: page) }
        b.mode = pages.displayMode.rawValue
        b.cover = pages.displaysAsBook
        b.scale = pages.autoScales ? nil : pages.scaleFactor
        if let url = doc.fileURL { b.path = url.standardizedFileURL.path }
        return b
    }

    func remember() {
        guard loaded, pages.document != nil, let b = place() else { return }
        book = b
        History.shared.update(b)
    }

    // MARK: View

    func setMode(_ i: Int) {
        let page = pages.currentPage
        pages.displayMode = Self.modes[i].mode
        if let page { pages.go(to: page) }
        modeChanged()
    }
    private func modeChanged() {
        let i = Self.modes.firstIndex { $0.mode == pages.displayMode } ?? 0
        modeButton.image = Look.symbol(Self.modes[i].icon)
        tools.show(mode: i)
    }
    @objc func menuMode(_ sender: NSMenuItem) { setMode(sender.tag) }
    @objc func toggleCover(_ sender: Any?) {
        let page = pages.currentPage
        pages.displaysAsBook.toggle()
        if let page { pages.go(to: page) }
    }

    @objc func zoomIn(_ sender: Any?) { pages.autoScales = false; pages.zoomIn(sender) }
    @objc func zoomOut(_ sender: Any?) { pages.autoScales = false; pages.zoomOut(sender) }
    @objc func actualSize(_ sender: Any?) { zoom(to: 1) }
    @objc func zoomToFit(_ sender: Any?) { pages.autoScales = true }
    private func zoom(to s: CGFloat) { pages.autoScales = false; pages.scaleFactor = s }

    private func popUp(_ menu: NSMenu, under v: NSView) { menu.popUp(positioning: nil, at: NSPoint(x: 0, y: v.isFlipped ? v.bounds.maxY + 6 : -6), in: v) }
    private func zoomMenu() -> NSMenu {
        let m = NSMenu()
        m.addItem(ActionItem("Fit to Window") { [unowned self] in zoomToFit(nil) })
        m.addItem(.separator())
        for p in [50, 75, 100, 125, 150, 200, 300] { m.addItem(ActionItem("\(p)%") { [unowned self] in zoom(to: CGFloat(p) / 100) }) }
        return m
    }
    private func modeMenu() -> NSMenu {
        let m = NSMenu()
        for (i, x) in Self.modes.enumerated() {
            let item = ActionItem(x.name) { [unowned self] in setMode(i) }
            item.image = Look.symbol(x.icon, 13); item.state = x.mode == pages.displayMode ? .on : .off
            m.addItem(item)
        }
        m.addItem(.separator())
        m.addItem(withTitle: "Cover on Its Own Page", action: #selector(toggleCover), keyEquivalent: "").target = self
        return m
    }

    @objc func flipSidebar(_ sender: Any?) { sidebar.flip() }
    @objc func flipTools(_ sender: Any?) {
        tools.isHidden.toggle()
        UserDefaults.standard.set(tools.isHidden, forKey: "toolsHidden")
    }
    @objc func showNotes(_ sender: Any?) { sidebar.open(.notes) }

    /// Just the pages: both side panels away, or back.
    @objc func readMode(_ sender: Any?) {
        let reading = tools.isHidden && !sidebar.isOpen
        tools.isHidden = !reading
        UserDefaults.standard.set(tools.isHidden, forKey: "toolsHidden")
        reading ? sidebar.open(.contents) : sidebar.shut()
    }

    @objc func goBack(_ sender: Any?) { pages.goBack(sender) }
    @objc func goForward(_ sender: Any?) { pages.goForward(sender) }
    @objc func goToPage(_ sender: Any?) { view.window?.makeFirstResponder(pageField) }
    @objc private func typedPage() {
        guard view.window?.firstResponder === pageField.currentEditor() || pageField.currentEditor() == nil else { return }
        if let n = Int(pageField.stringValue.trimmingCharacters(in: .whitespaces)), let page = pdf.page(at: min(max(n, 1), pdf.pageCount) - 1) { pages.go(to: page) }
        pageChanged()
        view.window?.makeFirstResponder(pages)
    }

    // MARK: Highlights and notes

    private var selected: Bool { pages.currentSelection?.string?.isEmpty == false }

    @discardableResult
    func mark(_ type: PDFAnnotationSubtype, ink: Ink) -> [(PDFAnnotation, PDFPage)] {
        guard let s = pages.currentSelection, s.string?.isEmpty == false, doc.mayEdit() else { return [] }
        Ink.current = ink
        let new = marks(for: s, type: type, color: ink.color)
        doc.undoManager?.beginUndoGrouping()
        new.forEach { doc.add($0.0, to: $0.1) }
        doc.undoManager?.setActionName(type == .underline ? "Underline" : type == .strikeOut ? "Strikethrough" : "Highlight")
        doc.undoManager?.endUndoGrouping()
        pages.clearSelection()
        tools.showInk()
        return new
    }

    private func apply(_ t: Tool) {
        switch t {
        case .highlight: mark(.highlight, ink: .current)
        case .underline: mark(.underline, ink: .current)
        case .strike: mark(.strikeOut, ink: .current)
        case .note: if let (a, page) = mark(.highlight, ink: .current).last { edit(a, on: page) }
        }
    }

    /// With text selected, does it. Without, switches the tool on or off.
    func use(_ t: Tool) { if selected { apply(t) } else { tool = tool == t ? nil : t; view.window?.makeFirstResponder(pages) } }

    @objc func highlight(_ sender: Any?) { use(.highlight) }
    @objc func underline(_ sender: Any?) { use(.underline) }
    @objc func strikethrough(_ sender: Any?) { use(.strike) }
    @objc func addNote(_ sender: Any?) { use(.note) }
    @objc func pickInk(_ sender: NSMenuItem) { pick(Ink(rawValue: sender.tag) ?? .yellow) }
    func pick(_ ink: Ink) {
        Ink.current = ink
        tools.showInk()
        if selected { apply(.highlight) } else if tool == nil || tool == .note { tool = .highlight }
    }

    private func toolChanged() {
        tools.show(tool: tool)
        let text: String? = switch tool {
        case .highlight: "Select text to highlight it"
        case .underline: "Select text to underline it"
        case .strike: "Select text to strike it through"
        case .note: "Click where the note should go"
        case nil: nil
        }
        hint.isHidden = text == nil
        hintText.stringValue = (text ?? "") + "  ·  Esc to stop"
        hideBubble()
    }

    func selectionFinished() {
        guard selected else { return }
        if let tool, tool != .note { apply(tool) } else { showBubble() }
    }
    func stopMarking() -> Bool { defer { if tool != nil { tool = nil } }; return tool != nil }

    /// The small bar next to selected text.
    private func showBubble() {
        guard let s = pages.currentSelection, let page = s.pages.first, let host = bubble.superview else { return }
        let r = host.convert(pages.convert(s.bounds(for: page), from: page), from: pages), size = bubble.fittingSize
        let above = r.maxY + 10 + size.height < host.bounds.height
        bubble.frame = NSRect(x: min(max(r.midX - size.width / 2, 8), max(host.bounds.width - size.width - 8, 8)),
                              y: above ? r.maxY + 10 : max(r.minY - 10 - size.height, 8), width: size.width, height: size.height)
        bubble.isHidden = false
    }
    @objc private func hideBubble() { bubble.isHidden = true }
    @objc private func selectionChanged() { if !selected { hideBubble() } }

    func addSticky(at spot: (page: PDFPage, point: NSPoint)?) {
        guard let (page, p) = spot, doc.mayEdit() else { return }
        let box = page.bounds(for: .cropBox)
        let a = PDFAnnotation(bounds: NSRect(x: min(max(p.x - 12, box.minX), box.maxX - 24), y: min(max(p.y - 12, box.minY), box.maxY - 24), width: 24, height: 24), forType: .text, withProperties: nil)
        a.color = Ink.current.color
        a.iconType = .note
        doc.add(a, to: page)
        doc.undoManager?.setActionName("Add Note")
        edit(a, on: page)
    }

    func edit(_ a: PDFAnnotation, on page: PDFPage) {
        NoteEditor(doc, a).show(at: pages.convert(a.bounds, from: page).intersection(pages.bounds), in: pages)
    }
    func erase(_ a: PDFAnnotation, on page: PDFPage) { if doc.mayEdit() { doc.remove(a, from: page) } }

    func marksChanged(on page: PDFPage) { pages.annotationsChanged(on: page); sidebar.marksChanged() }
    func formTouched() { doc.updateChangeCount(.changeDone) }

    // MARK: Search

    @objc func find(_ sender: Any?) { sidebar.open(.search) }
    @objc func findNext(_ sender: Any?) { step(1) }
    @objc func findPrevious(_ sender: Any?) { step(-1) }

    func search(for typed: String) {
        let text = typed.trimmingCharacters(in: .whitespaces)
        if text == query, !hits.isEmpty { return step(1) }   // Return again: next match
        searching?.cancel()
        query = text; hits = []; hit = -1
        guard !text.isEmpty, let url = doc.fileURL else { pages.clearSelection(); return sidebar.searched("") }
        sidebar.searched("Searching…")
        let from = pages.currentPage.map(pdf.index(for:)) ?? 0, password = doc.password
        searching = Task { [weak self] in
            let work = Task.detached { await Folio.search(url, password: password, for: text) }
            let found = await withTaskCancellationHandler { await work.value } onCancel: { work.cancel() }
            guard let self, !Task.isCancelled else { return }
            hits = found
            sidebar.searched(found.isEmpty ? "“\(text)” not found" : "")
            if !found.isEmpty { go(toHit: found.firstIndex { $0.page >= from } ?? 0) }
        }
    }

    private func step(_ by: Int) { if !hits.isEmpty { go(toHit: (hit + by + hits.count) % hits.count) } }

    func go(toHit i: Int) {
        guard hits.indices.contains(i), let page = pdf.page(at: hits[i].page), let s = page.selection(for: hits[i].range) else { return }
        hit = i
        pages.setCurrentSelection(s, animate: true)
        pages.go(to: s.bounds(for: page).insetBy(dx: 0, dy: -120), on: page)
        sidebar.showHit(i, of: hits.count)
    }

    // MARK: Share

    func share(from v: NSView) {
        guard let url = doc.fileURL else { return }
        NSSharingServicePicker(items: [url]).show(relativeTo: v.bounds, of: v, preferredEdge: .minX)
    }
    func reveal() { if let url = doc.fileURL { NSWorkspace.shared.activateFileViewerSelecting([url]) } }
    func printPages() { doc.printDocument(nil) }

    // MARK: Menus

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        switch item.action {
        case #selector(menuMode): item.state = Self.modes[item.tag].mode == pages.displayMode ? .on : .off
        case #selector(toggleCover):
            item.state = pages.displaysAsBook ? .on : .off
            return pages.displayMode == .twoUp || pages.displayMode == .twoUpContinuous
        case #selector(zoomToFit): item.state = pages.autoScales ? .on : .off
        case #selector(flipSidebar): item.title = sidebar.isOpen ? "Hide Navigation" : "Show Navigation"
        case #selector(flipTools): item.title = tools.isHidden ? "Show Tools" : "Hide Tools"
        case #selector(highlight): item.state = tool == .highlight ? .on : .off
        case #selector(underline): item.state = tool == .underline ? .on : .off
        case #selector(strikethrough): item.state = tool == .strike ? .on : .off
        case #selector(addNote): item.state = tool == .note ? .on : .off
        case #selector(pickInk): item.state = item.tag == Ink.current.rawValue ? .on : .off
        case #selector(findNext), #selector(findPrevious): return !hits.isEmpty
        case #selector(goBack): return pages.canGoBack
        case #selector(goForward): return pages.canGoForward
        default: break
        }
        return true
    }
}

@MainActor func inkMenu() -> NSMenu {
    let menu = NSMenu()
    for ink in Ink.allCases {
        let i = menu.addItem(withTitle: ink.name, action: #selector(ReaderController.pickInk), keyEquivalent: "")
        i.tag = ink.rawValue; i.image = ink.dot
    }
    return menu
}
