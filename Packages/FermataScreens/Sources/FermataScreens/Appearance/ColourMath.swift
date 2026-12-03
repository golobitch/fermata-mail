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
/// whose length is the chroma. OKLCH is the same colour with the axes as a chroma and a hue, which
/// the rules for account colours and event blocks work in.
public nonisolated struct OKLab: Hashable, Sendable {
    public var lightness: Double
    public var a: Double
    public var b: Double

    public var chroma: Double { (a * a + b * b).squareRoot() }

    /// The hue angle in degrees, from 0 up to 360. A grey's means nothing.
    public var hue: Double {
        let degrees = atan2(b, a) * 180 / .pi
        return degrees < 0 ? degrees + 360 : degrees
    }
}

public nonisolated extension OKLab {
    /// The colour written in OKLCH: a lightness, a chroma and a hue angle in degrees.
    init(lightness: Double, chroma: Double, hue: Double) {
        let radians = hue * .pi / 180
        self.init(lightness: lightness, a: chroma * cos(radians), b: chroma * sin(radians))
    }
}

/// The measures dark mode works with (spec section 13): reading a colour's luminance, contrast and
/// OKLab values, and the way back from OKLab to sRGB.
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

    /// The colour in sRGB with its lightness and hue, its chroma lowered only as far as staying in
    /// sRGB needs. A lightness outside 0...1 is taken as 0 or 1.
    public static func srgb(fitting colour: OKLab) -> RGBA {
        let lightness = min(max(colour.lightness, 0), 1)
        let wanted = OKLab(lightness: lightness, a: colour.a, b: colour.b)
        if let inside = srgb(of: wanted) { return inside }
        // Every grey lies inside, so the chroma that fits lies between none and the colour's own.
        var (inside, outside) = (0.0, colour.chroma)
        for _ in 0..<40 {
            let middle = (inside + outside) / 2
            if srgb(of: OKLab(lightness: lightness, chroma: middle, hue: colour.hue)) == nil {
                outside = middle
            } else {
                inside = middle
            }
        }
        return encoded(linearSRGB(of: OKLab(lightness: lightness, chroma: inside, hue: colour.hue)))
    }

    /// The colour in sRGB, or nil when it lies outside sRGB.
    static func srgb(of colour: OKLab) -> RGBA? {
        // The conversion's constants carry ten digits, so a colour on sRGB's edge, white
        // included, can land a hair outside it.
        let margin = 1e-6
        let linear = linearSRGB(of: colour)
        guard linear.allSatisfy({ (-margin...1 + margin).contains($0) }) else { return nil }
        return encoded(linear)
    }

    /// OKLab back to linear sRGB, red, green and blue, which lie outside 0...1 for a colour sRGB
    /// can't show.
    private static func linearSRGB(of colour: OKLab) -> [Double] {
        let cube = { (value: Double) in value * value * value }
        let l = cube(colour.lightness + 0.3963377774 * colour.a + 0.2158037573 * colour.b)
        let m = cube(colour.lightness - 0.1055613458 * colour.a - 0.0638541728 * colour.b)
        let s = cube(colour.lightness - 0.0894841775 * colour.a - 1.2914855480 * colour.b)
        return [4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s,
                -1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s,
                -0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s]
    }

    /// Linear red, green and blue as an sRGB colour, each held to 0...1.
    private static func encoded(_ linear: [Double]) -> RGBA {
        let channels = linear.map { gamma(min(max($0, 0), 1)) }
        return RGBA(red: channels[0], green: channels[1], blue: channels[2])
    }

    /// An sRGB component without its gamma.
    static func linear(_ component: Double) -> Double {
        component <= 0.04045 ? component / 12.92 : pow((component + 0.055) / 1.055, 2.4)
    }

    /// A linear component with sRGB's gamma.
    static func gamma(_ component: Double) -> Double {
        component <= 0.0031308 ? component * 12.92 : 1.055 * pow(component, 1 / 2.4) - 0.055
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
