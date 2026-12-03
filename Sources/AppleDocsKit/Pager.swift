import Foundation

/// Splits long documents so each tool result stays inside what an agent's context takes in one piece.
public enum Pager {
    /// Claude Code moves tool results over 50,000 characters out of the conversation into a file;
    /// a page stays well inside that.
    public static let pageSize = 40_000

    public static func pages(_ text: String, size: Int = pageSize) -> [String] {
        guard text.utf8.count > size else { return [text] }
        var pages: [String] = []
        var current = ""
        var currentSize = 0
        for paragraph in text.components(separatedBy: "\n\n") {
            for piece in fit(paragraph, size: size) {
                let pieceSize = piece.utf8.count
                if currentSize > 0, currentSize + 2 + pieceSize > size {
                    pages.append(current)
                    current = ""
                    currentSize = 0
                }
                if currentSize > 0 {
                    current += "\n\n"
                    currentSize += 2
                }
                current += piece
                currentSize += pieceSize
            }
        }
        if !current.isEmpty { pages.append(current) }
        return pages
    }

    /// A paragraph in pieces that each fit a page: whole if it fits, else by lines, else by characters.
    static func fit(_ paragraph: String, size: Int) -> [String] {
        guard paragraph.utf8.count > size else { return [paragraph] }
        var pieces: [String] = []
        var current = ""
        for line in paragraph.components(separatedBy: "\n") {
            var rest = Substring(line)
            while rest.utf8.count > size {
                if !current.isEmpty {
                    pieces.append(current)
                    current = ""
                }
                let head = rest.prefix(size / 4)  // a character is at most four bytes
                pieces.append(String(head))
                rest = rest.dropFirst(head.count)
            }
            if !current.isEmpty, current.utf8.count + 1 + rest.utf8.count > size {
                pieces.append(current)
                current = ""
            }
            current += current.isEmpty ? String(rest) : "\n" + rest
        }
        if !current.isEmpty { pieces.append(current) }
        return pieces
    }
}
