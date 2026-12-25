import AppKit
import PDFKit

private extension NSToolbarItem.Identifier {
    static let mode = Self("mode"), zoom = Self("zoom"), ink = Self("ink"), note = Self("note"), find = Self("find")
}

/// One PDF window (or tab).
final class ReaderController: NSWindowController, NSWindowDelegate, NSToolbarDelegate, NSMenuItemValidation {
    static let modes: [(mode: PDFDisplayMode, name: String, icon: String)] = [
        (.singlePageContinuous, "Scroll", "arrow.up.and.down.text.horizontal"),
        (.singlePage, "Single Page", "doc"),
        (.twoUpContinuous, "Two Pages, Scroll", "square.grid.2x2"),
        (.twoUp, "Two Pages", "book"),
    ]

    let pages = PageView()
    private lazy var sidebar = Sidebar(self)
    private var sidebarItem: NSSplitViewItem!
    private var modeGroup: NSToolbarItemGroup?, inkItem: NSMenuToolbarItem?, findItem: NSSearchToolbarItem?
    private var book: Book?
    private var marking = false { didSet { inkItem?.image = Self.symbol("highlighter", tint: marking ? Ink.current.color : nil) } }
    private var hits: [Hit] = [], hit = -1, query = "", searching: Task<Void, Never>?

    private unowned let doc: Document
    var pdf: PDFDocument { doc.pdf }

