import AppKit
import UniformTypeIdentifiers

/// The Home tab: carry on with your last book, and every PDF you've opened, newest first.
final class Home: NSViewController, NSCollectionViewDataSource, NSSearchFieldDelegate {
    private let grid = NSCollectionView()
    private let empty = label("", size: 14, color: .secondaryLabelColor)
    private let filter = NSSearchField()
    private let hero = Fill(Look.surface, radius: 14), heroCover = NSImageView(), heroTitle = label("", size: 21, weight: .bold), heroDetail = label("", color: .secondaryLabelColor)
    private let heroProgress = Progress()
    private var shown: [Book] = []

    override func loadView() {
        let layout = NSCollectionViewFlowLayout()
        layout.itemSize = NSSize(width: 150, height: 254)
        layout.sectionInset = NSEdgeInsets(top: 10, left: 36, bottom: 30, right: 36)
        layout.minimumLineSpacing = 22; layout.minimumInteritemSpacing = 22
        grid.collectionViewLayout = layout
        grid.dataSource = self
        grid.backgroundColors = [.clear]
        grid.register(Card.self, forItemWithIdentifier: .init("card"))
        let scroll = NSScrollView(); scroll.documentView = grid; scroll.hasVerticalScroller = true; scroll.drawsBackground = false

        // Carry on reading
        heroCover.imageScaling = .scaleProportionallyUpOrDown
        heroCover.widthAnchor.constraint(equalToConstant: 84).isActive = true
        heroCover.heightAnchor.constraint(equalToConstant: 112).isActive = true
        heroProgress.widthAnchor.constraint(equalToConstant: 260).isActive = true
        let words = NSStackView(views: [label("Continue reading", size: 12, weight: .semibold, color: Look.accent), heroTitle, heroDetail, heroProgress])
        words.orientation = .vertical; words.alignment = .leading; words.spacing = 6; words.setCustomSpacing(12, after: heroDetail)
        let resume = solid("Continue") { if let b = History.shared.books.first { Self.open(b) } }
        let row = NSStackView(views: [heroCover, words, NSView(), resume]); row.spacing = 20
        hero.pin(row, top: 16, left: 20, bottom: 16, right: 24)

        filter.placeholderString = "Find a book"; filter.delegate = self
        filter.widthAnchor.constraint(equalToConstant: 200).isActive = true
        let open = solid("Open PDF") { NSDocumentController.shared.openDocument(nil) }
        let top = NSStackView(views: [label("Recent", size: 24, weight: .bold), NSView(), filter, open]); top.spacing = 12
        empty.alignment = .center; empty.maximumNumberOfLines = 0

        let head = NSStackView(views: [top, hero]); head.orientation = .vertical; head.spacing = 18
        for v in [top, hero] { v.widthAnchor.constraint(equalTo: head.widthAnchor).isActive = true }
        let root = DropView(Look.canvas)
        root.pin(head, top: 26, left: 36, bottom: nil, right: 36)
        root.pin(scroll, top: nil)
        scroll.topAnchor.constraint(equalTo: head.bottomAnchor, constant: 14).isActive = true
        root.pin(empty, top: nil, left: nil, bottom: nil, right: nil)
        empty.centerXAnchor.constraint(equalTo: root.centerXAnchor).isActive = true
        empty.centerYAnchor.constraint(equalTo: root.centerYAnchor).isActive = true
        view = root
        NotificationCenter.default.addObserver(self, selector: #selector(changed), name: .historyChanged, object: History.shared)
    }

    private func solid(_ title: String, _ run: @escaping () -> Void) -> NSView {
        let b = Btn(nil, title, tip: title, width: 104, height: 32, run)
        b.attributedTitle = NSAttributedString(string: title, attributes: [.font: NSFont.systemFont(ofSize: 13, weight: .semibold), .foregroundColor: NSColor.black])
        let box = Fill(Look.amber, radius: 8)
        box.pin(b)
        return box
    }

    @objc private func changed() { if view.window != nil { reload() } }   // hidden: reloads when shown
    func controlTextDidChange(_ n: Notification) { reload() }

    func reload() {
        let all = History.shared.books, q = filter.stringValue.trimmingCharacters(in: .whitespaces)
        shown = q.isEmpty ? all : all.filter { $0.title.localizedStandardContains(q) }
        empty.stringValue = all.isEmpty ? "Open a PDF, or drop one here.\nIt will be waiting here next time, at the page you left." : "Nothing called “\(q)”"
        empty.isHidden = !shown.isEmpty
        filter.isHidden = all.isEmpty
        hero.isHidden = all.isEmpty || !q.isEmpty
        if let b = all.first {
            heroCover.image = Card.image(b); heroTitle.stringValue = b.title
            heroDetail.stringValue = "Page \(b.page + 1) of \(b.pages) · \(b.opened.formatted(.relative(presentation: .named)))"
            heroProgress.value = b.progress
        }
        grid.reloadData()
    }

    static func open(_ url: URL) {
        NSDocumentController.shared.openDocument(withContentsOf: url, display: true) { _, _, error in
            if let error, (error as? CocoaError)?.code != .userCancelled { NSApp.presentError(error) }
        }
    }

    static func open(_ book: Book) {
        if let url = History.shared.locate(book) { return open(url) }
        let alert = NSAlert()
        alert.messageText = "“\(book.title)” isn't there any more"
        alert.informativeText = "It was at \(book.path). It may have been deleted, or its drive isn't connected."
        alert.addButton(withTitle: "OK"); alert.addButton(withTitle: "Remove from Recent")
        if alert.runModal() == .alertSecondButtonReturn { History.shared.remove(book.id) }
    }

    func collectionView(_ v: NSCollectionView, numberOfItemsInSection s: Int) -> Int { shown.count }
    func collectionView(_ v: NSCollectionView, itemForRepresentedObjectAt i: IndexPath) -> NSCollectionViewItem {
        let item = v.makeItem(withIdentifier: .init("card"), for: i)
        (item as? Card)?.show(shown[i.item])
        return item
    }
}

/// How far through a book you are.
final class Progress: Fill {
    private let bar = Fill(Look.amber, radius: 2)
    var value = 0.0 { didSet { needsLayout = true } }
    init() {
        super.init(Look.line, radius: 2)
        addSubview(bar)
        heightAnchor.constraint(equalToConstant: 4).isActive = true
        setAccessibilityElement(false)
    }
    required init?(coder: NSCoder) { fatalError() }
    override func layout() { super.layout(); bar.frame = NSRect(x: 0, y: 0, width: bounds.width * value, height: bounds.height) }
}

extension Book { var progress: Double { pages > 1 ? Double(page) / Double(pages - 1) : 1 } }

final class Card: NSCollectionViewItem {
    private let cover = NSButton(), progress = Progress()
    private let name = label("", size: 12.5, weight: .medium), detail = label("", size: 11, color: .secondaryLabelColor)
    private var book: Book?

