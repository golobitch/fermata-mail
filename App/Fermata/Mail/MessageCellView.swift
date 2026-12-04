import AppKit
import FermataScreens

/// One message row, built from AppKit labels and laid out by hand so 100,000 rows scroll
/// smoothly. Split: Main.dc.html, messages section (padding 8 10 9 6, three 13 pt lines, chip
/// row). List only: MainCompact.dc.html, one 32 pt line in `OneLineColumns`.
final class MessageCellView: NSTableCellView {
    static let identifier = NSUserInterfaceItemIdentifier("MessageCell")

    private let dot = NSView()
    private let sender = MessageCellView.label(size: 13, weight: .medium)
    private let accountSwatch = NSView()
    private let account = MessageCellView.label(size: 11)
    private let time = MessageCellView.label(size: 11)
    private let subject = MessageCellView.label(size: 13)
    private let snippet = MessageCellView.label(size: 13)
    private let dateChip = ChipView(symbol: "calendar", bold: true)
    private let fileChip = ChipView(symbol: "paperclip", bold: false)
    private var item: MessageRowItem?
    /// Named so it doesn't clash with NSView's `layout()`.
    private var mailLayout: MailLayout = .split

    /// The sender and subject labels' fonts, for tests.
    var senderFont: NSFont? { sender.font }
    var subjectFont: NSFont? { subject.font }
    /// Each label's frame by name, for tests.
    var labelFrames: [String: NSRect] {
        ["sender": sender.frame, "subject": subject.frame, "snippet": snippet.frame, "account": account.frame,
         "time": time.frame, "dateChip": dateChip.frame, "fileChip": fileChip.frame]
    }
    /// The colours set on layers by name, for tests: the unread dot, the account swatch and the chips.
    var layerColours: [String: CGColor] {
        ["dot": dot, "accountSwatch": accountSwatch, "dateChip": dateChip, "fileChip": fileChip]
            .compactMapValues { $0.layer?.backgroundColor }
    }
    /// The sender's text colour, for tests.
    var senderColour: NSColor? { sender.textColor }

    override var isFlipped: Bool { true }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        identifier = Self.identifier
        dot.wantsLayer = true
        dot.layer?.cornerRadius = 4
        accountSwatch.wantsLayer = true
        accountSwatch.layer?.cornerRadius = 2
        for view in [dot, sender, accountSwatch, account, time, subject, snippet, dateChip, fileChip] {
            addSubview(view)
        }
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    func configure(_ item: MessageRowItem, layout: MailLayout = .split) {
        self.item = item
        mailLayout = layout
        sender.stringValue = item.sender
        account.stringValue = item.accountLabel
        time.stringValue = item.timeLabel
        subject.stringValue = item.subject
        snippet.stringValue = item.snippet
        dateChip.text = item.dateChip
        fileChip.text = item.fileChip
        applyColours()
        needsLayout = true
    }

    override var backgroundStyle: NSView.BackgroundStyle {
        didSet { applyColours() }
    }

