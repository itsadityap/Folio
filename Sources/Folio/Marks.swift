import AppKit
import PDFKit

enum Ink: Int, CaseIterable {
    case yellow, green, blue, pink, purple
    var name: String { ["Yellow", "Green", "Blue", "Pink", "Purple"][rawValue] }
    var color: NSColor {
        let c: [(CGFloat, CGFloat, CGFloat)] = [(1, 0.85, 0.3), (0.62, 0.9, 0.5), (0.55, 0.8, 1), (1, 0.65, 0.78), (0.8, 0.7, 1)]
        return NSColor(srgbRed: c[rawValue].0, green: c[rawValue].1, blue: c[rawValue].2, alpha: 1)
    }
    var dot: NSImage {
        NSImage(size: NSSize(width: 14, height: 14), flipped: false) { r in
            self.color.setFill(); NSBezierPath(ovalIn: r.insetBy(dx: 1, dy: 1)).fill(); return true
        }
    }
    static var current: Ink {
        get { Ink(rawValue: UserDefaults.standard.integer(forKey: "ink")) ?? .yellow }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: "ink") }
    }
}

/// The annotations Folio makes and edits. Links, form fields and drawings are left alone.
func isMark(_ a: PDFAnnotation) -> Bool { ["Highlight", "Underline", "StrikeOut", "Text"].contains(a.type ?? "") }

/// One annotation per page, following the selected lines.
func marks(for selection: PDFSelection, type: PDFAnnotationSubtype, color: NSColor) -> [(PDFAnnotation, PDFPage)] {
    let lines = selection.selectionsByLine()
    return selection.pages.compactMap { page in
        let rects = lines.filter { $0.pages.contains(page) }.map { $0.bounds(for: page) }.filter { $0.width > 0 && $0.height > 0 }
        guard let first = rects.first else { return nil }
        let box = rects.dropFirst().reduce(first) { $0.union($1) }
        let a = PDFAnnotation(bounds: box, forType: type, withProperties: nil)
        a.color = color
        a.quadrilateralPoints = rects.flatMap { r in   // relative to the box: top left, top right, bottom left, bottom right
            [(r.minX, r.maxY), (r.maxX, r.maxY), (r.minX, r.minY), (r.maxX, r.minY)].map { NSValue(point: NSPoint(x: $0.0 - box.minX, y: $0.1 - box.minY)) }
        }
        return (a, page)
    }
}

/// The words under a highlight, or nil for a sticky note.
func markedText(_ a: PDFAnnotation, on page: PDFPage) -> String? {
    guard a.type != "Text" else { return nil }
    let q = (a.quadrilateralPoints ?? []).map(\.pointValue), o = a.bounds.origin
    let lines = stride(from: 0, to: q.count - q.count % 4, by: 4).map { i -> NSRect in
        let xs = q[i..<i + 4].map(\.x), ys = q[i..<i + 4].map(\.y)
        return NSRect(x: o.x + xs.min()!, y: o.y + ys.min()!, width: xs.max()! - xs.min()!, height: ys.max()! - ys.min()!).insetBy(dx: 0.5, dy: 1)
    }
    let text = (lines.isEmpty ? [a.bounds] : lines).compactMap { page.selection(for: $0)?.string?.trimmingCharacters(in: .whitespacesAndNewlines) }.joined(separator: " ")
    return text.isEmpty ? nil : text
}

func label(_ s: String, size: CGFloat = 13, color: NSColor = .labelColor) -> NSTextField {
    let t = NSTextField(labelWithString: s)
    t.font = .systemFont(ofSize: size)
    t.textColor = color
    t.lineBreakMode = .byTruncatingTail
    t.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    return t
}

/// The bubble for a highlight or note: colours, text, delete. Saves the text when it closes.
final class NoteEditor: NSViewController, NSPopoverDelegate {
    private let document: Document, mark: PDFAnnotation
    private let text = NSTextView(frame: NSRect(x: 0, y: 0, width: 248, height: 96))
    private weak var popover: NSPopover?
    private var deleted = false

