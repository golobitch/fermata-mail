import Foundation
import Testing
@testable import FermataScreens

/// Dark mode, DM2 and DM3: the palette is written from the table in spec section 13, which stays
/// the source, light and dark values alike.
struct PaletteTests {
    @Test func namesAreUnique() {
        let names = Palette.all.map(\.name)
        #expect(Set(names).count == names.count, "repeated: \(names.filter { name in names.filter { $0 == name }.count > 1 })")
    }

    @Test func matchesTheSpecTable() throws {
        let rows = try Self.specRows()
        #expect(rows.count == 51, "the table in section 13 has 51 rows")
        #expect(Palette.all.map(\.name) == rows.map(\.name))
        for (colour, row) in zip(Palette.all, rows) {
            let light = try #require(RGBA(css: row.light), "\(row.name): \(row.light)")
            let dark = try #require(RGBA(css: row.dark), "\(row.name): \(row.dark)")
            #expect(colour.light == light, "\(colour.name): light \(colour.light.cssHex) is not the table's \(row.light)")
            #expect(colour.dark == dark, "\(colour.name): dark \(colour.dark.cssHex) is not the table's \(row.dark)")
        }
    }

    @Test func everyPairNamesTwoColours() {
        #expect(!Palette.pairs.isEmpty)
        let names = Set(Palette.all.map(\.name))
        for pair in Palette.pairs {
            #expect(names.contains(pair.foreground.name) && Palette.all.contains(pair.foreground), "\(pair.foreground.name) is not in the palette")
            #expect(names.contains(pair.background.name) && Palette.all.contains(pair.background), "\(pair.background.name) is not in the palette")
            #expect(pair.foreground != pair.background, "\(pair.foreground.name) on itself")
        }
        let listed = Palette.pairs.map { "\($0.foreground.name) on \($0.background.name)" }
        #expect(Set(listed).count == listed.count, "listed twice: \(listed.filter { name in listed.filter { $0 == name }.count > 1 })")
    }

    @Test func cssHexWritesTheTablesForm() {
        #expect(PaletteColour.imageBox.light.cssHex == "#F2F2F4")
        #expect(PaletteColour.weekend.light.cssHex == "#ECECEE73")
        #expect(PaletteColour.segmentShadow.light.cssHex == "#0000001F")
    }

    @Test func valueFollowsTheAppearance() {
        #expect(PaletteColour.content.value(in: .light) == PaletteColour.content.light)
        #expect(PaletteColour.content.value(in: .dark) == PaletteColour.content.dark)
        #expect(PaletteColour.content.value(in: .light) != PaletteColour.content.value(in: .dark))
    }

    /// The rows of the palette table in section 13: name, light value and dark value, in order.
    static func specRows() throws -> [(name: String, light: String, dark: String)] {
        let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let spec = try String(contentsOf: root.appending(path: "docs/SPEC.md"), encoding: .utf8)
        let section = try #require(spec.components(separatedBy: "\n## 13.").dropFirst().first?.components(separatedBy: "\n## ").first)
        return section.split(separator: "\n").compactMap { line in
            guard let match = line.wholeMatch(of: /\| `(\w+)` \| `(#[0-9A-F]+)` \| `(#[0-9A-F]+)` \|.*/) else { return nil }
            return (String(match.1), String(match.2), String(match.3))
        }
    }
}