    init(_ document: Document) {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1000, height: 860),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: true)
        doc = document   // `document` itself is set by addWindowController
        super.init(window: window)
        window.tabbingMode = .preferred
        window.tabbingIdentifier = "pdf"
        window.minSize = NSSize(width: 560, height: 400)
        window.delegate = self

        pages.owner = self
        pages.backgroundColor = .underPageBackgroundColor
        let main = NSViewController(); main.view = pages
        NotificationCenter.default.addObserver(self, selector: #selector(pageChanged), name: .PDFViewPageChanged, object: pages)
        let split = NSSplitViewController()
        sidebarItem = NSSplitViewItem(sidebarWithViewController: sidebar)
        sidebarItem.minimumThickness = 200; sidebarItem.maximumThickness = 420
        sidebarItem.isCollapsed = !UserDefaults.standard.bool(forKey: "sidebar")
        split.addSplitViewItem(sidebarItem)
        split.addSplitViewItem(NSSplitViewItem(viewController: main))
        window.contentViewController = split
        window.setContentSize(NSSize(width: 1000, height: 860))
        window.center()
        windowFrameAutosaveName = "Reader"

        let bar = NSToolbar(identifier: "reader")
        bar.delegate = self; bar.displayMode = .iconOnly
        window.toolbar = bar
        window.toolbarStyle = .unified

        load()
    }
    required init?(coder: NSCoder) { fatalError() }

    /// Shows the document at the place it was left.
    func load() {
        let first = book == nil
        if let url = doc.fileURL { book = first ? History.shared.open(url, pages: pdf.pageCount) : place() }
        let b = book ?? Book(path: "")
        pages.document = pdf
        pages.displaysAsBook = b.cover
        pages.displayMode = PDFDisplayMode(rawValue: b.mode) ?? .singlePageContinuous
        if let s = b.scale { pages.scaleFactor = s } else { pages.autoScales = true }
        modeGroup?.selectedIndex = Self.modes.firstIndex { $0.mode == pages.displayMode } ?? 0
        hits = []; query = ""
        DispatchQueue.main.async { [self] in   // after the window has its real size
            if let page = pdf.page(at: b.top) { pages.go(to: PDFDestination(page: page, at: NSPoint(x: b.x, y: b.y ?? page.bounds(for: .cropBox).maxY))) }
            window?.makeFirstResponder(pages)
            pageChanged()
            if !sidebarItem.isCollapsed { sidebar.appear() }
            if !pdf.isEncrypted, let page = pdf.page(at: 0) { History.shared.saveCover(page, for: b.id) }   // no pictures of protected files
        }
    }

    // MARK: Place in the book

    @objc private func pageChanged() {
        guard let page = pages.currentPage else { return }
        window?.subtitle = "Page \(pdf.index(for: page) + 1) of \(pdf.pageCount)"
    }

    private func place() -> Book? {
        guard var b = book else { return nil }
        if let d = pages.currentDestination, let page = d.page, page.document === pages.document, let i = pages.document?.index(for: page), i != NSNotFound {
            (b.top, b.x, b.y) = (i, d.point.x, d.point.y)
        }
        if let page = pages.currentPage { b.page = pdf.index(for: page) }
        b.mode = pages.displayMode.rawValue
        b.cover = pages.displaysAsBook
        b.scale = pages.autoScales ? nil : pages.scaleFactor
        if let url = doc.fileURL { b.path = url.standardizedFileURL.path }
        return b
    }

    func remember() {
        guard let b = place() else { return }
        book = b
        History.shared.update(b)
    }

    func windowDidResignKey(_ n: Notification) { remember() }

    func windowWillClose(_ n: Notification) {
        remember()
        searching?.cancel()
        sidebar.disappear()
        pages.document = nil   // PDFKit can hold on to a closed view, and with it the whole book
        if NSDocumentController.shared.documents.allSatisfy({ $0 === doc }) { Home.shared.show() }
    }

    /// The + in the tab bar.
    override func newWindowForTab(_ sender: Any?) { Home.shared.show() }

    // MARK: View

    func setMode(_ i: Int) {
        let page = pages.currentPage
        pages.displayMode = Self.modes[i].mode
        modeGroup?.selectedIndex = i
        if let page { pages.go(to: page) }
    }
    @objc func menuMode(_ sender: NSMenuItem) { setMode(sender.tag) }
    @objc private func barMode(_ sender: NSToolbarItemGroup) { setMode(sender.selectedIndex) }
    @objc func toggleCover(_ sender: Any?) {
        let page = pages.currentPage
        pages.displaysAsBook.toggle()
        if let page { pages.go(to: page) }
    }

    @objc func zoomIn(_ sender: Any?) { pages.autoScales = false; pages.zoomIn(sender) }
    @objc func zoomOut(_ sender: Any?) { pages.autoScales = false; pages.zoomOut(sender) }
    @objc func actualSize(_ sender: Any?) { pages.autoScales = false; pages.scaleFactor = 1 }
    @objc func zoomToFit(_ sender: Any?) { pages.autoScales = true }
    @objc private func barZoom(_ sender: NSToolbarItemGroup) { [zoomOut, zoomToFit, zoomIn][sender.selectedIndex](sender) }

    @objc func flipSidebar(_ sender: Any?) { showSidebar(sidebarItem.isCollapsed) }
    @objc func showNotes(_ sender: Any?) { showSidebar(true); sidebar.select(2) }
    private func showSidebar(_ on: Bool) {
        sidebarItem.animator().isCollapsed = !on
        UserDefaults.standard.set(on, forKey: "sidebar")
        on ? sidebar.appear() : sidebar.disappear()
    }

    @objc func goBack(_ sender: Any?) { pages.goBack(sender) }
    @objc func goForward(_ sender: Any?) { pages.goForward(sender) }
    @objc func goToPage(_ sender: Any?) {
        guard let window else { return }
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 120, height: 24))
        let alert = NSAlert()
        alert.messageText = "Go to page"
        alert.informativeText = "1 to \(pdf.pageCount)"
        alert.addButton(withTitle: "Go"); alert.addButton(withTitle: "Cancel")
        alert.accessoryView = field
        alert.window.initialFirstResponder = field
        alert.beginSheetModal(for: window) { [self] r in
            guard r == .alertFirstButtonReturn, let n = Int(field.stringValue.trimmingCharacters(in: .whitespaces)), let page = pdf.page(at: min(max(n, 1), pdf.pageCount) - 1) else { return }
            pages.go(to: page)
        }
    }

    // MARK: Highlights and notes

    @discardableResult
    func mark(_ type: PDFAnnotationSubtype, ink: Ink) -> [(PDFAnnotation, PDFPage)] {
        guard let s = pages.currentSelection, s.string?.isEmpty == false, doc.mayEdit() else { return [] }
        Ink.current = ink
        let new = marks(for: s, type: type, color: ink.color)
        doc.undoManager?.beginUndoGrouping()
        new.forEach { doc.add($0.0, to: $0.1) }
        doc.undoManager?.setActionName(type == .underline ? "Underline" : "Highlight")
        doc.undoManager?.endUndoGrouping()
        pages.clearSelection()
        return new
    }

    /// With text selected, highlights it. Without, turns the highlighter on or off.
    @objc func highlight(_ sender: Any?) {
        if pages.currentSelection?.string?.isEmpty == false { mark(.highlight, ink: .current) } else { marking.toggle() }
    }
    @objc func underline(_ sender: Any?) { mark(.underline, ink: .current) }
    @objc func pickInk(_ sender: NSMenuItem) {
        Ink.current = Ink(rawValue: sender.tag) ?? .yellow
        if pages.currentSelection?.string?.isEmpty == false { mark(.highlight, ink: .current) } else { marking = true }
    }

    func selectionFinished() { if marking { mark(.highlight, ink: .current) } }
    func stopMarking() -> Bool { defer { marking = false }; return marking }

    /// With text selected, highlights it and opens a note. Without, puts a sticky note on the page.
    @objc func addNote(_ sender: Any?) {
        if pages.currentSelection?.string?.isEmpty == false {
            if let (a, page) = mark(.highlight, ink: .current).last { edit(a, on: page) }
        } else {
            let middle = NSPoint(x: pages.bounds.midX, y: pages.bounds.midY)
            addSticky(at: pages.page(for: middle, nearest: true).map { ($0, pages.convert(middle, to: $0)) })
        }
    }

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

    @objc func find(_ sender: Any?) { findItem?.beginSearchInteraction() }
    @objc func findNext(_ sender: Any?) { step(1) }
    @objc func findPrevious(_ sender: Any?) { step(-1) }

    @objc private func searched(_ field: NSSearchField) {
        let text = field.stringValue.trimmingCharacters(in: .whitespaces)
        if text == query, !hits.isEmpty { return step(1) }   // Return again: next match
        searching?.cancel()
        query = text; hits = []; hit = -1
        guard !text.isEmpty, let url = doc.fileURL else { pages.clearSelection(); return pageChanged() }
        window?.subtitle = "Searching…"
        let from = pages.currentPage.map(pdf.index(for:)) ?? 0, password = doc.password
        searching = Task { [weak self] in
            let work = Task.detached { await search(url, password: password, for: text) }
            let found = await withTaskCancellationHandler { await work.value } onCancel: { work.cancel() }
            guard let self, !Task.isCancelled else { return }
            hits = found
            guard !found.isEmpty else { window?.subtitle = "“\(text)” not found"; return }
            hit = (found.firstIndex { $0.page >= from } ?? 0) - 1
            step(1)
        }
    }

    private func step(_ by: Int) {
        guard !hits.isEmpty else { return }
        hit = (hit + by + hits.count) % hits.count
        guard let page = pdf.page(at: hits[hit].page), let s = page.selection(for: hits[hit].range) else { return }
        pages.setCurrentSelection(s, animate: true)
        pages.go(to: s.bounds(for: page).insetBy(dx: 0, dy: -120), on: page)
        window?.subtitle = "Match \(hit + 1) of \(hits.count) · page \(hits[hit].page + 1)"
    }

    // MARK: Menus and toolbar

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        let selected = pages.currentSelection?.string?.isEmpty == false
        switch item.action {
        case #selector(menuMode): item.state = Self.modes[item.tag].mode == pages.displayMode ? .on : .off
        case #selector(toggleCover):
            item.state = pages.displaysAsBook ? .on : .off
            return pages.displayMode == .twoUp || pages.displayMode == .twoUpContinuous
        case #selector(zoomToFit): item.state = pages.autoScales ? .on : .off
        case #selector(flipSidebar): item.title = sidebarItem.isCollapsed ? "Show Sidebar" : "Hide Sidebar"
        case #selector(highlight): item.title = selected ? "Highlight" : marking ? "Stop Highlighting" : "Highlight as You Select"
        case #selector(underline): return selected
        case #selector(pickInk): item.state = item.tag == Ink.current.rawValue ? .on : .off
        case #selector(findNext), #selector(findPrevious): return !hits.isEmpty
        case #selector(goBack): return pages.canGoBack
        case #selector(goForward): return pages.canGoForward
        default: break
        }
        return true
    }

    private static func symbol(_ name: String, tint: NSColor? = nil) -> NSImage {
        let image = NSImage(systemSymbolName: name, accessibilityDescription: nil)!
        return tint.flatMap { image.withSymbolConfiguration(.init(paletteColors: [$0])) } ?? image
    }

    func toolbarDefaultItemIdentifiers(_ t: NSToolbar) -> [NSToolbarItem.Identifier] {
        [.init("sidebar"), .sidebarTrackingSeparator, .flexibleSpace, .mode, .zoom, .ink, .note, .find]
    }
    func toolbarAllowedItemIdentifiers(_ t: NSToolbar) -> [NSToolbarItem.Identifier] { toolbarDefaultItemIdentifiers(t) }

    func toolbar(_ t: NSToolbar, itemForItemIdentifier id: NSToolbarItem.Identifier, willBeInsertedIntoToolbar: Bool) -> NSToolbarItem? {
        func button(_ item: NSToolbarItem, _ name: String, _ icon: String, _ action: Selector) -> NSToolbarItem {
            item.label = name; item.toolTip = name; item.image = Self.symbol(icon); item.target = self; item.action = action; item.isBordered = true
            return item
        }
        switch id {
        case .mode:
            let g = NSToolbarItemGroup(itemIdentifier: id, images: Self.modes.map { Self.symbol($0.icon) }, selectionMode: .selectOne,
                                       labels: Self.modes.map(\.name), target: self, action: #selector(barMode))
            for (item, m) in zip(g.subitems, Self.modes) { item.toolTip = m.name }
            g.label = "View"; g.selectedIndex = Self.modes.firstIndex { $0.mode == pages.displayMode } ?? 0
            modeGroup = g
            return g
        case .zoom:
            let names = ["Zoom Out", "Zoom to Fit", "Zoom In"]
            let g = NSToolbarItemGroup(itemIdentifier: id, images: ["minus.magnifyingglass", "arrow.left.and.right.square", "plus.magnifyingglass"].map { Self.symbol($0) },
                                       selectionMode: .momentary, labels: names, target: self, action: #selector(barZoom))
            for (item, n) in zip(g.subitems, names) { item.toolTip = n }
            g.label = "Zoom"
            return g
        case .ink:
            let item = NSMenuToolbarItem(itemIdentifier: id)
            item.menu = inkMenu(); inkItem = item
            return button(item, "Highlight", "highlighter", #selector(highlight))
        case .note: return button(NSToolbarItem(itemIdentifier: id), "Add Note", "note.text.badge.plus", #selector(addNote))
        case .find:
            let item = NSSearchToolbarItem(itemIdentifier: id)
            item.searchField.sendsWholeSearchString = true
            item.searchField.target = self; item.searchField.action = #selector(searched)
            item.preferredWidthForSearchField = 180
            findItem = item
            return item
        default: return id.rawValue == "sidebar" ? button(NSToolbarItem(itemIdentifier: id), "Sidebar", "sidebar.left", #selector(flipSidebar)) : nil
        }
    }
}

@MainActor func inkMenu() -> NSMenu {
    let menu = NSMenu()
    for ink in Ink.allCases {
        let i = menu.addItem(withTitle: ink.name, action: #selector(ReaderController.pickInk), keyEquivalent: "")
        i.tag = ink.rawValue; i.image = ink.dot
    }
    menu.addItem(.separator())
    menu.addItem(withTitle: "Underline", action: #selector(ReaderController.underline), keyEquivalent: "")
    return menu
}
