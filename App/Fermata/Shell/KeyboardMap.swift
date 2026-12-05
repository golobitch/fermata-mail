import FermataCore
import FermataScreens
import SwiftUI

/// Every keyboard shortcut, in one table the menus read (task 2.6). Apple Mail's shortcuts are
/// the base (owner's answer 4, 2026-12-01). Delete is ⌫ in the message list itself, never a
/// menu shortcut: ⌘⌫ deletes to the start of a line in any text field (final review I9).
/// Search takes Apple Mail's ⌥⌘F, since ⌘K adds a link in Compose.
enum KeyboardMap {
    struct Entry: Identifiable {
        let action: String
        let key: KeyEquivalent
        let modifiers: EventModifiers
        /// Whether a menu item carries it; the message list handles Delete itself, and Return
        /// and Esc, which a menu would take from every text field.
        var inMenu = true
        /// Where the key works, when not everywhere ("List only").
        var note: String? = nil
        var id: String { action }

        var shortcut: KeyboardShortcut { KeyboardShortcut(key, modifiers: modifiers) }

        /// "⌃⌘A", in the order macOS menus show modifiers.
        var display: String {
            var text = ""
            if modifiers.contains(.control) { text += "⌃" }
            if modifiers.contains(.option) { text += "⌥" }
            if modifiers.contains(.shift) { text += "⇧" }
            if modifiers.contains(.command) { text += "⌘" }
            switch key {
            case .delete: text += "⌫"
            case .downArrow: text += "↓"
            case .upArrow: text += "↑"
            case .return: text += "↩"
            case .escape: text += "⎋"
            default: text += String(key.character).uppercased()
            }
            return text
        }
    }

    static let entries: [Entry] = [
        Entry(action: "New Message", key: "n", modifiers: .command),
        Entry(action: "Reply", key: "r", modifiers: .command),
        Entry(action: "Reply All", key: "r", modifiers: [.shift, .command]),
        Entry(action: "Forward", key: "f", modifiers: [.shift, .command]),
        Entry(action: "Send", key: "d", modifiers: [.shift, .command]),
        Entry(action: "Undo Send", key: "z", modifiers: .command),
        Entry(action: "Archive", key: "a", modifiers: [.control, .command]),
        Entry(action: "Delete", key: .delete, modifiers: [], inMenu: false),
        Entry(action: "Flag", key: "l", modifiers: [.shift, .command]),
        Entry(action: "Mark as Read or Unread", key: "u", modifiers: [.shift, .command]),
        Entry(action: "Snooze Until Tomorrow", key: "s", modifiers: [.control, .command]),
        Entry(action: "Search", key: "f", modifiers: [.option, .command]),
        Entry(action: "Load Remote Content", key: "i", modifiers: [.shift, .command]),
        Entry(action: "Next Message", key: .downArrow, modifiers: []),
        Entry(action: "Previous Message", key: .upArrow, modifiers: []),
        // List only (spec section 6): the list opens its selected message; the back button closes it.
        Entry(action: "Open Message", key: .return, modifiers: [], inMenu: false, note: "List only"),
        Entry(action: "Back to List", key: .escape, modifiers: [], inMenu: false, note: "List only"),
        Entry(action: "Bold", key: "b", modifiers: .command),
        Entry(action: "Italic", key: "i", modifiers: .command),
        Entry(action: "Underline", key: "u", modifiers: .command),
        Entry(action: "Add Link", key: "k", modifiers: .command),
        Entry(action: "Bulleted List", key: "7", modifiers: [.shift, .command]),
        Entry(action: "Numbered List", key: "8", modifiers: [.shift, .command]),
    ]

    static func entry(_ action: String) -> Entry? {
        entries.first { $0.action == action }
    }

    static func shortcut(_ action: String) -> KeyboardShortcut? {
        entry(action)?.shortcut
    }

