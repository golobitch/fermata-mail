/// Turns what a person typed into an FTS5 query that is always taken literally (RF1-4).
enum SearchIndex {
    /// Each word quoted (inner quotes doubled), the last one as a prefix; words are ANDed.
    /// Words with no letter or digit are dropped. `nil` when nothing searchable remains.
    static func matchExpression(for text: String) -> String? {
        let words = text.split(whereSeparator: \.isWhitespace)
            .filter { word in word.contains { $0.isLetter || $0.isNumber } }
            .map { "\"" + String($0).replacing("\"", with: "\"\"") + "\"" }
        guard !words.isEmpty else { return nil }
        return words.joined(separator: " ") + "*"
    }
}
