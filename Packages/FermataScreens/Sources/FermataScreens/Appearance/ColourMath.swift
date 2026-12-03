import Foundation

/// A colour in sRGB, each component from 0 to 1.
public nonisolated struct RGBA: Hashable, Sendable {
    public var red: Double
    public var green: Double
    public var blue: Double
    public var alpha: Double

    public init(red: Double, green: Double, blue: Double, alpha: Double = 1) {
        self.red = red
        self.green = green
        self.blue = blue
        self.alpha = alpha
    }

    /// What the eye sees of this colour drawn over `background`: its alpha composited away.
    public func flattened(onto background: RGBA) -> RGBA {
        let mix = { (over: Double, under: Double) in over * alpha + under * (1 - alpha) }
        return RGBA(red: mix(red, background.red), green: mix(green, background.green), blue: mix(blue, background.blue))
    }
}

/// A colour in OKLab (Björn Ottosson, 2020): perceived lightness from 0 to 1, and two axes
/// whose length is the chroma. OKLCH is the same with the axes as chroma and hue (DM3).
public nonisolated struct OKLab: Hashable, Sendable {
    public var lightness: Double
    public var a: Double
    public var b: Double

    public var chroma: Double { (a * a + b * b).squareRoot() }
}

/// The measures dark mode works with (spec section 13). This half reads colours and measures
/// them, contrast included; DM3 adds the way back from OKLCH.
public nonisolated enum ColourMath {
    /// WCAG 2's relative luminance, 0 for black to 1 for white. Alpha is ignored: flatten first.
    public static func relativeLuminance(of colour: RGBA) -> Double {
        0.2126 * linear(colour.red) + 0.7152 * linear(colour.green) + 0.0722 * linear(colour.blue)
    }

    /// WCAG 2's contrast ratio between two colours, from 1 (the same) to 21 (black and white),
    /// whichever comes first. Alpha is ignored: flatten first.
    public static func contrast(_ first: RGBA, _ second: RGBA) -> Double {
        let (one, other) = (relativeLuminance(of: first), relativeLuminance(of: second))
        return (max(one, other) + 0.05) / (min(one, other) + 0.05)
    }

    /// The colour in OKLab. Alpha is ignored: flatten first.
    public static func oklab(of colour: RGBA) -> OKLab {
        let (r, g, b) = (linear(colour.red), linear(colour.green), linear(colour.blue))
        let l = cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b)
        let m = cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b)
        let s = cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b)
        return OKLab(lightness: 0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s,
                     a: 1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s,
                     b: 0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s)
    }

    /// An sRGB component without its gamma.
    static func linear(_ component: Double) -> Double {
        component <= 0.04045 ? component / 12.92 : pow((component + 0.055) / 1.055, 2.4)
    }
}

extension RGBA {
    /// A colour as CSS and HTML mail write it: a hash and 3, 4, 6 or 8 hex digits, the
    /// functional sRGB forms (red-green-blue or hue-saturation-lightness, with or without an
    /// alpha, comma- or space-separated), a named colour (`CSSColourNames`) or `transparent`.
    /// A trailing `!important` is ignored. Anything else, such as `inherit`, a variable or a
    /// colour space mail doesn't use, is `nil`.
    public nonisolated init?(css text: String) {
        var value = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if value.hasSuffix("!important") {
            value = String(value.dropLast("!important".count)).trimmingCharacters(in: .whitespaces)
        }
        if value.hasPrefix("#") {
            guard let colour = Self(hexDigits: value.dropFirst()) else { return nil }
            self = colour
        } else if let open = value.firstIndex(of: "("), value.hasSuffix(")") {
            let name = value[..<open].trimmingCharacters(in: .whitespaces)
            let arguments = value[value.index(after: open)..<value.index(before: value.endIndex)]
                .split(whereSeparator: { $0 == "," || $0 == "/" || $0 == " " }).map(String.init)
            guard let colour = Self(function: name, arguments) else { return nil }
            self = colour
        } else if value == "transparent" {
            self = CSSColourNames.transparent
        } else if let packed = CSSColourNames.values[value] {
            self.init(packed: packed)
        } else {
            return nil
        }
    }

