import AppKit
import PDFKit

private func check(_ ok: Bool, _ what: String) { if !ok { print("FAIL: \(what)"); exit(1) } }

/// Runs on every build: saving, search and history, in a temp folder.
@MainActor func selftest() async {
    let fm = FileManager.default
    let tmp = fm.temporaryDirectory.appending(path: "folio-\(UUID().uuidString)")
    try! fm.createDirectory(at: tmp, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: tmp) }

    // 60 pages with a table of contents; "zebra" on pages 3 and 58.
    let url = tmp.appending(path: "a.pdf")
    var box = CGRect(x: 0, y: 0, width: 400, height: 600)
    let g = CGContext(url as CFURL, mediaBox: &box, nil)!
    for i in 1...60 {
        g.beginPDFPage(nil)
        let s = NSAttributedString(string: "Page \(i) text\nsecond line " + (i == 3 || i == 58 ? "Zebra" : "horse"), attributes: [.font: NSFont.systemFont(ofSize: 14)])
        CTFrameDraw(CTFramesetterCreateFrame(CTFramesetterCreateWithAttributedString(s), CFRange(), CGPath(rect: box.insetBy(dx: 40, dy: 40), transform: nil), nil), g)
        g.endPDFPage()
    }
    CGPDFContextSetOutline(g, [kCGPDFOutlineChildren: [[kCGPDFOutlineTitle: "One", kCGPDFOutlineDestination: 5] as [CFString: Any]]] as CFDictionary)
    g.closePDF()

    let hits = await search(url, password: nil, for: "zebra")
    check(hits.map(\.page) == [2, 57], "search finds every match, across chunks")
    let none = await search(url, password: nil, for: "giraffe")
    check(none.isEmpty, "search without matches")

    let doc = Document(); doc.undoManager?.groupsByEvent = false
    try! doc.read(from: url, ofType: "com.adobe.pdf")
    let page = doc.pdf.page(at: 2)!
    check(page.selection(for: hits[0].range)?.string == "Zebra", "a hit selects the same text in the open document")
    let made = marks(for: page.selection(for: NSRange(location: 0, length: page.numberOfCharacters))!, type: .highlight, color: Ink.green.color)
    check(made.count == 1 && made[0].0.quadrilateralPoints?.count == 8, "one highlight, two lines")
    func step(_ f: () -> Void) { doc.undoManager?.beginUndoGrouping(); f(); doc.undoManager?.endUndoGrouping() }
    step { doc.add(made[0].0, to: page) }
    step { doc.set(made[0].0, color: Ink.pink.color, note: "héllo") }
    doc.undoManager?.undo(); check(made[0].0.contents == nil, "undo a note")
    doc.undoManager?.redo(); check(made[0].0.contents == "héllo", "redo a note")

    let out = tmp.appending(path: "b.pdf")
    try! doc.write(to: out, ofType: "com.adobe.pdf")
    let saved = PDFDocument(url: out)!, a = saved.page(at: 2)!.annotations.first
    check(saved.pageCount == 60 && saved.outlineRoot?.child(at: 0)?.label == "One", "saving keeps pages and contents")
    check(a?.type == "Highlight" && a?.contents == "héllo" && a?.quadrilateralPoints?.count == 8, "saving keeps the highlight and note")
    step { doc.remove(made[0].0, from: page) }; check(page.annotations.isEmpty, "delete")
    doc.undoManager?.undo(); check(page.annotations.count == 1, "undo a delete")

    let locked = tmp.appending(path: "c.pdf")
    doc.pdf.write(to: locked, withOptions: [.userPasswordOption: "pw", .ownerPasswordOption: "pw"])
    let sealed = PDFDocument(url: locked)!
    check(sealed.isLocked && sealed.unlock(withPassword: "pw") && sealed.write(to: tmp.appending(path: "d.pdf")), "unlock and save")
    check(PDFDocument(url: tmp.appending(path: "d.pdf"))!.isLocked, "saving keeps the password")
    let secret = await search(locked, password: "pw", for: "zebra")
    check(secret.count == 2, "search a protected PDF")

    let store = tmp.appending(path: "store"), history = History(folder: store)
    var b = history.open(url, pages: 60); b.page = 41; history.update(b)
    _ = history.open(out, pages: 60)
    check(History(folder: store).books.map(\.page) == [0, 41], "history is newest first and survives a restart")
    let moved = tmp.appending(path: "moved.pdf"); try! fm.moveItem(at: url, to: moved)
    let again = history.open(moved, pages: 60)
    check(again.id == b.id && again.page == 41 && history.books.count == 2, "a moved file keeps its place")
    history.remove(b.id); history.update(b); check(history.books.count == 1, "removed stays removed")
    try! Data("junk".utf8).write(to: store.appending(path: "history.json"))
    check(History(folder: store).books.isEmpty && (try! fm.contentsOfDirectory(atPath: store.path)).contains { $0.hasPrefix("history-unreadable") }, "a damaged history is set aside, not overwritten")

    check(Updater.isNewer("1.0.10", than: "1.0.9") && !Updater.isNewer("1.0.0", than: "1.0"), "version order")
    print("Self-test passed")
}