    init(_ document: Document, _ mark: PDFAnnotation) {
        self.document = document; self.mark = mark
        super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { fatalError() }

    func show(at rect: NSRect, in view: NSView) {
        let p = NSPopover()
        p.behavior = .transient; p.contentViewController = self; p.delegate = self
        popover = p
        p.show(relativeTo: rect, of: view, preferredEdge: .maxY)
        self.view.window?.makeFirstResponder(text)
    }

    override func loadView() {
        text.string = mark.contents ?? ""
        text.font = .systemFont(ofSize: 13); text.isRichText = false; text.allowsUndo = true
        text.drawsBackground = false; text.autoresizingMask = .width
        text.textContainerInset = NSSize(width: 2, height: 4)
        text.setAccessibilityLabel("Note")
        let scroll = NSScrollView()
        scroll.documentView = text; scroll.hasVerticalScroller = true; scroll.drawsBackground = false

        let dots = Ink.allCases.map { ink in
            let b = NSButton(image: ink.dot, target: self, action: #selector(pick)); b.tag = ink.rawValue
            b.isBordered = false; b.toolTip = ink.name; b.setAccessibilityLabel(ink.name); return b
        }
        let trash = NSButton(image: NSImage(systemSymbolName: "trash", accessibilityDescription: "Delete")!, target: self, action: #selector(erase))
        trash.isBordered = false; trash.toolTip = "Delete"
        let row = NSStackView(views: dots + [NSView(), trash])
        let stack = NSStackView(views: [row, scroll])
        stack.orientation = .vertical; stack.spacing = 8
        stack.edgeInsets = NSEdgeInsets(top: 10, left: 12, bottom: 10, right: 12)
        NSLayoutConstraint.activate([stack.widthAnchor.constraint(equalToConstant: 272), scroll.heightAnchor.constraint(equalToConstant: 96),
                                     row.widthAnchor.constraint(equalToConstant: 248), scroll.widthAnchor.constraint(equalToConstant: 248)])
        view = stack
    }

    @objc private func pick(_ sender: NSButton) {
        guard let ink = Ink(rawValue: sender.tag), document.mayEdit() else { return }
        document.set(mark, color: ink.color, note: mark.contents)
    }

    @objc private func erase() {
        guard let page = mark.page, document.mayEdit() else { return }
        deleted = true
        popover?.close()
        document.remove(mark, from: page)
    }

    func popoverWillClose(_ notification: Notification) {
        guard !deleted, mark.page != nil, text.string != (mark.contents ?? ""), document.mayEdit() else { return }
        document.set(mark, color: mark.color, note: text.string.isEmpty ? nil : text.string)
    }
}

/// PDFView plus: arrow keys turn pages, clicking a mark opens it, and the highlighter marks as you select.
final class PageView: PDFView {
    weak var owner: ReaderController?
    /// Where the last right-click was, so Add Note lands there.
    private(set) var clicked: (page: PDFPage, point: NSPoint)?

    private func mark(at event: NSEvent) -> (PDFAnnotation, PDFPage)? {
        let p = convert(event.locationInWindow, from: nil)
        guard let page = page(for: p, nearest: false) else { return nil }
        let q = convert(p, to: page)
        let hit = page.annotations.last { isMark($0) && $0.bounds.contains(q) } ?? page.annotations.last {
            // PDFKit draws a small bubble at the top right of a highlight that has a note
            isMark($0) && $0.type != "Text" && $0.contents?.isEmpty == false && NSRect(x: $0.bounds.maxX, y: $0.bounds.maxY + 2, width: 18, height: 18).contains(q)
        }
        guard let a = hit else { return nil }
        return page.annotation(at: q)?.type == "Link" ? nil : (a, page)
    }

    override func mouseDown(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        if let page = page(for: p, nearest: false), page.annotation(at: convert(p, to: page))?.type == "Widget" {
            owner?.formTouched()   // PDFKit fills in forms by itself but doesn't say so
        }
        // A plain click on a mark opens it; a drag from there still selects text.
        if event.clickCount == 1, let (a, page) = mark(at: event), let window,
           let next = window.nextEvent(matching: [.leftMouseUp, .leftMouseDragged], until: .distantFuture, inMode: .eventTracking, dequeue: false),
           next.type == .leftMouseUp {
            _ = window.nextEvent(matching: .leftMouseUp)
            window.makeFirstResponder(self)
            owner?.edit(a, on: page)
            return
        }
        super.mouseDown(with: event)
        if NSEvent.pressedMouseButtons & 1 == 0 { owner?.selectionFinished() }
    }

    override func mouseUp(with event: NSEvent) {
        super.mouseUp(with: event)
        owner?.selectionFinished()
    }

    override func keyDown(with event: NSEvent) {
        switch event.specialKey {
        case .leftArrow? where event.modifierFlags.isDisjoint(with: [.command, .shift, .option]): goToPreviousPage(nil)
        case .rightArrow? where event.modifierFlags.isDisjoint(with: [.command, .shift, .option]): goToNextPage(nil)
        default:
            if event.keyCode == 53, owner?.stopMarking() == true { return }
            super.keyDown(with: event)
        }
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        let p = convert(event.locationInWindow, from: nil)
        clicked = page(for: p, nearest: true).map { ($0, convert(p, to: $0)) }
        let menu = NSMenu()
        if let (a, page) = mark(at: event) {
            menu.addItem(ActionItem("Edit Note…") { [weak owner] in owner?.edit(a, on: page) })
            menu.addItem(ActionItem("Delete") { [weak owner] in owner?.erase(a, on: page) })
            return menu
        }
        if currentSelection?.string?.isEmpty == false {
            for ink in Ink.allCases {
                let i = ActionItem("Highlight \(ink.name)") { [weak owner] in owner?.mark(.highlight, ink: ink) }
                i.image = ink.dot
                menu.addItem(i)
            }
            menu.addItem(withTitle: "Underline", action: #selector(ReaderController.underline), keyEquivalent: "")
            menu.addItem(withTitle: "Highlight with Note…", action: #selector(ReaderController.addNote), keyEquivalent: "")
            menu.addItem(.separator())
            menu.addItem(withTitle: "Copy", action: #selector(copy(_:)), keyEquivalent: "")
        } else {
            menu.addItem(ActionItem("Add Note Here…") { [weak owner, clicked] in owner?.addSticky(at: clicked) })
        }
        return menu
    }
}

/// A menu item that runs a closure.
final class ActionItem: NSMenuItem {
    private let run: () -> Void
    init(_ title: String, _ run: @escaping () -> Void) {
        self.run = run
        super.init(title: title, action: #selector(fire), keyEquivalent: "")
        target = self
    }
    required init(coder: NSCoder) { fatalError() }
    @objc private func fire() { run() }
}
