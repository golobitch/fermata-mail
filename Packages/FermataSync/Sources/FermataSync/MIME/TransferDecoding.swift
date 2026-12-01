import Foundation

/// Content-Transfer-Encoding: base64 and quoted-printable are decoded; 7bit, 8bit and binary
/// pass through. Both decoders skip what they can't read instead of failing.
enum TransferDecoding {
    static func decode(_ bytes: Data, encoding: String?) -> Data {
        switch encoding?.trimmingCharacters(in: .whitespaces).lowercased() {
        case "base64": Data(base64Encoded: bytes, options: .ignoreUnknownCharacters) ?? Data()
        case "quoted-printable": quotedPrintable(bytes)
        default: bytes
        }
    }

    /// The decoded size of a part without decoding it (attachments, RF-4): base64 by counting
    /// its characters, the rest by their length.
    static func decodedSize(of bytes: Data, encoding: String?) -> Int {
        guard encoding?.trimmingCharacters(in: .whitespaces).lowercased() == "base64" else { return bytes.count }
        var characters = 0
        var padding = 0
        bytes.withUnsafeBytes { buffer in
            for byte in buffer {
                switch byte {
                case UInt8(ascii: "A")...UInt8(ascii: "Z"), UInt8(ascii: "a")...UInt8(ascii: "z"),
                     UInt8(ascii: "0")...UInt8(ascii: "9"), UInt8(ascii: "+"), UInt8(ascii: "/"):
                    characters += 1
                case UInt8(ascii: "="):
                    padding += 1
                default:
                    break
                }
            }
        }
        return max(0, (characters + padding) / 4 * 3 - padding)
    }

    static func quotedPrintable(_ bytes: Data) -> Data {
        var output = Data(capacity: bytes.count)
        let input = [UInt8](bytes)
        var index = 0
        while index < input.count {
            let byte = input[index]
            guard byte == UInt8(ascii: "=") else {
                output.append(byte)
                index += 1
                continue
            }
            // Soft line break: "=" at the end of a line, with CRLF or LF.
            if index + 1 < input.count, input[index + 1] == 0x0A {
                index += 2
                continue
            }
            if index + 2 < input.count, input[index + 1] == 0x0D, input[index + 2] == 0x0A {
                index += 3
                continue
            }
            if index + 2 < input.count, let high = hex(input[index + 1]), let low = hex(input[index + 2]) {
                output.append(high << 4 | low)
                index += 3
                continue
            }
            output.append(byte)
            index += 1
        }
        return output
    }

    static func hex(_ byte: UInt8) -> UInt8? {
        switch byte {
        case UInt8(ascii: "0")...UInt8(ascii: "9"): byte - UInt8(ascii: "0")
        case UInt8(ascii: "A")...UInt8(ascii: "F"): byte - UInt8(ascii: "A") + 10
        case UInt8(ascii: "a")...UInt8(ascii: "f"): byte - UInt8(ascii: "a") + 10
        default: nil
        }
    }
}
