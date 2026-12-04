import AppKit
import Testing
@testable import Fermata
@testable import FermataScreens

/// Final review #2: a read message's sender must drop back to medium when its row is deselected.
struct MessageCellViewTests {
    private func weight(_ font: NSFont?) -> Int {
        NSFontManager.shared.weight(of: font ?? .systemFont(ofSize: 13))
    }

    @Test func senderWeightFollowsSelectionAndUnreadState() throws {
        let rows = MessageListModel.rows(.allInboxes, filter: .all, model: try fixtureModel())
        let items = rows.compactMap { row -> MessageRowItem? in
            if case .message(let item) = row { return item }
            return nil
        }
        let read = try #require(items.first { !$0.isUnread })
        let unread = try #require(items.first { $0.isUnread })
        let medium = weight(.systemFont(ofSize: 13, weight: .medium))
        let bold = weight(.systemFont(ofSize: 13, weight: .bold))

        let cell = MessageCellView()
        cell.configure(read)
        #expect(weight(cell.senderFont) == medium)
        cell.backgroundStyle = .emphasized
        #expect(weight(cell.senderFont) == bold)
        cell.backgroundStyle = .normal
        #expect(weight(cell.senderFont) == medium)

        cell.configure(unread)
        #expect(weight(cell.senderFont) == bold)
    }

    /// List only (MainCompact.dc.html): one 32 pt line, every label in its column.
    @Test func oneLineRowPutsEachLabelInItsColumn() throws {
        let rows = MessageListModel.rows(.allInboxes, filter: .all, model: try fixtureModel())
        let items = rows.compactMap { row -> MessageRowItem? in
            if case .message(let item) = row { return item }
            return nil
        }
        let travel = try #require(items.first { $0.dateChip != nil && $0.fileChip != nil })
        let width: CGFloat = 948
        let cell = MessageCellView(frame: NSRect(x: 0, y: 0, width: width, height: 32))
        cell.configure(travel, layout: .list)
        cell.layout()

        let columns = OneLineColumns(width: width)
        let frames = cell.labelFrames
        let subject = try #require(frames["subject"])
        let snippet = try #require(frames["snippet"])
        let dateChip = try #require(frames["dateChip"])
        let fileChip = try #require(frames["fileChip"])
        #expect(frames["sender"]?.minX == columns.from.x)
        #expect(subject.minX == columns.subject.x)
        #expect(snippet.minX > subject.maxX)
        #expect(fileChip.maxX == columns.subject.maxX)
        #expect(dateChip.maxX < fileChip.minX)
        #expect(frames["account"]?.minX == columns.account.x + 12)
        #expect(frames["time"]?.maxX == columns.date.maxX)
        for (name, frame) in frames {
            #expect(abs(frame.midY - 16) <= 1, "\(name) sits on the line")
        }
    }

