import AppKit
import PDFKit

/// The panel on the right: everything you can do, one click away.
final class ToolsPane: Fill {
    private unowned let owner: ReaderController
    private var marks: [(ReaderController.Tool, Btn)] = []
    private var modes: [Btn] = [], inks: [Btn] = []

    init(_ owner: ReaderController) {
        self.owner = owner
        super.init(Look.surface)
        typealias T = ReaderController.Tool
        for (t, icon, color, name, tip) in [(T.highlight, "highlighter", 0xE8A200, "Highlight", "Highlight (⌃⌘H)"), (.underline, "underline", 0x2E9E5B, "Underline", "Underline (⌃⌘U)"),
                                            (.strike, "strikethrough", 0xD9534F, "Strikethrough", "Strikethrough (⌃⌘X)"), (.note, "text.bubble", 0x3B82F6, "Add Note", "Add a note (⇧⌘N)")] {
            marks.append((t, .tool(icon, color, name, tip: tip) { [unowned owner] in owner.use(t) }))
        }
        inks = Ink.allCases.map { ink in Btn(ink.dot(18), tip: ink.name, width: 34, height: 30) { [unowned owner] in owner.pick(ink) } }
        let swatches = NSStackView(views: inks); swatches.spacing = 3
        swatches.edgeInsets = NSEdgeInsets(top: 2, left: 6, bottom: 6, right: 0)
        modes = ReaderController.modes.enumerated().map { i, m in .tool(m.icon, 0x7C5CD6, m.name, tip: "\(m.name) (⌘\(i + 1))") { [unowned owner] in owner.setMode(i) } }

        var share: Btn!
        share = .tool("square.and.arrow.up", 0x0E9AA7, "Share…") { [unowned owner] in owner.share(from: share) }
        let rows: [NSView] = [heading("Comment"), marks[0].1, swatches, marks[1].1, marks[2].1, marks[3].1,
                              heading("Page view")] + modes + [
                              .tool("rectangle.expand.vertical", 0x6B7280, "Read Mode", tip: "Hide the side panels (⌃⌘R)") { [unowned owner] in owner.readMode(nil) } as Btn,
                              heading("File"), .tool("printer", 0x0E9AA7, "Print", tip: "Print (⌘P)") { [unowned owner] in owner.printPages() } as Btn, share,
                              .tool("folder", 0x0E9AA7, "Show in Finder") { [unowned owner] in owner.reveal() } as Btn]
        let stack = NSStackView(views: rows)
        stack.orientation = .vertical; stack.alignment = .leading; stack.spacing = 1
        stack.edgeInsets = NSEdgeInsets(top: 8, left: 10, bottom: 14, right: 10)
        for r in rows where r is Btn { r.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -20).isActive = true }

        let scroll = NSScrollView(), flip = Flipped()
        scroll.drawsBackground = false; scroll.hasVerticalScroller = true; scroll.autohidesScrollers = true; scroll.scrollerStyle = .overlay
        flip.pin(stack)
        flip.translatesAutoresizingMaskIntoConstraints = false
        scroll.documentView = flip
        pin(scroll)
        NSLayoutConstraint.activate([widthAnchor.constraint(equalToConstant: 216), flip.widthAnchor.constraint(equalTo: scroll.contentView.widthAnchor),
                                     flip.topAnchor.constraint(equalTo: scroll.contentView.topAnchor), flip.leadingAnchor.constraint(equalTo: scroll.contentView.leadingAnchor)])
        showInk()
    }
    required init?(coder: NSCoder) { fatalError() }

    private func heading(_ s: String) -> NSView {
        let v = NSView(), t = label(s, size: 12, weight: .semibold, color: .secondaryLabelColor)
        v.pin(t, top: 12, left: 8, bottom: 6)
        return v
    }

    func show(tool: ReaderController.Tool?) { for (t, b) in marks { b.on = t == tool } }
    func show(mode: Int) { for (i, b) in modes.enumerated() { b.on = i == mode } }
    func showInk() { for (i, b) in inks.enumerated() { b.on = i == Ink.current.rawValue } }
}

final class Flipped: NSView { override var isFlipped: Bool { true } }

/// Appears by selected text: colours, underline, strikethrough, note, copy.
final class SelectionBar: Fill {
    init(_ owner: ReaderController) {
        super.init(Look.surface, radius: 10)
        layer?.borderWidth = 1
        shadow = NSShadow(); layer?.shadowOpacity = 0.25; layer?.shadowRadius = 9; layer?.shadowOffset = CGSize(width: 0, height: -3)
        func b(_ icon: String, _ tip: String, _ run: @escaping () -> Void) -> Btn { Btn(Look.symbol(icon, 14), tip: tip, width: 30, height: 30, run) }
        let row = NSStackView(views: Ink.allCases.map { ink in Btn(ink.dot(17), tip: "Highlight \(ink.name.lowercased())", width: 27, height: 30) { [unowned owner] in owner.mark(.highlight, ink: ink) } } + [
            b("underline", "Underline") { [unowned owner] in owner.mark(.underline, ink: .current) },
            b("strikethrough", "Strikethrough") { [unowned owner] in owner.mark(.strikeOut, ink: .current) },
            b("text.bubble", "Highlight with a note") { [unowned owner] in owner.use(.note) },
            b("doc.on.doc", "Copy") { [unowned owner] in owner.pages.copy(nil) }])
        row.spacing = 1
        pin(row, top: 4, left: 6, bottom: 4, right: 6)
        translatesAutoresizingMaskIntoConstraints = true
    }
    required init?(coder: NSCoder) { fatalError() }
    override func updateLayer() { super.updateLayer(); layer?.borderColor = Look.line.cgColor }
}
