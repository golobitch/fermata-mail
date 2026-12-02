import AppKit
import SwiftUI
import Testing
@testable import Fermata

/// Task 2.6: one keyboard map, Apple Mail's shortcuts as the base (answer 4), listed in Settings.
struct KeyboardMapTests {
    @Test func noTwoActionsShareAShortcut() {
        var seen: [String: String] = [:]
        for entry in KeyboardMap.entries {
            #expect(seen[entry.display] == nil, "\(entry.action) and \(seen[entry.display] ?? "") share \(entry.display)")
            seen[entry.display] = entry.action
        }
    }

    @Test func everyToolbarActionHasAShortcut() {
        let mapped = Set(KeyboardMap.entries.map(\.action))
        for action in ["Archive", "Delete", "Snooze Until Tomorrow", "Flag", "Reply", "Reply All", "Forward",
                       "Mark as Read or Unread", "New Message", "Send", "Search", "Undo Send"] {
            #expect(mapped.contains(action), "\(action)")
        }
    }

    @Test func displayUsesMacSymbols() {
        #expect(KeyboardMap.entry("Archive")?.display == "⌃⌘A")
        #expect(KeyboardMap.entry("Delete")?.display == "⌫")
        #expect(KeyboardMap.entry("Search")?.display == "⌥⌘F")
        #expect(KeyboardMap.entry("Reply All")?.display == "⇧⌘R")
        #expect(KeyboardMap.entry("Next Message")?.display == "↓")
    }

    /// Final review I9: ⌘⌫ deletes to the start of a line in any text field, so Delete is no
    /// menu shortcut; the message list takes ⌫ itself.
    @Test func deleteIsTheListsKeyNotTheMenus() {
        #expect(KeyboardMap.entry("Delete")?.inMenu == false)
        #expect(KeyboardMap.menuShortcut("Delete") == nil)
        #expect(KeyboardMap.menuShortcut("Archive") != nil)
    }

    @MainActor @Test func deleteKeyInTheListTrashes() throws {
        let table = MessageTableView()
        var deleted = 0
        table.onDelete = { deleted += 1 }
        for code: UInt16 in [51, 117] {
            let event = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0,
                                                       context: nil, characters: "\u{7F}", charactersIgnoringModifiers: "\u{7F}",
                                                       isARepeat: false, keyCode: code))
            table.keyDown(with: event)
        }
        #expect(deleted == 2)
    }

    @Test func shortcutsPaneListsTheWholeMap() {
        #expect(ShortcutsSettings.rows.map(\.action) == KeyboardMap.entries.map(\.action))
    }
}