    /// The colour as CSS writes it, and as the palette's table does: `#RRGGBB`, or `#RRGGBBAA`
    /// with an alpha.
    public nonisolated var cssHex: String {
        let channels = alpha < 1 ? [red, green, blue, alpha] : [red, green, blue]
        return "#" + channels.map { String(format: "%02X", Int(($0 * 255).rounded())) }.joined()
    }

    /// 3, 4, 6 or 8 hex digits: red, green, blue and an optional alpha.
    nonisolated init?(hexDigits digits: Substring) {
        guard [3, 4, 6, 8].contains(digits.count), digits.allSatisfy(\.isHexDigit), let value = UInt64(digits, radix: 16) else {
            return nil
        }
        let short = digits.count <= 4
        let width: UInt64 = short ? 4 : 8
        let count = digits.count / (short ? 1 : 2)
        let channels = (0..<count).reversed().map { index in
            let channel = (value >> (UInt64(index) * width)) & (short ? 0xF : 0xFF)
            return Double(short ? channel * 17 : channel) / 255
        }
        self.init(red: channels[0], green: channels[1], blue: channels[2], alpha: channels.count == 4 ? channels[3] : 1)
    }

    /// A packed 0xRRGGBB value, opaque.
    nonisolated init(packed: UInt32) {
        self.init(red: Double((packed >> 16) & 0xFF) / 255, green: Double((packed >> 8) & 0xFF) / 255,
                  blue: Double(packed & 0xFF) / 255)
    }

    private nonisolated init?(function name: String, _ arguments: [String]) {
        guard arguments.count == 3 || arguments.count == 4 else { return nil }
        let alpha = arguments.count == 4 ? Self.fraction(arguments[3], scale: 1) : 1
        guard let alpha else { return nil }
        switch name {
        case "rgb", "rgba":
            let channels = arguments.prefix(3).compactMap { Self.fraction($0, scale: 255) }
            guard channels.count == 3 else { return nil }
            self.init(red: channels[0], green: channels[1], blue: channels[2], alpha: alpha)
        case "hsl", "hsla":
            guard let hue = Self.degrees(arguments[0]), let saturation = Self.fraction(arguments[1], scale: 100),
                let lightness = Self.fraction(arguments[2], scale: 100)
            else { return nil }
            self = Self(hue: hue, saturation: saturation, lightness: lightness, alpha: alpha)
        default:
            return nil
        }
    }

    /// The standard conversion from hue, saturation and lightness (CSS Color 4).
    private nonisolated init(hue: Double, saturation: Double, lightness: Double, alpha: Double) {
        let channel = { (n: Double) -> Double in
            let k = (n + hue / 30).truncatingRemainder(dividingBy: 12)
            let a = saturation * min(lightness, 1 - lightness)
            return lightness - a * max(-1, min(k - 3, 9 - k, 1))
        }
        self.init(red: channel(0), green: channel(8), blue: channel(4), alpha: alpha)
    }

    /// A number out of `scale`, or a percentage, as a fraction clamped to 0...1.
    private nonisolated static func fraction(_ text: String, scale: Double) -> Double? {
        let value = text.hasSuffix("%") ? Double(text.dropLast()).map { $0 / 100 } : Double(text).map { $0 / scale }
        return value.map { min(max($0, 0), 1) }
    }

    /// A hue in degrees from 0 to 360, written bare or in deg, turn, rad or grad.
    private nonisolated static func degrees(_ text: String) -> Double? {
        let units: [(suffix: String, perDegree: Double)] = [("deg", 1), ("grad", 0.9), ("rad", 180 / .pi), ("turn", 360), ("", 1)]
        for unit in units where text.hasSuffix(unit.suffix) {
            guard let number = Double(text.dropLast(unit.suffix.count)) else { return nil }
            let degrees = (number * unit.perDegree).truncatingRemainder(dividingBy: 360)
            return degrees < 0 ? degrees + 360 : degrees
        }
        return nil
    }
}
