import AppKit
import FermataScreens

extension NSAttributedString.Key {
    /// A quoted paragraph, such as a reply's quote of the message it answers (task 2.5).
    static let fermataQuote = NSAttributedString.Key("FermataQuote")
}

/// Writes the editor's text as clean HTML and its plain-text twin (task 2.5a, plan call 8).
/// Only what the editor offers survives: bold, italic, underline, links, bulleted and numbered
/// lists, quotes, and the free-times block. Fonts, sizes and colours, pasted or not, are dropped.
enum HTMLWriter {
    static func write(_ text: NSAttributedString) -> (html: String, plainText: String) {
        var writer = Writer(text: text)
        let string = text.string as NSString
        string.enumerateSubstrings(in: NSRange(location: 0, length: string.length), options: [.byParagraphs, .substringNotRequired]) { _, range, _, _ in
            writer.paragraph(range)
        }
        writer.closeContainers()
        return (writer.html, writer.plain.joined(separator: "\n"))
    }

    private struct Writer {
        let text: NSAttributedString
        var html = ""
        var plain: [String] = []
        var openList: String?
        var inQuote = false
        var itemNumber = 0

        init(text: NSAttributedString) {
            self.text = text
        }

        mutating func paragraph(_ range: NSRange) {
            let attributes = range.location < text.length ? text.attributes(at: range.location, effectiveRange: nil) : [:]
            let list = (attributes[.paragraphStyle] as? NSParagraphStyle)?.textLists.first
            let listTag = list.map { $0.markerFormat == .decimal ? "ol" : "ul" }
            let quoted = attributes[.fermataQuote] != nil
            if openList != nil, openList != listTag || quoted != inQuote { closeList() }
            if quoted != inQuote {
                html += quoted ? "<blockquote>" : "</blockquote>"
                inQuote = quoted
            }
            let prefix = quoted ? "> " : ""

            if let block = freeTimes(in: range) {
                let offered = block.slots.filter(\.isOffered).map { "\($0.day) \($0.time)" }
                if !offered.isEmpty {
                    html += "<ul>" + offered.map { "<li>\(HTMLWriter.escaped($0))</li>" }.joined() + "</ul>"
                    plain += offered.map { prefix + "- \($0)" }
                }
                return
            }

            var content = range
            if let list, let marker = markerLength(list, range) { content = NSRange(location: range.location + marker, length: range.length - marker) }
            let (inlineHTML, inlinePlain) = inline(content)
            if let listTag {
                if openList == nil {
                    html += "<\(listTag)>"
                    openList = listTag
                    itemNumber = 0
                }
                itemNumber += 1
                html += "<li>\(inlineHTML)</li>"
                plain.append(prefix + (listTag == "ol" ? "\(itemNumber). " : "• ") + inlinePlain)
            } else {
                html += inlineHTML.isEmpty ? "<p><br></p>" : "<p>\(inlineHTML)</p>"
                plain.append(prefix + inlinePlain)
            }
        }

        mutating func closeContainers() {
            closeList()
            if inQuote { html += "</blockquote>" }
            inQuote = false
        }

        private mutating func closeList() {
            if let openList { html += "</\(openList)>" }
            openList = nil
        }

        /// The marker AppKit writes at the start of a list item ("\t•\t", "\t1.\t").
        private func markerLength(_ list: NSTextList, _ range: NSRange) -> Int? {
            let paragraph = (text.string as NSString).substring(with: range)
            for number in [itemNumber + 1, 1] {
                for candidate in ["\t\(list.marker(forItemNumber: number))\t", "\(list.marker(forItemNumber: number))\t"]
                where paragraph.hasPrefix(candidate) {
                    return (candidate as NSString).length
                }
            }
            return nil
        }

        private func freeTimes(in range: NSRange) -> FreeTimesModel? {
            var found: FreeTimesModel?
            text.enumerateAttribute(.attachment, in: range) { value, _, stop in
                if let attachment = value as? FreeTimesAttachment {
                    found = attachment.cell.freeTimes
                    stop.pointee = true
                }
            }
            return found
        }

        private func inline(_ range: NSRange) -> (String, String) {
            var html = ""
            var plain = ""
            guard range.length > 0 else { return ("", "") }
            text.enumerateAttributes(in: range) { attributes, run, _ in
                let raw = (text.string as NSString).substring(with: run).replacing("\u{FFFC}", with: "")
                guard !raw.isEmpty else { return }
                var piece = HTMLWriter.escaped(raw)
                let traits = (attributes[.font] as? NSFont).map { NSFontManager.shared.traits(of: $0) } ?? []
                if let underline = attributes[.underlineStyle] as? Int, underline != 0 { piece = "<u>\(piece)</u>" }
                if traits.contains(.italicFontMask) { piece = "<i>\(piece)</i>" }
                if traits.contains(.boldFontMask) { piece = "<b>\(piece)</b>" }
                if let link = Self.link(attributes[.link]) {
                    piece = "<a href=\"\(HTMLWriter.escaped(link).replacing("\"", with: "&quot;"))\">\(piece)</a>"
                    plain += raw == link ? raw : "\(raw) (\(link))"
                } else {
                    plain += raw
                }
                html += piece
            }
            return (html, plain)
        }

        private static func link(_ value: Any?) -> String? {
            switch value {
            case let url as URL: url.absoluteString
            case let string as String: string
            default: nil
            }
        }
    }

    static func escaped(_ text: String) -> String {
        text.replacing("&", with: "&amp;").replacing("<", with: "&lt;").replacing(">", with: "&gt;")
    }
}
