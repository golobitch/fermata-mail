import FermataCore
import Foundation
import Observation

public nonisolated enum AppMode: Hashable, Sendable { case mail, calendar }

public nonisolated enum MailboxSelection: Hashable, Sendable {
    case allInboxes, today, flagged, snoozed, drafts, sent
    case account(Account.ID)
    /// A folder row under an account (spec section 6).
    case folder(Mailbox.ID)
}

/// What the main window shows.
public nonisolated enum Screen: Hashable, Sendable {
    case mail(MailboxSelection), calendar, subscriptions, approvals

    public var mode: AppMode { self == .calendar ? .calendar : .mail }
}

public nonisolated enum SettingsPane: Hashable, Sendable { case accounts, agents, shortcuts }

/// Every link in the mock's prototype (plan, task 0.3, link table).
public nonisolated enum ShellLink: Hashable, Sendable {
    case mode(AppMode), mailbox(MailboxSelection), newMessage, needsApproval, subscriptions
    case addAccount, openCalendar, addCalendarAccount, openThread(Message.ID)
    case settingsPane(SettingsPane), agentSettings, backToMail, backToApprovals, closeCompose
}

/// A link's effect on windows, performed by the view layer (WindowEffectPerformer).
public nonisolated enum WindowEffect: Equatable, Sendable { case openCompose, openSettings, closeSettingsAndShowMain, closeCompose }

@Observable public final class Navigator {
    public var screen: Screen = .mail(.allInboxes) {
        didSet { if case .mail(let selection) = screen { lastMailbox = selection } }
    }
    public var settingsPane: SettingsPane = .accounts
    public var selectedMessageID: Message.ID?
    public var selectedEventID: Event.ID?
    /// The mailbox to return to when the user comes back to Mail.
    private(set) var lastMailbox: MailboxSelection = .allInboxes

    public func follow(_ link: ShellLink) -> WindowEffect? {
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
    public func applyLaunch(screen name: String) -> WindowEffect? {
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
