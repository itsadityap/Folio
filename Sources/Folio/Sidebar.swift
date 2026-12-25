import AppKit
import PDFKit

/// Pages, table of contents, and your notes. Each is only built when you look at it.
final class Sidebar: NSViewController, NSOutlineViewDataSource, NSOutlineViewDelegate {
    /// Holds page numbers rather than PDFKit objects, so it never keeps a closed or reverted document alive.
    final class Node {
        let title: String, detail: String, children: [Node], page: Int?, point: NSPoint, color: NSColor?
        init(title: String, detail: String = "", children: [Node] = [], page: Int?, point: NSPoint, color: NSColor? = nil) {
            self.title = title; self.detail = detail; self.children = children; self.page = page; self.point = point; self.color = color
        }
    }

    private unowned let owner: ReaderController
    private let tabs = NSSegmentedControl(labels: ["Pages", "Contents", "Notes"], trackingMode: .selectOne, target: nil, action: nil)
    private let holder = NSView()
    private let empty = label("", color: .secondaryLabelColor)
    private let list = NSOutlineView()
    private var nodes: [Node] = []

    init(_ owner: ReaderController) { self.owner = owner; super.init(nibName: nil, bundle: nil) }
    required init?(coder: NSCoder) { fatalError() }

    override func loadView() {
        view = NSView()
        tabs.target = self; tabs.action = #selector(reload); tabs.segmentDistribution = .fillEqually
        let column = NSTableColumn(); list.addTableColumn(column); list.outlineTableColumn = column
        list.headerView = nil; list.style = .sourceList; list.usesAutomaticRowHeights = true; list.indentationPerLevel = 12
        list.dataSource = self; list.delegate = self; list.target = self; list.action = #selector(go)
        empty.alignment = .center; empty.maximumNumberOfLines = 0; empty.lineBreakMode = .byWordWrapping
        for v in [tabs, holder] { v.translatesAutoresizingMaskIntoConstraints = false; view.addSubview(v) }
        let safe = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            tabs.topAnchor.constraint(equalTo: safe.topAnchor, constant: 8),
            tabs.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 10), tabs.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -10),
            holder.topAnchor.constraint(equalTo: tabs.bottomAnchor, constant: 8), holder.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            holder.leadingAnchor.constraint(equalTo: view.leadingAnchor), holder.trailingAnchor.constraint(equalTo: view.trailingAnchor),
        ])
    }

    /// Called when the sidebar opens. Books with a table of contents start there.
    func appear() {
        if tabs.selectedSegment < 0 { tabs.selectedSegment = owner.pdf.outlineRoot?.numberOfChildren ?? 0 > 0 ? 1 : 0 }
        reload()
    }

    func select(_ tab: Int) { tabs.selectedSegment = tab; reload() }

    /// Frees the thumbnails while hidden.
    func disappear() { holder.subviews.forEach { $0.removeFromSuperview() }; nodes = []; list.reloadData() }

    func marksChanged() { if tabs.selectedSegment == 2, !holder.subviews.isEmpty { reload() } }

    @objc private func reload() {
        holder.subviews.forEach { $0.removeFromSuperview() }
        switch tabs.selectedSegment {
        case 1:
            nodes = children(of: owner.pdf.outlineRoot)
            showList(orSay: "This PDF has no table of contents.")
            if nodes.count == 1 { list.expandItem(nodes[0]) }
        case 2:
            nodes = notes()
            showList(orSay: "Highlights and notes you add appear here.")
        default:
            nodes = []
            let thumbs = PDFThumbnailView()
            thumbs.pdfView = owner.pages; thumbs.thumbnailSize = NSSize(width: 110, height: 150); thumbs.backgroundColor = .clear
            fill(thumbs)
        }
    }

    private func showList(orSay message: String) {
        list.reloadData()
        guard !nodes.isEmpty else {
            empty.stringValue = message
            empty.translatesAutoresizingMaskIntoConstraints = false
            holder.addSubview(empty)
            NSLayoutConstraint.activate([empty.topAnchor.constraint(equalTo: holder.topAnchor, constant: 40),
                                         empty.leadingAnchor.constraint(equalTo: holder.leadingAnchor, constant: 16),
                                         empty.trailingAnchor.constraint(equalTo: holder.trailingAnchor, constant: -16)])
            return
        }
        let scroll = NSScrollView()
        scroll.documentView = list; scroll.hasVerticalScroller = true; scroll.drawsBackground = false
        fill(scroll)
    }

    private func fill(_ v: NSView) { v.frame = holder.bounds; v.autoresizingMask = [.width, .height]; holder.addSubview(v) }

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
                let marked = markedText(a, on: page)
                let note = a.contents ?? ""
                return Node(title: note.isEmpty ? marked ?? "Note" : note, detail: "Page \(i + 1)" + (note.isEmpty ? "" : marked.map { " · \($0)" } ?? ""), page: i, point: NSPoint(x: a.bounds.minX, y: a.bounds.maxY + 80), color: a.color)
            }
        }
    }

    @objc private func go() {
        guard let node = list.item(atRow: list.clickedRow) as? Node else { return }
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
        texts.orientation = .vertical; texts.alignment = .leading; texts.spacing = 1
        texts.edgeInsets = NSEdgeInsets(top: 4, left: 0, bottom: 4, right: 0)
        guard let color = node.color else { return texts }
        title.maximumNumberOfLines = 2; title.lineBreakMode = .byWordWrapping; title.cell?.truncatesLastVisibleLine = true
        let bar = NSBox(); bar.boxType = .custom; bar.borderWidth = 0; bar.cornerRadius = 1.5; bar.fillColor = color
        bar.widthAnchor.constraint(equalToConstant: 3).isActive = true
        let row = NSStackView(views: [bar, texts]); row.spacing = 7
        return row
    }
}
