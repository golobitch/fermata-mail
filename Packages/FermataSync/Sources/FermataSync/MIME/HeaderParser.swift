import FermataCore
import Foundation

/// The headers Fermata stores for a message (spec sections 5 and 7).
public struct ParsedHeaders: Sendable, Equatable {
    public var from: EmailAddress?
    public var to: [EmailAddress]
    public var cc: [EmailAddress]
    /// Final review I7.
    public var replyTo: [EmailAddress] = []
    public var subject: String
    public var date: Date?
    public var messageID: String?
    public var inReplyTo: String?
    public var references: [String]
    public var listUnsubscribe: String?
    public var listUnsubscribePost: String?
    public var listID: String?
    public var authentication: Message.AuthenticationResult?
}

/// Reads a header block (task 1.4). Never fails: what can't be read is left empty.
public enum HeaderParser {
    public static func parse(_ header: Data) -> ParsedHeaders {
        let fields = HeaderFields(header)
        return ParsedHeaders(
            from: fields.first("from").flatMap { addresses(in: $0).first },
            to: fields.first("to").map(addresses(in:)) ?? [],
            cc: fields.first("cc").map(addresses(in:)) ?? [],
            replyTo: fields.first("reply-to").map(addresses(in:)) ?? [],
            subject: fields.first("subject").map(decodeEncodedWords) ?? "",
            date: fields.first("date").flatMap(date(from:)),
            messageID: fields.first("message-id").map { messageIDs(in: $0).first ?? $0.trimmingCharacters(in: .whitespaces) },
            inReplyTo: fields.first("in-reply-to").flatMap { messageIDs(in: $0).first },
            references: fields.first("references").map(messageIDs(in:)) ?? [],
            listUnsubscribe: fields.first("list-unsubscribe"),
            listUnsubscribePost: fields.first("list-unsubscribe-post"),
            listID: fields.first("list-id"),
            authentication: authentication(fields.first("authentication-results")))
    }

    // MARK: Encoded words (RFC 2047)

    /// Decodes `=?charset?B|Q?text?=` words; whitespace between two encoded words is dropped.
    static func decodeEncodedWords(_ value: String) -> String {
        let pattern = /=\?([^?\s]+)\?([BbQq])\?([^?]*)\?=/
        var result = ""
        var rest = Substring(value)
        var previousWasEncoded = false
        while let match = rest.firstMatch(of: pattern) {
            let between = rest[rest.startIndex..<match.range.lowerBound]
            if !(previousWasEncoded && between.allSatisfy(\.isWhitespace)) { result += between }
            result += decodeWord(charset: String(match.1), encoding: String(match.2), text: String(match.3))
            rest = rest[match.range.upperBound...]
            previousWasEncoded = true
        }
        return (result + rest).trimmingCharacters(in: .whitespaces)
    }

    private static func decodeWord(charset: String, encoding: String, text: String) -> String {
        let bytes: Data
        if encoding.uppercased() == "B" {
            bytes = Data(base64Encoded: text, options: .ignoreUnknownCharacters) ?? Data()
        } else {
            bytes = TransferDecoding.quotedPrintable(Data(text.replacing("_", with: " ").utf8))
        }
        return Charsets.decode(bytes, charset: charset)
    }

    // MARK: Addresses

    /// An address list: quoted names, angle addresses, bare addresses and groups
    /// (`Team: a@x, b@y;`, whose members are listed). Entries without "@" are skipped.
    static func addresses(in value: String) -> [EmailAddress] {
        var entries: [String] = []
        var current = ""
        var inQuote = false, inAngle = false, escaped = false, commentDepth = 0
        for character in value {
            if escaped {
                current.append(character)
                escaped = false
                continue
            }
            switch character {
            case "\\" where inQuote:
                escaped = true
                current.append(character)
            case "\"" where commentDepth == 0:
                inQuote.toggle()
                current.append(character)
            case "(" where !inQuote:
                commentDepth += 1
            case ")" where !inQuote && commentDepth > 0:
                commentDepth -= 1
            case _ where commentDepth > 0:
                continue
            case "<" where !inQuote:
                inAngle = true
                current.append(character)
            case ">" where !inQuote:
                inAngle = false
                current.append(character)
            case ":" where !inQuote && !inAngle:
                current = ""  // a group's name; its members follow
            case ",", ";":
                if inQuote || inAngle {
                    current.append(character)
                } else {
                    entries.append(current)
                    current = ""
                }
            default:
                current.append(character)
            }
        }
        entries.append(current)
        return entries.compactMap(mailbox(from:))
    }

