import AppKit
import UniformTypeIdentifiers

/// The first window: every PDF you've opened, newest first.
final class Home: NSWindowController, NSWindowDelegate, NSCollectionViewDataSource {
    static let shared = Home()

    private let grid = NSCollectionView()
    private let empty = label("Open a PDF, or drop one here.\nIt will be waiting here next time, at the page you left.", size: 14, color: .secondaryLabelColor)
    private let update = NSButton(title: "", target: nil, action: nil)
    let updater = Updater()

    private init() {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 860, height: 620), styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: true)
        super.init(window: window)
        window.title = "Folio"
        window.tabbingMode = .disallowed
        window.minSize = NSSize(width: 420, height: 360)
        window.isRestorable = false
        window.delegate = self

        let layout = NSCollectionViewFlowLayout()
        layout.itemSize = NSSize(width: 150, height: 244)
        layout.sectionInset = NSEdgeInsets(top: 8, left: 24, bottom: 24, right: 24)
        layout.minimumLineSpacing = 22; layout.minimumInteritemSpacing = 18
        grid.collectionViewLayout = layout
        grid.dataSource = self
        grid.backgroundColors = [.clear]
        grid.register(Card.self, forItemWithIdentifier: .init("card"))
        let scroll = NSScrollView(); scroll.documentView = grid; scroll.hasVerticalScroller = true; scroll.drawsBackground = false

        let title = label("Recent", size: 22); title.font = .systemFont(ofSize: 22, weight: .bold)
        let open = NSButton(title: "Open…", target: nil, action: #selector(NSDocumentController.openDocument(_:))); open.bezelStyle = .rounded
        update.bezelStyle = .rounded; update.isHidden = true; update.target = self; update.action = #selector(updateNow)
        let top = NSStackView(views: [title, NSView(), update, open])
        empty.alignment = .center; empty.maximumNumberOfLines = 0

        let root = DropView()
        for v in [top, scroll, empty] { v.translatesAutoresizingMaskIntoConstraints = false; root.addSubview(v) }
        NSLayoutConstraint.activate([
            top.topAnchor.constraint(equalTo: root.topAnchor, constant: 16),
            top.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 24), top.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -24),
            scroll.topAnchor.constraint(equalTo: top.bottomAnchor, constant: 8), scroll.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            scroll.leadingAnchor.constraint(equalTo: root.leadingAnchor), scroll.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            empty.centerXAnchor.constraint(equalTo: root.centerXAnchor), empty.centerYAnchor.constraint(equalTo: root.centerYAnchor),
        ])
        window.contentView = root
        window.center()
        windowFrameAutosaveName = "Home"
        updater.changed = { [weak self] in self?.showUpdate() }
    }
    required init?(coder: NSCoder) { fatalError() }

    func show() {
        History.shared.changed = { [weak self] in self?.reload() }
        reload()
        showWindow(nil)
    }

    func windowWillClose(_ n: Notification) { History.shared.changed = nil }

    private func reload() {
        empty.isHidden = !History.shared.books.isEmpty
        grid.reloadData()
    }

    private func showUpdate() {
        update.isHidden = updater.available == nil && updater.state != .installing
        update.isEnabled = updater.state != .installing
        update.title = updater.available.map { "Update to \($0.version)" } ?? "Updating…"
    }
    @objc private func updateNow() { if let r = updater.available { updater.confirm(r) } }

    /// Opens a file in the reader and puts Home away.
    func open(_ url: URL) {
        NSDocumentController.shared.openDocument(withContentsOf: url, display: true) { _, _, error in
            if let error, (error as? CocoaError)?.code != .userCancelled { NSApp.presentError(error) }
        }
    }

    func open(_ book: Book) {
        if let url = History.shared.locate(book) { return open(url) }
        let alert = NSAlert()
        alert.messageText = "“\(book.title)” isn't there any more"
        alert.informativeText = "It was at \(book.path). It may have been deleted, or its drive isn't connected."
        alert.addButton(withTitle: "OK"); alert.addButton(withTitle: "Remove from Recent")
        if alert.runModal() == .alertSecondButtonReturn { History.shared.remove(book.id) }
    }

    func collectionView(_ v: NSCollectionView, numberOfItemsInSection s: Int) -> Int { History.shared.books.count }
    func collectionView(_ v: NSCollectionView, itemForRepresentedObjectAt i: IndexPath) -> NSCollectionViewItem {
        let item = v.makeItem(withIdentifier: .init("card"), for: i)
        (item as? Card)?.show(History.shared.books[i.item])
        return item
    }
}

final class Card: NSCollectionViewItem {
    private let cover = NSButton()
    private let name = label("", size: 12), detail = label("", size: 11, color: .secondaryLabelColor)
    private var book: Book?

    override func loadView() {
        cover.isBordered = false; cover.imagePosition = .imageOnly; cover.imageScaling = .scaleProportionallyUpOrDown
        cover.target = self; cover.action = #selector(open)
        cover.wantsLayer = true; cover.shadow = NSShadow()
        cover.layer?.shadowOpacity = 0.3; cover.layer?.shadowRadius = 5; cover.layer?.shadowOffset = CGSize(width: 0, height: -2)
        name.font = .systemFont(ofSize: 12, weight: .medium)
        let stack = NSStackView(views: [cover, name, detail])
        stack.orientation = .vertical; stack.alignment = .centerX; stack.spacing = 2; stack.setCustomSpacing(8, after: cover)
        cover.widthAnchor.constraint(equalToConstant: 146).isActive = true
        cover.heightAnchor.constraint(equalToConstant: 196).isActive = true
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
        cover.image = NSImage(contentsOf: History.shared.cover(b.id))
            ?? NSImage(systemSymbolName: "doc.text", accessibilityDescription: nil)?.withSymbolConfiguration(.init(pointSize: 72, weight: .ultraLight))
        let when = b.opened.formatted(.relative(presentation: .named))
        name.stringValue = b.title
        detail.stringValue = "\(b.pages > 1 ? b.page * 100 / (b.pages - 1) : 100)% · \(when)"
        view.toolTip = "Page \(b.page + 1) of \(b.pages)\n\(b.path)"
        cover.setAccessibilityLabel("\(b.title), page \(b.page + 1) of \(b.pages)")
    }

    @objc private func open() { if let book { Home.shared.open(book) } }
}

private final class DropView: NSView {
    override init(frame: NSRect) { super.init(frame: frame); registerForDraggedTypes([.fileURL]) }
    required init?(coder: NSCoder) { fatalError() }
    private func pdfs(_ info: NSDraggingInfo) -> [URL] {
        info.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingContentsConformToTypes: [UTType.pdf.identifier]]) as? [URL] ?? []
    }
    override func draggingEntered(_ info: NSDraggingInfo) -> NSDragOperation { pdfs(info).isEmpty ? [] : .copy }
    override func performDragOperation(_ info: NSDraggingInfo) -> Bool { let u = pdfs(info); u.forEach(Home.shared.open); return !u.isEmpty }
}