    /// A layer's colour stays as it was set, so the light and dark values are swapped here (RF-DM-2).
    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        applyColours()
    }

    private func applyColours() {
        let selected = backgroundStyle == .emphasized
        let primary: NSColor = selected ? .palette(.onAccent) : .palette(.text)
        let secondary: NSColor = selected ? .palette(.onAccent) : .palette(.secondary)
        sender.textColor = primary
        subject.textColor = primary
        account.textColor = secondary
        time.textColor = secondary
        snippet.textColor = secondary
        let unread = item?.isUnread == true
        switch mailLayout {
        case .split:
            // 700 when unread or selected, else 500 (Main.dc.html).
            sender.font = .systemFont(ofSize: 13, weight: selected || unread ? .bold : .medium)
            subject.font = .systemFont(ofSize: 13)
        case .list:
            // Sender 700 when unread, else 500; subject 600 when unread, else 400 (MainCompact.dc.html).
            sender.font = .systemFont(ofSize: 13, weight: unread ? .bold : .medium)
            subject.font = .systemFont(ofSize: 13, weight: unread ? .semibold : .regular)
        }
        // List only lines its dates up at the right edge, in tabular figures.
        time.alignment = mailLayout == .list ? .right : .natural
        time.font = mailLayout == .list ? .monospacedDigitSystemFont(ofSize: 11, weight: .regular) : .systemFont(ofSize: 11)
        // Resolved against the cell's own appearance, which is its window's, not the app's.
        effectiveAppearance.performAsCurrentDrawingAppearance {
            dot.layer?.backgroundColor = (unread ? NSColor.palette(selected ? .onAccent : .accentText) : .clear).cgColor
            accountSwatch.layer?.backgroundColor = item.map { NSColor(account: $0.accountColorHex, in: Appearance(effectiveAppearance)).cgColor }
        }
        dateChip.isSelectedRow = selected
        fileChip.isSelectedRow = selected
    }

    override func layout() {
        super.layout()
        switch mailLayout {
        case .split: layoutSplit()
        case .list: layoutOneLine()
        }
        dateChip.isHidden = dateChip.text == nil
        fileChip.isHidden = fileChip.text == nil
    }

    /// One 32 pt line: dot, From, Subject (subject, start of the body, chips), Account, Date.
    private func layoutOneLine() {
        let columns = OneLineColumns(width: bounds.width)
        let middle = bounds.height / 2
        let textHeight: CGFloat = 17
        let smallHeight: CGFloat = 15
        dot.frame = NSRect(x: columns.dot.x, y: middle - 4, width: 8, height: 8)
        sender.frame = NSRect(x: columns.from.x, y: middle - textHeight / 2, width: columns.from.width, height: textHeight)

        let chips = [dateChip, fileChip].filter { $0.text != nil }
        let parts = OneLineColumns.subjectParts(in: columns.subject, subjectWidth: Self.textWidth(subject),
                                                chipWidths: chips.map(\.fittingWidth))
        subject.frame = NSRect(x: parts.subject.x, y: middle - textHeight / 2, width: parts.subject.width, height: textHeight)
        snippet.frame = NSRect(x: parts.snippet.x, y: middle - textHeight / 2, width: parts.snippet.width, height: textHeight)
        snippet.isHidden = parts.snippet.width < 1
        for (chip, span) in zip(chips, parts.chips) {
            chip.frame = NSRect(x: span.x, y: middle - 10, width: span.width, height: 20)
        }

        accountSwatch.frame = NSRect(x: columns.account.x, y: middle - 3.5, width: 7, height: 7)
        account.frame = NSRect(x: columns.account.x + 12, y: middle - smallHeight / 2, width: columns.account.width - 12, height: smallHeight)
        time.frame = NSRect(x: columns.date.x, y: middle - smallHeight / 2, width: columns.date.width, height: smallHeight)
    }

    private func layoutSplit() {
        snippet.isHidden = false
        let lineHeight: CGFloat = 17.5
        let left: CGFloat = 6 + 8 + 8
        let right = bounds.width - 10
        let top: CGFloat = 8
        dot.frame = NSRect(x: 6, y: top + 5, width: 8, height: 8)

        let timeWidth = Self.textWidth(time)
        time.frame = NSRect(x: right - timeWidth, y: top + 1, width: timeWidth, height: 15)
        let accountWidth = Self.textWidth(account)
        account.frame = NSRect(x: time.frame.minX - 8 - accountWidth, y: top + 1, width: accountWidth, height: 15)
        accountSwatch.frame = NSRect(x: account.frame.minX - 11, y: top + 5, width: 7, height: 7)
        sender.frame = NSRect(x: left, y: top, width: max(0, accountSwatch.frame.minX - 8 - left), height: lineHeight)

        subject.frame = NSRect(x: left, y: top + lineHeight + 1, width: right - left, height: lineHeight)
        snippet.frame = NSRect(x: left, y: top + 2 * (lineHeight + 1), width: right - left, height: lineHeight)

        var chipX = left
        let chipY = top + 3 * lineHeight + 2 + 5
        for chip in [dateChip, fileChip] where chip.text != nil {
            let width = min(chip.fittingWidth, right - chipX)
            chip.frame = NSRect(x: chipX, y: chipY, width: max(0, width), height: 20)
            chipX += width + 6
        }
    }

    /// The width a single-line label needs for its whole text (truncating labels report less).
    static func textWidth(_ label: NSTextField) -> CGFloat {
        ceil(label.attributedStringValue.size().width) + 4
    }

    static func label(size: CGFloat, weight: NSFont.Weight = .regular) -> NSTextField {
        let label = NSTextField(labelWithString: "")
        label.font = .systemFont(ofSize: size, weight: weight)
        label.lineBreakMode = .byTruncatingTail
        label.maximumNumberOfLines = 1
        label.cell?.truncatesLastVisibleLine = true
        return label
    }
}

/// The small rounded chip under a message: a date ("Thu 3 Dec, 14:00") or a file name.
final class ChipView: NSView {
    private let icon = NSImageView()
    private let label: NSTextField
    var text: String? {
        didSet { label.stringValue = text ?? "" }
    }
    var isSelectedRow = false {
        didSet { applyBackground() }
    }

    var fittingWidth: CGFloat { 7 + 12 + 4 + MessageCellView.textWidth(label) + 7 }

    override var isFlipped: Bool { true }

    init(symbol: String, bold: Bool) {
        label = MessageCellView.label(size: 11, weight: bold ? .semibold : .regular)
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = 5
        applyBackground()
        // A palette colour, not a template tint: a selected row's emphasised style would turn a template white.
        let configuration = NSImage.SymbolConfiguration(pointSize: 10, weight: .semibold)
            .applying(.init(paletteColors: [.palette(.text)]))
        icon.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?.withSymbolConfiguration(configuration)
        label.textColor = .palette(.text)
        addSubview(icon)
        addSubview(label)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        applyBackground()
    }

    /// `field`, or `chipOnSelection` on a selected row, resolved against the chip's own appearance.
    private func applyBackground() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.backgroundColor = NSColor.palette(isSelectedRow ? .chipOnSelection : .field).cgColor
        }
    }

    override func layout() {
        super.layout()
        icon.frame = NSRect(x: 7, y: 4, width: 12, height: 12)
        label.frame = NSRect(x: 23, y: 3, width: max(0, bounds.width - 30), height: 14)
    }
}

/// "Today", "Yesterday" and the other day headings.
final class GroupCellView: NSTableCellView {
    static let identifier = NSUserInterfaceItemIdentifier("GroupCell")
    private let title = MessageCellView.label(size: 11, weight: .semibold)

    override var isFlipped: Bool { true }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        identifier = Self.identifier
        title.textColor = .palette(.secondary)
        addSubview(title)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    func configure(_ text: String) { title.stringValue = text }

    override func layout() {
        super.layout()
        title.frame = NSRect(x: 10, y: 10, width: bounds.width - 20, height: 14)
    }
}