    @Test func oneLineSubjectIsSemiboldWhenUnread() throws {
        let rows = MessageListModel.rows(.allInboxes, filter: .all, model: try fixtureModel())
        let items = rows.compactMap { row -> MessageRowItem? in
            if case .message(let item) = row { return item }
            return nil
        }
        let cell = MessageCellView()
        cell.configure(try #require(items.first { $0.isUnread }), layout: .list)
        #expect(weight(cell.subjectFont) == weight(.systemFont(ofSize: 13, weight: .semibold)))
        cell.backgroundStyle = .emphasized
        #expect(weight(cell.senderFont) == weight(.systemFont(ofSize: 13, weight: .bold)))
        cell.configure(try #require(items.first { !$0.isUnread }), layout: .list)
        #expect(weight(cell.subjectFont) == weight(.systemFont(ofSize: 13)))
        #expect(weight(cell.senderFont) == weight(.systemFont(ofSize: 13, weight: .medium)), "selection keeps a read sender at 500")
    }
}

/// RF-DM-2: a layer's colour is fixed when it is set, so the cell sets the unread dot, the
/// account swatch and the chips again when its appearance changes, resolved against the cell's own
/// appearance, never the app's (DM4, ruling 5).
extension MessageCellViewTests {
    /// Unread, with both chips, from the third account, whose purple is raised in dark.
    static let item = MessageRowItem(
        id: fixtureID(4, 99), sender: "Ana Novak", accountLabel: "Side project", accountColorHex: AccountColours.forNewAccounts[2],
        timeLabel: "09:42", subject: "Trip", snippet: "Tickets attached", dateChip: "Thu 3 Dec, 14:00", fileChip: "tickets.pdf",
        isUnread: true)

    @Test func layerColoursFollowAnAppearanceChange() throws {
        let cell = MessageCellView(frame: NSRect(x: 0, y: 0, width: 330, height: 96))
        cell.appearance = NSAppearance(named: .aqua)
        cell.configure(Self.item)
        try Self.expectColours(of: cell, in: .light, selected: false)

        cell.appearance = NSAppearance(named: .darkAqua)
        try Self.expectColours(of: cell, in: .dark, selected: false)
        cell.backgroundStyle = .emphasized
        try Self.expectColours(of: cell, in: .dark, selected: true)
        cell.appearance = NSAppearance(named: .aqua)
        try Self.expectColours(of: cell, in: .light, selected: true)
    }

    /// The window's appearance wins over the app's, both ways: a cell configured while it follows
    /// the app takes its window's colours once it is in the window, and one configured there keeps
    /// them through a change of selection.
    @Test func layerColoursFollowTheWindowNotTheApp() throws {
        let saved = NSApp.appearance
        defer { NSApp.appearance = saved }
        for (app, window, appearance) in [(NSAppearance.Name.darkAqua, NSAppearance.Name.aqua, Appearance.light), (.aqua, .darkAqua, .dark)] {
            NSApp.appearance = NSAppearance(named: app)
            let frame = NSRect(x: 0, y: 0, width: 330, height: 200)
            let host = NSWindow(contentRect: frame, styleMask: [.borderless], backing: .buffered, defer: false)
            host.isReleasedWhenClosed = false
            host.appearance = NSAppearance(named: window)
            host.contentView = NSView(frame: frame)

            let before = MessageCellView(frame: NSRect(x: 0, y: 0, width: 330, height: 96))
            before.configure(Self.item)
            host.contentView?.addSubview(before)
            try Self.expectColours(of: before, in: appearance, selected: false)

            let after = MessageCellView(frame: NSRect(x: 0, y: 100, width: 330, height: 96))
            host.contentView?.addSubview(after)
            after.configure(Self.item)
            try Self.expectColours(of: after, in: appearance, selected: false)
            after.backgroundStyle = .emphasized
            try Self.expectColours(of: after, in: appearance, selected: true)
        }
    }

    /// A selected message sits on the `accent` fill in both appearances, with its text, its unread
    /// dot and its chips' marks on it.
    @Test func selectedRowStaysOnAccentInBoth() throws {
        for (name, appearance) in [(NSAppearance.Name.aqua, Appearance.light), (.darkAqua, .dark)] {
            let row = MessageRowView(frame: NSRect(x: 0, y: 0, width: 330, height: 96))
            row.appearance = NSAppearance(named: name)
            row.isSelected = true
            let image = try #require(row.bitmapImageRepForCachingDisplay(in: row.bounds))
            row.cacheDisplay(in: row.bounds, to: image)
            let middle = try #require(image.colorAt(x: image.pixelsWide / 2, y: image.pixelsHigh / 2)?.usingColorSpace(.sRGB))
            let accent = PaletteColour.accent.value(in: appearance)
            #expect([(middle.redComponent, accent.red), (middle.greenComponent, accent.green), (middle.blueComponent, accent.blue)]
                .allSatisfy { abs($0 - $1) < 3 / 255 }, "the row's fill in \(appearance): \(middle)")

            let cell = MessageCellView(frame: NSRect(x: 0, y: 0, width: 330, height: 96))
            cell.appearance = NSAppearance(named: name)
            cell.configure(Self.item)
            cell.backgroundStyle = .emphasized
            try Self.expectColours(of: cell, in: appearance, selected: true)
        }
    }

    /// The unread dot in `accentText` (`onAccent` when selected), the chips on `field`
    /// (`chipOnSelection`), the account swatch as the rule shows it, and the sender in `text`
    /// (`onAccent`), all at their values in `appearance`.
    static func expectColours(of cell: MessageCellView, in appearance: Appearance, selected: Bool,
                              sourceLocation: SourceLocation = #_sourceLocation) throws {
        let layers = cell.layerColours
        let expected: [(String, RGBA)] = [
            ("dot", (selected ? PaletteColour.onAccent : .accentText).value(in: appearance)),
            ("dateChip", (selected ? PaletteColour.chipOnSelection : .field).value(in: appearance)),
            ("fileChip", (selected ? PaletteColour.chipOnSelection : .field).value(in: appearance)),
            ("accountSwatch", AccountColour.shown(AccountColours.stored(item.accountColorHex), in: appearance)),
        ]
        for (name, colour) in expected {
            let layer = try #require(layers[name].flatMap { NSColor(cgColor: $0)?.usingColorSpace(.sRGB) }, "\(name)",
                                     sourceLocation: sourceLocation)
            PaletteColourTests.expectEqual(
                RGBA(red: layer.redComponent, green: layer.greenComponent, blue: layer.blueComponent, alpha: layer.alphaComponent),
                colour, "\(name) in \(appearance)", sourceLocation: sourceLocation)
        }
        let sender = try #require(cell.senderColour, sourceLocation: sourceLocation)
        var resolved: NSColor?
        cell.effectiveAppearance.performAsCurrentDrawingAppearance { resolved = sender.usingColorSpace(.sRGB) }
        let text = try #require(resolved, sourceLocation: sourceLocation)
        PaletteColourTests.expectEqual(
            RGBA(red: text.redComponent, green: text.greenComponent, blue: text.blueComponent, alpha: text.alphaComponent),
            (selected ? PaletteColour.onAccent : .text).value(in: appearance), "sender in \(appearance)", sourceLocation: sourceLocation)
    }
}
