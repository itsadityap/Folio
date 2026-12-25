import PDFKit

struct Hit: Equatable, Sendable {
    let page: Int
    let range: NSRange
    let snippet: String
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
                        let near = text.rangeOfComposedCharacterSequences(for: NSRange(location: max(0, r.location - 24), length: min(text.length, NSMaxRange(r) + 60) - max(0, r.location - 24)))
                        hits.append(Hit(page: i, range: r, snippet: snippet(text.substring(with: near), cut: near.location > 0)))
                        from = NSMaxRange(r)
                    }
                }
            }
        }
        start += 25
    }
    return Task.isCancelled ? [] : hits
}

/// One tidy line that starts on a whole word.
private func snippet(_ s: String, cut: Bool) -> String {
    let words = s.split(whereSeparator: \.isWhitespace)
    return (cut ? "…" : "") + (cut && words.count > 2 ? words.dropFirst() : words[...]).joined(separator: " ")
}