    static func image(_ b: Book) -> NSImage? {
        NSImage(contentsOf: History.shared.cover(b.id)) ?? Look.symbol("doc.text", 60, .tertiaryLabelColor)
    }

    override func loadView() {
        cover.isBordered = false; cover.imagePosition = .imageOnly; cover.imageScaling = .scaleProportionallyUpOrDown
        cover.target = self; cover.action = #selector(open)
        cover.wantsLayer = true; cover.shadow = NSShadow()
        cover.layer?.shadowOpacity = 0.3; cover.layer?.shadowRadius = 5; cover.layer?.shadowOffset = CGSize(width: 0, height: -2)
        let stack = NSStackView(views: [cover, progress, name, detail])
        stack.orientation = .vertical; stack.alignment = .centerX; stack.spacing = 2
        stack.setCustomSpacing(9, after: cover); stack.setCustomSpacing(7, after: progress)
        cover.widthAnchor.constraint(equalToConstant: 146).isActive = true
        cover.heightAnchor.constraint(equalToConstant: 192).isActive = true
        progress.widthAnchor.constraint(equalToConstant: 134).isActive = true
        view = stack
        let menu = NSMenu()
        menu.addItem(ActionItem("Open") { [weak self] in self?.open() })
        menu.addItem(ActionItem("Show in Finder") { [weak self] in
            if let b = self?.book, let url = History.shared.locate(b) { NSWorkspace.shared.activateFileViewerSelecting([url]) } else { NSSound.beep() }
        })
        menu.addItem(.separator())
        menu.addItem(ActionItem("Remove from Recent") { [weak self] in if let b = self?.book { History.shared.remove(b.id) } })
        view.menu = menu; cover.menu = menu
    }

    func show(_ b: Book) {
        book = b
        cover.image = Self.image(b)
        progress.value = b.progress
        name.stringValue = b.title
        detail.stringValue = "\(Int(b.progress * 100))% · \(b.opened.formatted(.relative(presentation: .named)))"
        view.toolTip = "Page \(b.page + 1) of \(b.pages)\n\(b.path)"
        cover.setAccessibilityLabel("\(b.title), page \(b.page + 1) of \(b.pages)")
    }

    @objc private func open() { if let book { Home.open(book) } }
}

private final class DropView: Fill {
    init(_ color: NSColor) { super.init(color); registerForDraggedTypes([.fileURL]) }
    required init?(coder: NSCoder) { fatalError() }
    private func pdfs(_ info: NSDraggingInfo) -> [URL] {
        info.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingContentsConformToTypes: [UTType.pdf.identifier]]) as? [URL] ?? []
    }
    override func draggingEntered(_ info: NSDraggingInfo) -> NSDragOperation { pdfs(info).isEmpty ? [] : .copy }
    override func performDragOperation(_ info: NSDraggingInfo) -> Bool { let u = pdfs(info); u.forEach { Home.open($0) }; return !u.isEmpty }
}
