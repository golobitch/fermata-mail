// Things that look like colours and are not. None of these lines may trip the check: a comment
// such as this one may say #FFFFFF, .white or rgb(0, 0, 0).
#if DEBUG
let name = value.trimmingCharacters(in: .whitespaces)
let text = value.trimmingCharacters(in: .whitespacesAndNewlines)
#endif
let entity = "&#123; and &#8203;"
let clear = Color.clear
let nothing: NSColor = .clear
let ink = Theme.secondary
let quiet = NSColor.palette(.secondary)
let page = Color(palette: .text)
label.textColor = NSColor.palette(.text)
layer?.backgroundColor = NSColor.palette(.field).cgColor
let attributes: [NSAttributedString.Key: Any] = [.foregroundColor: NSColor.palette(.text)]
let action = #selector(NSText.paste(_:))
if #available(macOS 27, *) {}
let weight = Font.Weight.black
let rule = #"{"trigger": {"url-filter": ".*"}}"#
let link = "https://example.test/path" // and a trailing comment with #000
let quoted = #"say "hi"#; let count = 1 // a raw string's quotes, then a comment with .white
let parsed = Color(.sRGB, red: Double(value >> 16) / 255, green: 0, blue: 0)
let colour = RGBA(red: channels[0], green: channels[1], blue: channels[2])
// The background modifier and system names that are not colours.
view.background(Theme.sidebar)
view.background(WindowAccessor { window in model.window = window })
view.background(isSelected ? Theme.selectedRow : .clear, in: RoundedRectangle(cornerRadius: 6))
Rectangle().fill(Theme.hairline).overlay(alignment: .bottom) { EmptyView() }
let quieter = Color(palette: .secondary)
Task(priority: .background) {}
image.aspectRatio(contentMode: .fill)
row.redacted(reason: .placeholder)
if phase == .background {}
text.textSelection(.enabled)
link.accessibilityAddTraits(.isLink)
menu.addItem(NSMenuItem.separator())
window.windowBackgroundDragBehavior(.enabled)
// Assets that are not colours, and colours that are data.
let logo = Image("Logo")
let icon = NSImage(named: "AppIcon")
let dot = Color(hex: account.colorHex)
// AppKit's own type of the same name, which is a cell's state.
override var backgroundStyle: NSView.BackgroundStyle { didSet {} }