    private static func mailbox(from entry: String) -> EmailAddress? {
        let text = entry.trimmingCharacters(in: .whitespaces)
        if let open = text.lastIndex(of: "<"), let close = text[open...].firstIndex(of: ">") {
            let address = text[text.index(after: open)..<close].trimmingCharacters(in: .whitespaces)
            guard address.contains("@") else { return nil }
            var name = String(text[..<open]).trimmingCharacters(in: .whitespaces)
            if name.hasPrefix("\""), name.hasSuffix("\""), name.count >= 2 {
                name = String(name.dropFirst().dropLast()).replacing("\\\"", with: "\"").replacing("\\\\", with: "\\")
            }
            name = decodeEncodedWords(name)
            return EmailAddress(name: name.isEmpty ? nil : name, address: address)
        }
        guard text.contains("@"), !text.contains(" ") else { return nil }
        return EmailAddress(name: nil, address: text)
    }

    /// `<…>` tokens, in order.
    static func messageIDs(in value: String) -> [String] {
        value.matches(of: /<[^<>\s]+>/).map { String($0.output) }
    }

    // MARK: Dates (RFC 5322)

    private static let utc: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()

    private static let months = ["jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec"]
    private static let zones: [String: Int] = [
        "ut": 0, "gmt": 0, "z": 0, "utc": 0,
        "est": -5, "edt": -4, "cst": -6, "cdt": -5, "mst": -7, "mdt": -6, "pst": -8, "pdt": -7,
    ]

    /// "Thu, 3 Dec 2026 14:00:00 +0100", with or without the weekday or seconds, numeric or
    /// obsolete zone names, comments ignored. `nil` when it doesn't read as a date.
    static func date(from value: String) -> Date? {
        let withoutComments = value.replacing(/\([^)]*\)/, with: " ")
        var tokens = withoutComments.split(whereSeparator: { $0.isWhitespace || $0 == "," }).map { $0.lowercased() }
        if let first = tokens.first, first.count == 3, Int(first) == nil, !months.contains(first) { tokens.removeFirst() }
        guard tokens.count >= 4,
            let day = Int(tokens[0]),
            let month = months.firstIndex(of: String(tokens[1].prefix(3))),
            var year = Int(tokens[2])
        else { return nil }
        if year < 50 { year += 2000 } else if year < 1000 { year += 1900 }
        let time = tokens[3].split(separator: ":").compactMap { Int($0) }
        guard time.count >= 2 else { return nil }
        var offsetSeconds = 0
        if tokens.count >= 5 {
            let zone = tokens[4]
            if let sign = zone.first, sign == "+" || sign == "-", zone.count == 5, let digits = Int(zone.dropFirst()) {
                offsetSeconds = (digits / 100 * 3600 + digits % 100 * 60) * (sign == "-" ? -1 : 1)
            } else if let hours = zones[zone] {
                offsetSeconds = hours * 3600
            }
        }
        let components = DateComponents(
            year: year, month: month + 1, day: day, hour: time[0], minute: time[1], second: time.count > 2 ? time[2] : 0)
        guard let local = utc.date(from: components) else { return nil }
        return local.addingTimeInterval(TimeInterval(-offsetSeconds))
    }

    // MARK: Authentication (spec section 7)

    /// From the top-most Authentication-Results: DMARC pass, DMARC fail (or SPF and DKIM both
    /// failing), otherwise no result; `nil` when the header is missing.
    static func authentication(_ value: String?) -> Message.AuthenticationResult? {
        guard let text = value?.lowercased() else { return nil }
        if text.contains("dmarc=pass") { return .pass }
        if text.contains("dmarc=fail") { return .fail }
        if text.contains("spf=fail"), text.contains("dkim=fail") { return .fail }
        return .noResult
    }
}

