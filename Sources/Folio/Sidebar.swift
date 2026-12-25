import AppKit
import PDFKit

/// The left side: a strip of icons, and the panel the chosen one opens. Panels are only built when you look at them.
final class Sidebar: NSViewController, NSOutlineViewDataSource, NSOutlineViewDelegate {
    enum Panel: Int, CaseIterable {
        case pages, contents, notes, search
        var name: String { ["Pages", "Contents", "Notes", "Search"][rawValue] }
        var icon: String { ["rectangle.grid.1x2", "list.bullet.indent", "text.bubble", "magnifyingglass"][rawValue] }
    }

    /// Holds page numbers rather than PDFKit objects, so it never keeps a closed or reverted document alive.
    final class Node {
        let title: String, detail: String, children: [Node], page: Int?, point: NSPoint, color: NSColor?
        init(title: String, detail: String = "", children: [Node] = [], page: Int?, point: NSPoint, color: NSColor? = nil) {
            self.title = title; self.detail = detail; self.children = children; self.page = page; self.point = point; self.color = color
        }
    }

    private unowned let owner: ReaderController
    private var rail: [Btn] = []
    private let panel = Fill(Look.surface), holder = NSView(), heading = label("", size: 14, weight: .semibold)
    private let field = NSSearchField(), status = label("", size: 12, color: .secondaryLabelColor)
    private let empty = label("", color: .secondaryLabelColor)
    private let list = NSOutlineView()
    private var nodes: [Node] = [], hitNodes: [Node] = []
    private var shownPanel: Panel?
    private var moving = false      // selecting a row from code, not a click

    var isOpen: Bool { shownPanel != nil }

    init(_ owner: ReaderController) { self.owner = owner; super.init(nibName: nil, bundle: nil) }
    required init?(coder: NSCoder) { fatalError() }

    override func loadView() {
        rail = Panel.allCases.map { p in Btn(Look.symbol(p.icon, 16), tip: p.name, width: 36, height: 36) { [unowned self] in shownPanel == p ? shut() : open(p) } }
        let icons = NSStackView(views: rail)
        icons.orientation = .vertical; icons.spacing = 4
        let railBox = Fill(Look.surface)
        railBox.pin(icons, top: 10, left: 6, bottom: nil, right: 6)

        let column = NSTableColumn(); list.addTableColumn(column); list.outlineTableColumn = column
        list.headerView = nil; list.style = .plain; list.backgroundColor = .clear; list.indentationPerLevel = 12
        list.dataSource = self; list.delegate = self; list.target = self; list.action = #selector(go)
        empty.alignment = .center; empty.maximumNumberOfLines = 0; empty.lineBreakMode = .byWordWrapping
        field.placeholderString = "Search this PDF"
        field.sendsWholeSearchString = true; field.target = self; field.action = #selector(typed)

        let close = Btn(Look.symbol("xmark", 11), tip: "Close panel", width: 24, height: 24) { [unowned self] in shut() }
        let top = NSStackView(views: [heading, NSView(), close])
        let head = NSStackView(views: [top, field, status])
        head.orientation = .vertical; head.alignment = .leading; head.spacing = 8
        for v in [top, field] { v.widthAnchor.constraint(equalTo: head.widthAnchor).isActive = true }
        panel.pin(head, top: 12, left: 14, bottom: nil, right: 10)
        panel.pin(holder, top: nil)
        holder.topAnchor.constraint(equalTo: head.bottomAnchor, constant: 8).isActive = true
        panel.widthAnchor.constraint(equalToConstant: 236).isActive = true

        let line = Fill.line(vertical: true)
        let row = NSStackView(views: [railBox, line, panel])
        row.spacing = 0; row.alignment = .top
        for v in row.arrangedSubviews { v.heightAnchor.constraint(equalTo: row.heightAnchor).isActive = true }
        panel.isHidden = true
        view = row
    }

    // MARK: Panels

    /// Opens the way it was last left. Books with a table of contents start there.
    func restore() {
        guard shownPanel == nil, !UserDefaults.standard.bool(forKey: "navigationHidden") else { return }
        open(owner.pdf.outlineRoot?.numberOfChildren ?? 0 > 0 ? .contents : .pages)
    }

    func open(_ p: Panel) {
        shownPanel = p
        UserDefaults.standard.set(false, forKey: "navigationHidden")
        panel.isHidden = false
        reload()
        if p == .search { view.window?.makeFirstResponder(field) }
    }

    func shut() {
        clear()
        UserDefaults.standard.set(true, forKey: "navigationHidden")
        view.window?.makeFirstResponder(owner.pages)
    }
    func flip() { isOpen ? shut() : open(owner.pdf.outlineRoot?.numberOfChildren ?? 0 > 0 ? .contents : .pages) }

    /// Puts the panel away and frees what it held.
    func clear() {
        shownPanel = nil
        panel.isHidden = true
        rail.forEach { $0.on = false }
        holder.subviews.forEach { $0.removeFromSuperview() }
        nodes = []; list.reloadData()
    }

    func marksChanged() { if shownPanel == .notes { reload() } }

