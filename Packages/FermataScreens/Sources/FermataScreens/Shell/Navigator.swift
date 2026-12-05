import FermataCore
import Foundation
import Observation

public nonisolated enum AppMode: Hashable, Sendable { case mail, calendar }

public nonisolated enum MailboxSelection: Hashable, Sendable {
    case allInboxes, today, flagged, snoozed, drafts, sent
    /// Every send waiting out its delay, being tried again or failed (spec section 14).
    case outbox
    case account(Account.ID)
    /// A folder row under an account (spec section 6).
    case folder(Mailbox.ID)
}

/// What the main window shows.
public nonisolated enum Screen: Hashable, Sendable {
    case mail(MailboxSelection), calendar, subscriptions, approvals

    public var mode: AppMode { self == .calendar ? .calendar : .mail }
}

/// The Settings scene's panes, in the sidebar's order. Summaries comes before Accounts (spec section 15).
public nonisolated enum SettingsPane: Hashable, Sendable { case appearance, compose, summaries, accounts, agents, shortcuts }

/// Every link in the mock's prototype (plan, task 0.3, link table).
public nonisolated enum ShellLink: Hashable, Sendable {
    case mode(AppMode), mailbox(MailboxSelection), newMessage, needsApproval, subscriptions
    case addAccount, openCalendar, addCalendarAccount, openThread(Message.ID)
    case settingsPane(SettingsPane), agentSettings, backToMail, backToApprovals, closeCompose
}

/// A link's effect on windows, performed by the view layer (WindowEffectPerformer). `quit` quits
/// Fermata, which asks first while a message waits (the `send-quit` launch).
public nonisolated enum WindowEffect: Equatable, Sendable { case openCompose, openSettings, closeSettingsAndShowMain, closeCompose, quit }

@Observable public final class Navigator {
    public var screen: Screen = .mail(.allInboxes) {
        didSet {
            if case .mail(let selection) = screen { lastMailbox = selection }
            if screen != oldValue { isMessageOpen = false }
        }
    }
    public var settingsPane: SettingsPane = .accounts
    /// The selected messages, in list order. Split selects one at a time; List only may select
    /// several, and its header's actions act on all of them (spec section 6).
    public var selectedMessageIDs: [Message.ID] = []
    /// The selected message when exactly one is: the one the reading pane shows and Reply answers.
    /// Setting it selects that message alone.
    public var selectedMessageID: Message.ID? {
        get { selectedMessageIDs.count == 1 ? selectedMessageIDs[0] : nil }
        set { selectedMessageIDs = newValue.map { [$0] } ?? [] }
    }
    /// List only (spec section 6): the selected message is shown in place of the list. Split
    /// always shows the selection in its reading pane and ignores this.
    public private(set) var isMessageOpen = false
    public var selectedEventID: Event.ID?
    /// The send the Outbox shows in its pane. It is kept when the send goes, so the pane then
    /// shows none rather than the next send.
    public var selectedSendID: OutboxAction.ID?
    /// While the Outbox is open the banner hides: the same controls are on screen (spec section 14).
    public var isOutboxOpen: Bool { screen == .mail(.outbox) }
    /// Whether a mailbox's messages are on screen, which the Message menu needs: it acts on the
    /// selection. The Outbox, Calendar, Subscriptions and Needs approval keep the last selection
    /// but don't show it.
    public var showsMessages: Bool {
        if case .mail(let selection) = screen { return selection != .outbox }
        return false
    }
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
            closeMessage()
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
            openMessage(messageID)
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

    /// Double-click or Return on a row in List only: that message alone becomes the selection.
    public func openMessage(_ id: Message.ID) {
        selectedMessageID = id
        isMessageOpen = true
    }

    /// The back button or Esc: the list again, with its selection kept.
    public func closeMessage() {
        isMessageOpen = false
    }

    /// Split selects one message: a selection of several keeps its first.
    func keepOneSelected() {
        if selectedMessageIDs.count > 1 { selectedMessageIDs = [selectedMessageIDs[0]] }
    }

    /// Applies `-screen <name>` from the command line.
    public func applyLaunch(screen name: String) -> WindowEffect? {
        switch name {
        case "mail": screen = .mail(.allInboxes)
        // MainSending.dc.html: Mail just after Send. AppModel.applyLaunch adds the mock's sends.
        case "sending": screen = .mail(.allInboxes)
        // Outbox.dc.html: AppModel.applyLaunch adds the mock's two sends and selects the first.
        case "outbox": screen = .mail(.outbox)
        // SendQuit.dc.html: AppModel.applyLaunch adds the mock's send that counts down, and the
        // app quits, which asks the question.
        case "send-quit":
            screen = .mail(.allInboxes)
            return .quit
        case "calendar": screen = .calendar
        case "subscriptions": screen = .subscriptions
        case "approvals": screen = .approvals
        case "compose": return .openCompose
        case "appearance":
            settingsPane = .appearance
            return .openSettings
        case "compose-settings":
            settingsPane = .compose
            return .openSettings
        case "summaries-settings":
            settingsPane = .summaries
            return .openSettings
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
