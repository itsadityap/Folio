import AppKit
import PDFKit

@objc(FolioDocument)
final class Document: NSDocument {
    private(set) var pdf = PDFDocument()
    private(set) var password: String?
    private var warnedSigned = false
    private(set) lazy var reader = ReaderController(self)
    weak var shell: Shell?      // the window showing this as a tab

    // Saving rewrites the whole file, which is slow for a big scanned book. So: ⌘S, and a prompt on close.
    override class var autosavesInPlace: Bool { false }

    override func read(from url: URL, ofType typeName: String) throws {
        guard let pdf = PDFDocument(url: url) else { throw CocoaError(.fileReadCorruptFile, userInfo: [NSURLErrorKey: url]) }
        if pdf.isLocked { try unlock(pdf, name: url.lastPathComponent) }
        self.pdf = pdf
        if shell != nil { reader.load() }   // Revert
    }

    private func unlock(_ pdf: PDFDocument, name: String) throws {
        if let password, pdf.unlock(withPassword: password) { return }
        let field = NSSecureTextField(frame: NSRect(x: 0, y: 0, width: 240, height: 24))
        let alert = NSAlert()
        alert.messageText = "“\(name)” needs a password"
        alert.addButton(withTitle: "Open")
        alert.addButton(withTitle: "Cancel")
        alert.accessoryView = field
        alert.window.initialFirstResponder = field
        while alert.runModal() == .alertFirstButtonReturn {
            if pdf.unlock(withPassword: field.stringValue) { password = field.stringValue; return }
            alert.informativeText = "That password didn't work."
            field.stringValue = ""
        }
        throw CocoaError(.userCancelled)
    }

    override func write(to url: URL, ofType typeName: String) throws {
        guard pdf.write(to: url) else { throw CocoaError(.fileWriteUnknown, userInfo: [NSURLErrorKey: url]) }
    }

    // Documents live in tabs of a Shell rather than in windows of their own.
    override func makeWindowControllers() {}
    override func showWindows() { Shell.show(self) }
    override var windowForSheet: NSWindow? { shell?.window }

    override func canClose(withDelegate delegate: Any, shouldClose: Selector?, contextInfo: UnsafeMutableRawPointer?) {
        if isDocumentEdited { shell?.select(self); shell?.showWindow(nil) }   // show what's being asked about
        super.canClose(withDelegate: delegate, shouldClose: shouldClose, contextInfo: contextInfo)
    }

    override func close() {
        if let shell { reader.closed(); shell.remove(self) }
        super.close()
    }

    override func updateChangeCount(_ change: NSDocument.ChangeType) { super.updateChangeCount(change); shell?.refresh() }
    override func updateChangeCount(withToken token: Any, for op: NSDocument.SaveOperationType) { super.updateChangeCount(withToken: token, for: op); shell?.refresh() }

    override func printOperation(withSettings settings: [NSPrintInfo.AttributeKey: Any]) throws -> NSPrintOperation {
        guard pdf.allowsPrinting, let op = pdf.printOperation(for: printInfo, scalingMode: .pageScaleDownToFit, autoRotate: true) else {
            throw CocoaError(.userCancelled)
        }
        return op
    }

    // MARK: Highlights and notes, all undoable

    /// Asked before every change. Refuses if the PDF's author did, and warns once if it's signed.
    func mayEdit() -> Bool {
        guard pdf.allowsCommenting else {
            let alert = NSAlert()
            alert.messageText = "This PDF doesn't allow comments"
            alert.informativeText = "Its author turned off highlights and notes."
            alert.runModal()
            return false
        }
        guard !warnedSigned, isSigned else { return true }
        let alert = NSAlert()
        alert.messageText = "This PDF is digitally signed"
        alert.informativeText = "Saving highlights or notes into it can make the signature show as invalid. To keep the original, use File → Save As."
        alert.addButton(withTitle: "Continue")
        alert.addButton(withTitle: "Cancel")
        warnedSigned = alert.runModal() == .alertFirstButtonReturn
        return warnedSigned
    }

    private var isSigned: Bool {
        var form: CGPDFDictionaryRef?, flags: CGPDFInteger = 0
        guard let catalog = pdf.documentRef?.catalog, CGPDFDictionaryGetDictionary(catalog, "AcroForm", &form), let form else { return false }
        return CGPDFDictionaryGetInteger(form, "SigFlags", &flags) && flags & 1 == 1
    }

    func add(_ a: PDFAnnotation, to page: PDFPage) {
        page.addAnnotation(a)
        undoManager?.registerUndo(withTarget: self) { $0.remove(a, from: page) }
        redraw(page)
    }

    func remove(_ a: PDFAnnotation, from page: PDFPage) {
        if let popup = a.popup { page.removeAnnotation(popup) }   // PDFKit pairs sticky notes with one
        page.removeAnnotation(a)
        undoManager?.registerUndo(withTarget: self) { $0.add(a, to: page) }
        redraw(page)
    }

    func set(_ a: PDFAnnotation, color: NSColor, note: String?) {
        let (oldColor, oldNote) = (a.color, a.contents)
        guard color != oldColor || (note ?? "") != (oldNote ?? "") else { return }
        a.color = color
        a.contents = note
        undoManager?.registerUndo(withTarget: self) { $0.set(a, color: oldColor, note: oldNote) }
        if let page = a.page { redraw(page) }
    }

    private func redraw(_ page: PDFPage) {
        if shell != nil { reader.marksChanged(on: page) }
    }
}