    private func reload() {
        guard let p = shownPanel else { return }
        for (i, b) in rail.enumerated() { b.on = i == p.rawValue }
        heading.stringValue = p.name
        field.isHidden = p != .search; status.isHidden = p != .search
        holder.subviews.forEach { $0.removeFromSuperview() }
        list.usesAutomaticRowHeights = p != .search     // thousands of matches: fixed rows are instant
        list.rowHeight = p == .search ? 52 : 28
        switch p {
        case .pages:
            nodes = []
            let thumbs = PDFThumbnailView()
            thumbs.pdfView = owner.pages; thumbs.thumbnailSize = NSSize(width: 130, height: 170); thumbs.backgroundColor = .clear
            fill(thumbs)
        case .contents:
            nodes = children(of: owner.pdf.outlineRoot)
            showList(orSay: "This PDF has no table of contents.")
            if nodes.count == 1 { list.expandItem(nodes[0]) }
        case .notes:
            nodes = notes()
            showList(orSay: "Highlights and notes you add appear here.")
        case .search:
            nodes = hitNodes
            showList(orSay: "")
        }
    }

    private func showList(orSay message: String) {
        list.reloadData()
        guard !nodes.isEmpty else {
            empty.stringValue = message
            holder.pin(empty, top: 32, left: 20, bottom: nil, right: 20)
            return
        }
        let scroll = NSScrollView()
        scroll.documentView = list; scroll.hasVerticalScroller = true; scroll.drawsBackground = false
        fill(scroll)
    }

    private func fill(_ v: NSView) { v.translatesAutoresizingMaskIntoConstraints = true; v.frame = holder.bounds; v.autoresizingMask = [.width, .height]; holder.addSubview(v) }

    private func children(of o: PDFOutline?) -> [Node] {
        guard let o else { return [] }
        return (0..<o.numberOfChildren).compactMap { o.child(at: $0) }.map {
            let d = $0.destination ?? ($0.action as? PDFActionGoTo)?.destination
            return Node(title: $0.label ?? "Untitled", children: children(of: $0), page: d?.page.map(owner.pdf.index(for:)), point: d?.point ?? .zero)
        }
    }

    private func notes() -> [Node] {
        (0..<owner.pdf.pageCount).flatMap { i -> [Node] in
            guard let page = owner.pdf.page(at: i) else { return [] }
            return page.annotations.filter(isMark).sorted { $0.bounds.maxY > $1.bounds.maxY }.map { a in
                let marked = markedText(a, on: page), note = a.contents ?? ""
                return Node(title: note.isEmpty ? marked ?? "Note" : note, detail: "Page \(i + 1)" + (note.isEmpty ? "" : marked.map { " · \($0)" } ?? ""),
                            page: i, point: NSPoint(x: a.bounds.minX, y: a.bounds.maxY + 80), color: a.color)
            }
        }
    }

    // MARK: Search

    @objc private func typed() { owner.search(for: field.stringValue) }

    /// New results, or a message while there are none.
    func searched(_ message: String) {
        hitNodes = owner.hits.map { Node(title: $0.snippet, detail: "Page \($0.page + 1)", page: $0.page, point: .zero) }
        status.stringValue = message
        if shownPanel == .search { reload() }
    }

    func showHit(_ i: Int, of n: Int) {
        status.stringValue = "\(i + 1) of \(n)"
        guard shownPanel == .search, i < list.numberOfRows else { return }
        moving = true
        list.selectRowIndexes([i], byExtendingSelection: false); list.scrollRowToVisible(i)
        moving = false
    }

    // MARK: List

    @objc private func go() {
        guard !moving, let node = list.item(atRow: list.clickedRow) as? Node else { return }
        if shownPanel == .search { return owner.go(toHit: list.clickedRow) }
        guard let i = node.page, let page = owner.pdf.page(at: i) else { return }
        owner.pages.go(to: PDFDestination(page: page, at: node.point))
    }

    func outlineView(_ v: NSOutlineView, numberOfChildrenOfItem item: Any?) -> Int { ((item as? Node)?.children ?? nodes).count }
    func outlineView(_ v: NSOutlineView, child i: Int, ofItem item: Any?) -> Any { ((item as? Node)?.children ?? nodes)[i] }
    func outlineView(_ v: NSOutlineView, isItemExpandable item: Any) -> Bool { (item as? Node)?.children.isEmpty == false }

    func outlineView(_ v: NSOutlineView, viewFor column: NSTableColumn?, item: Any) -> NSView? {
        guard let node = item as? Node else { return nil }
        let title = label(node.title)
        title.toolTip = node.title
        let texts = NSStackView(views: node.detail.isEmpty ? [title] : [title, label(node.detail, size: 11, color: .secondaryLabelColor)])
        texts.orientation = .vertical; texts.alignment = .leading; texts.spacing = 2
        texts.edgeInsets = NSEdgeInsets(top: 6, left: 0, bottom: 6, right: 0)
        if shownPanel == .contents { return texts }
        title.maximumNumberOfLines = 2; title.lineBreakMode = .byWordWrapping; title.cell?.truncatesLastVisibleLine = true
        guard let color = node.color else { title.font = .systemFont(ofSize: 12); return texts }
        let bar = Fill(color, radius: 1.5)
        bar.widthAnchor.constraint(equalToConstant: 3).isActive = true
        let row = NSStackView(views: [bar, texts]); row.spacing = 8
        return row
    }
}
