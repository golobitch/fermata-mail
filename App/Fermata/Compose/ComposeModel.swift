import FermataCore
import Foundation
import Observation

/// "Work — Google Workspace", for the From picker.
struct AccountOption: Identifiable, Hashable {
    let id: Account.ID
    let label: String
    let colorHex: String
}

/// One Compose window's draft (Compose.dc.html). Phase 0 opens the fixture draft; task 2.5
/// makes drafts real.
@Observable final class ComposeModel {
    var fromAccountID: Account.ID
    let fromOptions: [AccountOption]
    var to: [EmailAddress]
    var subject: String
    let paragraphsBefore: [String]
    let paragraphsAfter: [String]
    let freeTimes: FreeTimesModel

    private let accountNames: [Account.ID: String]

    init(draftID: Message.ID, model: AppModel) {
        let draft = model.messages.first { $0.id == draftID }
        fromAccountID = draft?.accountID ?? model.accounts.first?.id ?? UUID()
        fromOptions = model.accounts.map {
            AccountOption(id: $0.id, label: "\($0.displayName) — \($0.serviceName)", colorHex: $0.colorHex)
        }
        accountNames = Dictionary(uniqueKeysWithValues: model.accounts.map { ($0.id, $0.displayName) })
        to = draft?.to ?? []
        subject = draft?.subject ?? ""

        let text = model.bodies.first { $0.messageID == draftID }?.plainText ?? ""
        let paragraphs = ReadingPaneModel.paragraphs(of: text)
        let split = min(model.screens.composeFreeTimesAfterParagraph, paragraphs.count)
        paragraphsBefore = Array(paragraphs.prefix(split))
        paragraphsAfter = Array(paragraphs.dropFirst(split))

        let checked = model.calendars.filter { $0.isVisible && !$0.isReadOnly }.count
        freeTimes = FreeTimesModel(
            slots: model.screens.offeredSlots, preselected: model.screens.offeredSlotsPreselected,
            checkedCalendarCount: checked, calendar: model.calendar)
    }

    /// "Draft saved to Work · undo send 10 s", with the window from `Policy`.
    var footerNote: String {
        "Draft saved to \(accountNames[fromAccountID] ?? "") · undo send \(Policy.undoSendWindow.components.seconds) s"
    }
}
