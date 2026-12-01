import CoreFoundation
import Foundation

/// Turns bytes in a named charset into text. An unknown or wrong charset decodes as UTF-8,
/// with replacement characters where the bytes don't fit (RF-4): text is never lost entirely.
enum Charsets {
    static func decode(_ bytes: some Collection<UInt8>, charset: String?) -> String {
        let data = Data(bytes)
        if let encoding = encoding(named: charset), encoding != .utf8, let text = String(data: data, encoding: encoding) {
            return text
        }
        return String(decoding: data, as: UTF8.self)
    }

    private static func encoding(named charset: String?) -> String.Encoding? {
        guard var name = charset?.trimmingCharacters(in: .whitespaces).lowercased(), !name.isEmpty else { return nil }
        if let star = name.firstIndex(of: "*") { name = String(name[..<star]) }  // RFC 2231 language suffix
        switch name {
        case "utf-8", "utf8": return .utf8
        case "us-ascii", "ascii": return .utf8
        default:
            let cfEncoding = CFStringConvertIANACharSetNameToEncoding(name as CFString)
            guard cfEncoding != kCFStringEncodingInvalidId else { return nil }
            return String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(cfEncoding))
        }
    }
}
