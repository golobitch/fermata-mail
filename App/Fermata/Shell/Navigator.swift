import FermataCore
import Foundation
import Observation

nonisolated enum AppMode: Hashable, Sendable { case mail, calendar }

nonisolated enum MailboxSelection: Hashable, Sendable {
    case allInboxes, today, flagged, snoozed, drafts, sent
    case account(Account.ID)
    /// A folder row under an account (spec section 6).
    case folder(Mailbox.ID)
}

/// What the main window shows.
nonisolated enum Screen: Hashable, Sendable {
    case mail(MailboxSelection), calendar, subscriptions, approvals

    var mode: AppMode { self == .calendar ? .calendar : .mail }
}

nonisolated enum SettingsPane: Hashable, Sendable { case accounts, agents, shortcuts }

/// Every link in the mock's prototype (plan, task 0.3, link table).
nonisolated enum ShellLink: Hashable, Sendable {
    case mode(AppMode), mailbox(MailboxSelection), newMessage, needsApproval, subscriptions
    case addAccount, openCalendar, addCalendarAccount, openThread(Message.ID)
    case settingsPane(SettingsPane), agentSettings, backToMail, backToApprovals, closeCompose
}

/// A link's effect on windows, performed by the view layer (WindowEffectPerformer).
nonisolated enum WindowEffect: Equatable, Sendable { case openCompose, openSettings, closeSettingsAndShowMain, closeCompose }

@Observable final class Navigator {
    var screen: Screen = .mail(.allInboxes) {
        didSet { if case .mail(let selection) = screen { lastMailbox = selection } }
    }
    var settingsPane: SettingsPane = .accounts
    var selectedMessageID: Message.ID?
    var selectedEventID: Event.ID?
    /// The mailbox to return to when the user comes back to Mail.
    private(set) var lastMailbox: MailboxSelection = .allInboxes

    func follow(_ link: ShellLink) -> WindowEffect? {
        switch link {
        case .mode(.calendar), .openCalendar:
            screen = .calendar
        case .mode(.mail):
            screen = .mail(lastMailbox)
        case .mailbox(let selection):
            screen = .mail(selection)
        case .newMessage:
            return .openCompose
        case .needsApproval:
            screen = .approvals
        case .subscriptions:
            screen = .subscriptions
        case .addAccount, .addCalendarAccount:
            settingsPane = .accounts
            return .openSettings
        case .openThread(let messageID):
            screen = .mail(.allInboxes)
            selectedMessageID = messageID
        case .settingsPane(let pane):
            settingsPane = pane
        case .agentSettings:
            settingsPane = .agents
            return .openSettings
        case .backToMail:
            screen = .mail(lastMailbox)
            return .closeSettingsAndShowMain
        case .backToApprovals:
            screen = .approvals
            return .closeSettingsAndShowMain
        case .closeCompose:
            return .closeCompose
        }
        return nil
    }

    /// Applies `-screen <name>` from the command line.
    func applyLaunch(screen name: String) -> WindowEffect? {
        switch name {
        case "mail": screen = .mail(.allInboxes)
        case "calendar": screen = .calendar
        case "subscriptions": screen = .subscriptions
        case "approvals": screen = .approvals
        case "compose": return .openCompose
        case "accounts":
            settingsPane = .accounts
            return .openSettings
        case "agents":
            settingsPane = .agents
            return .openSettings
        default: break
        }
        return nil
    }
}