/// A header block's fields, unfolded, with lower-cased names, in order. Reading stops at the
/// first empty line.
struct HeaderFields {
    let fields: [(name: String, value: String)]

    init(_ data: Data) {
        let text = String(decoding: data, as: UTF8.self)
        var fields: [(name: String, value: String)] = []
        // "\r\n" is a single Character in Swift, so both line endings are separators.
        for line in text.split(omittingEmptySubsequences: false, whereSeparator: { $0 == "\n" || $0 == "\r\n" }) {
            if line.isEmpty { break }
            if let first = line.first, first == " " || first == "\t" {
                guard !fields.isEmpty else { continue }
                fields[fields.count - 1].value += " " + line.trimmingCharacters(in: .whitespaces)
                continue
            }
            guard let colon = line.firstIndex(of: ":") else { continue }
            fields.append((
                name: line[..<colon].trimmingCharacters(in: .whitespaces).lowercased(),
                value: line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)))
        }
        self.fields = fields
    }

    func first(_ name: String) -> String? {
        fields.first { $0.name == name }?.value
    }
}

/// A Content-Type or Content-Disposition value: the main value and its parameters, with
/// quoted strings, RFC 2231 extended and continued parameters, and encoded words decoded.
struct HeaderValue {
    let value: String
    let parameters: [String: String]

    init(_ text: String) {
        var parts: [String] = []
        var current = ""
        var inQuote = false
        for character in text {
            if character == "\"" { inQuote.toggle() }
            if character == ";", !inQuote {
                parts.append(current)
                current = ""
            } else {
                current.append(character)
            }
        }
        parts.append(current)
        value = parts.first?.trimmingCharacters(in: .whitespaces).lowercased() ?? ""

        var plain: [String: String] = [:]
        var extended: [String: [(index: Int, encoded: Bool, text: String)]] = [:]
        for part in parts.dropFirst() {
            guard let equals = part.firstIndex(of: "=") else { continue }
            var key = part[..<equals].trimmingCharacters(in: .whitespaces).lowercased()
            var raw = part[part.index(after: equals)...].trimmingCharacters(in: .whitespaces)
            if raw.hasPrefix("\""), raw.hasSuffix("\""), raw.count >= 2 { raw = String(raw.dropFirst().dropLast()) }
            let encoded = key.hasSuffix("*")
            if encoded { key.removeLast() }
            if let star = key.lastIndex(of: "*"), let index = Int(key[key.index(after: star)...]) {
                extended[String(key[..<star]), default: []].append((index, encoded, raw))
            } else if encoded {
                extended[key, default: []].append((0, true, raw))
            } else {
                plain[key] = HeaderParser.decodeEncodedWords(raw)
            }
        }
        for (key, pieces) in extended {
            plain[key] = Self.joinExtended(pieces.sorted { $0.index < $1.index })
        }
        parameters = plain
    }

    /// RFC 2231: `charset'language'percent-encoded`, possibly split over numbered pieces.
    private static func joinExtended(_ pieces: [(index: Int, encoded: Bool, text: String)]) -> String {
        var charset: String?
        var bytes = Data()
        for (position, piece) in pieces.enumerated() {
            var text = Substring(piece.text)
            if position == 0, piece.encoded {
                let fields = text.split(separator: "'", maxSplits: 2, omittingEmptySubsequences: false)
                if fields.count == 3 {
                    charset = String(fields[0])
                    text = fields[2]
                }
            }
            if piece.encoded {
                bytes.append(percentDecoded(text))
            } else {
                bytes.append(contentsOf: text.utf8)
            }
        }
        return Charsets.decode(bytes, charset: charset)
    }

    private static func percentDecoded(_ text: Substring) -> Data {
        var output = Data()
        let bytes = Array(text.utf8)
        var index = 0
        while index < bytes.count {
            if bytes[index] == UInt8(ascii: "%"), index + 2 < bytes.count,
                let high = TransferDecoding.hex(bytes[index + 1]), let low = TransferDecoding.hex(bytes[index + 2])
            {
                output.append(high << 4 | low)
                index += 3
            } else {
                output.append(bytes[index])
                index += 1
            }
        }
        return output
    }
}
