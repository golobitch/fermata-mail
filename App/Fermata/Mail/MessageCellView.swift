import AppKit
import FermataScreens

/// One message row, built from AppKit labels and laid out by hand so 100,000 rows scroll
/// smoothly (Main.dc.html, messages section: padding 8 10 9 6, three 13 pt lines, chip row).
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

    /// The sender label's font, for tests.
    var senderFont: NSFont? { sender.font }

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

    func configure(_ item: MessageRowItem) {
        self.item = item
        sender.stringValue = item.sender
        account.stringValue = item.accountLabel
        accountSwatch.layer?.backgroundColor = NSColor(hex: item.accountColorHex).cgColor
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

    private func applyColours() {
        let selected = backgroundStyle == .emphasized
        let primary: NSColor = selected ? .white : NSColor(hex: "#1D1D1F")
        let secondary: NSColor = selected ? .white : NSColor(hex: "#5E5E63")
        sender.textColor = primary
        subject.textColor = primary
        account.textColor = secondary
        time.textColor = secondary
        snippet.textColor = secondary
        // 700 when unread or selected, else 500 (Main.dc.html).
        sender.font = .systemFont(ofSize: 13, weight: selected || item?.isUnread == true ? .bold : .medium)
        dot.layer?.backgroundColor = (item?.isUnread == true ? (selected ? NSColor.white : NSColor(hex: "#0A7C86")) : .clear).cgColor
        dateChip.isSelectedRow = selected
        fileChip.isSelectedRow = selected
    }

    override func layout() {
        super.layout()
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
        dateChip.isHidden = dateChip.text == nil
        fileChip.isHidden = fileChip.text == nil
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
        didSet { layer?.backgroundColor = (isSelectedRow ? NSColor.white : NSColor(hex: "#F0F0F3")).cgColor }
    }

    var fittingWidth: CGFloat { 7 + 12 + 4 + MessageCellView.textWidth(label) + 7 }

    override var isFlipped: Bool { true }

    init(symbol: String, bold: Bool) {
        label = MessageCellView.label(size: 11, weight: bold ? .semibold : .regular)
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = 5
        layer?.backgroundColor = NSColor(hex: "#F0F0F3").cgColor
        // A palette colour, not a template tint: a selected row's emphasised style would turn a template white.
        let configuration = NSImage.SymbolConfiguration(pointSize: 10, weight: .semibold)
            .applying(.init(paletteColors: [NSColor(hex: "#1D1D1F")]))
        icon.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?.withSymbolConfiguration(configuration)
        label.textColor = NSColor(hex: "#1D1D1F")
        addSubview(icon)
        addSubview(label)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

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
        title.textColor = NSColor(hex: "#5E5E63")
        addSubview(title)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    func configure(_ text: String) { title.stringValue = text }

    override func layout() {
        super.layout()
        title.frame = NSRect(x: 10, y: 10, width: bounds.width - 20, height: 14)
    }
}
