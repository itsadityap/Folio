import PDFKit

struct Hit: Equatable, Sendable {
    let page: Int
    let range: NSRange
}

/// Finds every match, reading a throwaway copy of the document a few pages at a time.
/// PDFKit's own search keeps the text of every page it visits: about 270 MB for a 1,000-page book, against about 10 MB here.
func search(_ url: URL, password: String?, for query: String) async -> [Hit] {
    guard !query.isEmpty else { return [] }
    var hits: [Hit] = [], start = 0, count = 1
    while start < count, !Task.isCancelled {
        autoreleasepool {
            guard let pdf = PDFDocument(url: url) else { count = 0; return }
            if let password { pdf.unlock(withPassword: password) }
            count = pdf.pageCount
            for i in start..<min(start + 25, count) {
                autoreleasepool {
                    guard let text = pdf.page(at: i)?.string as NSString? else { return }
                    var from = 0
                    while from < text.length {
                        let r = text.range(of: query, options: [.caseInsensitive, .diacriticInsensitive], range: NSRange(location: from, length: text.length - from))
                        guard r.length > 0 else { break }
                        hits.append(Hit(page: i, range: r))
                        from = NSMaxRange(r)
                    }
                }
            }
        }
        start += 25
    }
    return Task.isCancelled ? [] : hits
}