    /// The shortcut a menu item or button carries for `action`, if the map gives it one there.
    static func menuShortcut(_ action: String) -> KeyboardShortcut? {
        entry(action).flatMap { $0.inMenu ? $0.shortcut : nil }
    }
}

extension View {
    /// The shortcut the map gives `action` in menus and buttons, if any.
    func keyboardShortcut(for action: String) -> some View {
        keyboardShortcut(KeyboardMap.menuShortcut(action))
    }
}

/// Set by the main window, so the Message menu acts only while it is focused (final review I9):
/// in Compose or Settings its keys go to the text instead.
struct MailWindowFocusKey: FocusedValueKey {
    typealias Value = Bool
}

extension FocusedValues {
    var mailWindowFocused: Bool? {
        get { self[MailWindowFocusKey.self] }
        set { self[MailWindowFocusKey.self] = newValue }
    }
}

/// The Message menu: the reading pane's actions on the selection, with the map's shortcuts.
struct MessageCommands: Commands {
    let model: AppModel
    @Environment(\.openWindow) private var openWindow
    @FocusedValue(\.mailWindowFocused) private var mailWindowFocused

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("New Message") {
                if let draftID = MailActions(model: model).startNewMessage() {
                    openWindow(id: WindowID.compose, value: draftID)
                } else {
                    openWindow(id: WindowID.compose)
                }
            }
            .keyboardShortcut(for: "New Message")
        }
        CommandMenu("Message") {
            Group {
            Button("Reply") { compose(MailActions(model: model).startReply(all: false)) }.keyboardShortcut(for: "Reply")
            Button("Reply All") { compose(MailActions(model: model).startReply(all: true)) }.keyboardShortcut(for: "Reply All")
            Button("Forward") { compose(MailActions(model: model).startForward()) }.keyboardShortcut(for: "Forward")
            Divider()
            Button("Archive") { MailActions(model: model).archiveSelection() }.keyboardShortcut(for: "Archive")
            Button("Delete") { MailActions(model: model).deleteSelection() }.keyboardShortcut(for: "Delete")
            Button("Flag") { MailActions(model: model).toggleFlag() }.keyboardShortcut(for: "Flag")
            Button("Mark as Read or Unread") { MailActions(model: model).toggleRead() }.keyboardShortcut(for: "Mark as Read or Unread")
            Menu("Snooze") {
                ForEach(SnoozeTimes.options(now: Date(), calendar: model.calendar), id: \.title) { option in
                    Button(option.title) { MailActions(model: model).snoozeSelection(until: option.date) }
                        .keyboardShortcut(option.title == "Tomorrow" ? KeyboardMap.shortcut("Snooze Until Tomorrow") : nil)
                }
            }
            Button("Load Remote Content") {
                if let id = model.navigator.selectedMessageID { model.loadedRemoteContent.insert(id) }
            }
            .keyboardShortcut(for: "Load Remote Content")
            summaryItem
            Divider()
            Button("Search") { model.searchFocusRequests += 1 }.keyboardShortcut(for: "Search")
            }
            // Off unless a mailbox's messages are on screen: the Outbox and the other screens keep
            // the last selection out of sight.
            .disabled(mailWindowFocused != true || !model.navigator.showsMessages)
        }
    }

    /// "Summarise" or "Hide Summary" for the thread of the message the reading pane shows, with no
    /// shortcut (plan, call 10). Off while it shows none (List only's list), the thread is too
    /// short to summarise, or a summary is being made.
    @ViewBuilder private var summaryItem: some View {
        let id = model.summaries?.shownMessage
        let control = id.flatMap { model.summaries?.control(forThreadOf: $0) }
        Button(control?.menuTitle ?? SummaryCardModel(device: .mac).menuSummarise) {
            if let id, let control { model.summaries?.perform(control.action, threadOf: id) }
        }
        .disabled(control?.isEnabled != true)
    }

    private func compose(_ draftID: Draft.ID?) {
        if let draftID { openWindow(id: WindowID.compose, value: draftID) }
    }
}
