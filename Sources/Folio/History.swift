import AppKit
import PDFKit

/// One opened PDF and where you left it.
struct Book: Codable {
    var id = UUID()
    var path: String
    var bookmark: Data?      // finds the file again after it's moved or renamed
    var page = 0             // the page you were on
    var top = 0              // the page, and the point on it, at the top left of the window
    var x: CGFloat = 0
    var y: CGFloat?          // nil: top of the page
    var pages = 0
    var mode = PDFDisplayMode.singlePageContinuous.rawValue
    var cover = true         // pages 1, 2-3, 4-5 rather than 1-2, 3-4
    var scale: CGFloat?      // nil fits the window
    var opened = Date()

    var title: String { ((path as NSString).lastPathComponent as NSString).deletingPathExtension }
}

/// The reading history: a small JSON file plus a cover picture per book, all local.
/// Showing it never touches the PDFs themselves, so it's instant and works while a drive is unplugged.
@MainActor
final class History {
    static let shared = History(folder: URL.applicationSupportDirectory.appending(path: "Folio"))

    private let folder: URL
    private(set) var books: [Book] = []   // newest first

    private var file: URL { folder.appending(path: "history.json") }
    func cover(_ id: UUID) -> URL { folder.appending(path: "covers/\(id.uuidString).jpg") }

    init(folder: URL) {
        self.folder = folder
        try? FileManager.default.createDirectory(at: folder.appending(path: "covers"), withIntermediateDirectories: true)
        guard let data = try? Data(contentsOf: file) else { return }
        do { books = try JSONDecoder().decode([Book].self, from: data) }
        catch { try? FileManager.default.moveItem(at: file, to: folder.appending(path: "history-unreadable-\(UUID().uuidString).json")) }
    }

    /// Records an opened file and returns its entry, with the last position if it was opened before.
    func open(_ url: URL, pages: Int) -> Book {
        let path = url.standardizedFileURL.path
        var book = books.first { $0.path == path } ?? books.first { resolve($0)?.standardizedFileURL.path == path } ?? Book(path: path)
        book.path = path
        book.bookmark = (try? url.bookmarkData()) ?? book.bookmark
        book.pages = pages
        book.page = min(book.page, max(pages - 1, 0))
        book.top = min(book.top, max(pages - 1, 0))
        book.opened = Date()
        put(book)
        return book
    }

    func update(_ book: Book) {
        guard let i = books.firstIndex(where: { $0.id == book.id }) else { return }   // removed meanwhile: stay removed
        books[i] = book
        save()
    }

    func remove(_ id: UUID) {
        books.removeAll { $0.id == id }
        try? FileManager.default.removeItem(at: cover(id))
        save()
    }

    func clear() { books.map(\.id).forEach(remove) }

    /// Where the book is now, or nil if it's gone.
    func locate(_ book: Book) -> URL? {
        if FileManager.default.fileExists(atPath: book.path) { return URL(fileURLWithPath: book.path) }
        return resolve(book)
    }

    private func resolve(_ book: Book) -> URL? {
        guard !FileManager.default.fileExists(atPath: book.path), let data = book.bookmark else { return nil }
        var stale = false
        guard let url = try? URL(resolvingBookmarkData: data, options: [.withoutUI, .withoutMounting], bookmarkDataIsStale: &stale),
              FileManager.default.fileExists(atPath: url.path), !url.path.contains("/.Trash/") else { return nil }
        return url
    }

    private func put(_ book: Book) {
        books.removeAll { $0.id == book.id }
        books.insert(book, at: 0)
        save()
    }

    private func save() {
        do { try JSONEncoder().encode(books).write(to: file, options: .atomic) }
        catch { NSLog("Folio couldn't save the history: \(error)") }
        NotificationCenter.default.post(name: .historyChanged, object: self)
    }

    func saveCover(_ page: PDFPage, for id: UUID) {
        guard !FileManager.default.fileExists(atPath: cover(id).path),
              let tiff = page.thumbnail(of: CGSize(width: 320, height: 420), for: .cropBox).tiffRepresentation,
              let jpeg = NSBitmapImageRep(data: tiff)?.representation(using: .jpeg, properties: [.compressionFactor: 0.8]) else { return }
        try? jpeg.write(to: cover(id))
        NotificationCenter.default.post(name: .historyChanged, object: self)
    }
}

extension Notification.Name { static let historyChanged = Self("historyChanged") }
