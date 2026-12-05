import FermataCore
import Foundation
import Testing
@testable import FermataScreens

/// One row of the link table in the plan (task 0.3): every link in the mock's prototype.
nonisolated struct LinkCase: Sendable, CustomTestStringConvertible {
    let row: Int
    var start: Screen = .approvals
    var startPane: SettingsPane = .accounts
    let link: ShellLink
    let screen: Screen
    var pane: SettingsPane? = nil
    var selectedMessageID: UUID? = nil
    /// List only shows the message in place of the list (spec section 6).
    var opensMessage = false
    var effect: WindowEffect? = nil
    var testDescription: String { "row \(row)" }
}

nonisolated let linkTable: [LinkCase] = [
    LinkCase(row: 1, link: .mode(.calendar), screen: .calendar),
    LinkCase(row: 2, start: .calendar, link: .mode(.mail), screen: .mail(.flagged)),
    LinkCase(row: 3, link: .newMessage, screen: .approvals, effect: .openCompose),
    LinkCase(row: 4, start: .subscriptions, link: .needsApproval, screen: .approvals),
    LinkCase(row: 5, link: .subscriptions, screen: .subscriptions),
    LinkCase(row: 6, startPane: .agents, link: .addAccount, screen: .approvals, pane: .accounts, effect: .openSettings),
    LinkCase(row: 7, link: .openCalendar, screen: .calendar),
    LinkCase(row: 8, start: .calendar, startPane: .agents, link: .addCalendarAccount, screen: .calendar, pane: .accounts, effect: .openSettings),
    LinkCase(row: 9, start: .calendar, link: .openThread(FixtureIDs.anaMessage), screen: .mail(.allInboxes), selectedMessageID: FixtureIDs.anaMessage, opensMessage: true),
    LinkCase(row: 10, link: .closeCompose, screen: .approvals, effect: .closeCompose),
    LinkCase(row: 11, link: .closeCompose, screen: .approvals, effect: .closeCompose),
    LinkCase(row: 12, link: .settingsPane(.agents), screen: .approvals, pane: .agents),
    LinkCase(row: 13, link: .backToMail, screen: .mail(.flagged), effect: .closeSettingsAndShowMain),
    LinkCase(row: 14, startPane: .agents, link: .settingsPane(.accounts), screen: .approvals, pane: .accounts),
    LinkCase(row: 15, start: .calendar, link: .backToApprovals, screen: .approvals, effect: .closeSettingsAndShowMain),
    LinkCase(row: 16, start: .subscriptions, link: .mailbox(.allInboxes), screen: .mail(.allInboxes)),
    LinkCase(row: 17, link: .agentSettings, screen: .approvals, pane: .agents, effect: .openSettings),
    LinkCase(row: 18, link: .settingsPane(.appearance), screen: .approvals, pane: .appearance),
    LinkCase(row: 19, link: .settingsPane(.compose), screen: .approvals, pane: .compose),
]

struct NavigatorTests {
    /// The last mailbox shown is Flagged, then the case's start screen and pane.
    private func navigator(for testCase: LinkCase) -> Navigator {
        let navigator = Navigator()
        navigator.screen = .mail(.flagged)
        navigator.screen = testCase.start
        navigator.settingsPane = testCase.startPane
        return navigator
    }

    @Test(arguments: linkTable)
    func followingALinkLandsWhereTheMockGoes(_ testCase: LinkCase) {
        let navigator = navigator(for: testCase)
        let effect = navigator.follow(testCase.link)
        #expect(effect == testCase.effect)
        #expect(navigator.screen == testCase.screen)
        #expect(navigator.settingsPane == (testCase.pane ?? testCase.startPane))
        #expect(navigator.selectedMessageID == testCase.selectedMessageID)
        #expect(navigator.isMessageOpen == testCase.opensMessage)
    }

    @Test func launchScreensOpenWhereNamed() {
        let screens: [(String, Screen)] = [
            ("mail", .mail(.allInboxes)), ("calendar", .calendar),
            ("subscriptions", .subscriptions), ("approvals", .approvals),
            // MainSending.dc.html: All Inboxes, with the send banner (AppModel adds the sends).
            ("sending", .mail(.allInboxes)),
            // Outbox.dc.html: AppModel adds the mock's two sends and selects the first.
            ("outbox", .mail(.outbox)),
        ]
        for (name, screen) in screens {
            let navigator = Navigator()
            navigator.screen = .calendar
            #expect(navigator.applyLaunch(screen: name) == nil, "\(name)")
            #expect(navigator.screen == screen, "\(name)")
        }

        let compose = Navigator()
        #expect(compose.applyLaunch(screen: "compose") == .openCompose)

        let accounts = Navigator()
        accounts.settingsPane = .agents
        #expect(accounts.applyLaunch(screen: "accounts") == .openSettings)
        #expect(accounts.settingsPane == .accounts)

        let agents = Navigator()
        #expect(agents.applyLaunch(screen: "agents") == .openSettings)
        #expect(agents.settingsPane == .agents)
    }

    @Test func unknownLaunchScreenChangesNothing() {
        let navigator = Navigator()
        navigator.screen = .calendar
        #expect(navigator.applyLaunch(screen: "inbox") == nil)
        #expect(navigator.screen == .calendar)
        #expect(navigator.settingsPane == .accounts)
    }
}

/// List only (spec section 6): an opened message takes the list's place until Back or Esc.
struct OpenMessageTests {
    @Test func openingSelectsAndClosingKeepsTheSelection() {
        let navigator = Navigator()
        navigator.openMessage(FixtureIDs.lukaMessage)
        #expect(navigator.isMessageOpen)
        #expect(navigator.selectedMessageID == FixtureIDs.lukaMessage)

        navigator.closeMessage()
        #expect(!navigator.isMessageOpen)
        #expect(navigator.selectedMessageID == FixtureIDs.lukaMessage)
    }

    /// A mailbox in the sidebar shows its list, even the mailbox already on screen.
    @Test func choosingAMailboxShowsTheList() {
        for target: MailboxSelection in [.allInboxes, .flagged] {
            let navigator = Navigator()
            navigator.openMessage(FixtureIDs.anaMessage)
            _ = navigator.follow(.mailbox(target))
            #expect(!navigator.isMessageOpen, "\(target)")
        }
    }

    @Test func leavingMailClosesTheMessage() {
        let navigator = Navigator()
        navigator.openMessage(FixtureIDs.anaMessage)
        _ = navigator.follow(.mode(.calendar))
        _ = navigator.follow(.mode(.mail))
        #expect(!navigator.isMessageOpen)
        #expect(navigator.selectedMessageID == FixtureIDs.anaMessage)
    }

    /// Settings over Mail and back again leaves the open message where it was.
    @Test func backToMailFromSettingsKeepsItOpen() {
        let navigator = Navigator()
        navigator.openMessage(FixtureIDs.anaMessage)
        _ = navigator.follow(.settingsPane(.appearance))
        _ = navigator.follow(.backToMail)
        #expect(navigator.isMessageOpen)
    }

    @Test func appearanceLaunchOpensItsPane() {
        let navigator = Navigator()
        #expect(navigator.applyLaunch(screen: "appearance") == .openSettings)
        #expect(navigator.settingsPane == .appearance)
    }

    /// SendQuit.dc.html: All Inboxes with the mock's send waiting (AppModel adds it), then Quit,
    /// which asks.
    @Test func sendQuitLaunchQuits() {
        let navigator = Navigator()
        navigator.screen = .calendar
        #expect(navigator.applyLaunch(screen: "send-quit") == .quit)
        #expect(navigator.screen == .mail(.allInboxes))
    }

    @Test func composeSettingsLaunchOpensItsPane() {
        let navigator = Navigator()
        #expect(navigator.applyLaunch(screen: "compose-settings") == .openSettings)
        #expect(navigator.settingsPane == .compose)
    }

    /// Settings › Summaries, a pane of its own before Accounts (spec section 15), for its snapshot.
    @Test func summariesSettingsLaunchOpensItsPane() {
        let navigator = Navigator()
        #expect(navigator.applyLaunch(screen: "summaries-settings") == .openSettings)
        #expect(navigator.settingsPane == .summaries)
    }
}

/// The Message menu acts on the selection, so it is on only while a mailbox's messages are on
/// screen. The Outbox, Calendar, Subscriptions and Needs approval keep the last selection out of
/// sight, and Archive or Reply there would act on a message the user can't see.
struct MessageMenuTests {
    @Test func onlyWhileAMailboxShowsItsMessages() {
        let navigator = Navigator()
        navigator.selectedMessageID = FixtureIDs.anaMessage
        #expect(navigator.showsMessages, "All Inboxes with a selection")

        _ = navigator.follow(.mailbox(.outbox))
        #expect(!navigator.showsMessages, "the Outbox")
        #expect(navigator.selectedMessageID == FixtureIDs.anaMessage, "the selection is kept for the way back")

        for link: ShellLink in [.mode(.calendar), .subscriptions, .needsApproval] {
            _ = navigator.follow(link)
            #expect(!navigator.showsMessages, "\(link)")
        }

        _ = navigator.follow(.mailbox(.drafts))
        #expect(navigator.showsMessages, "Drafts")

        navigator.openMessage(FixtureIDs.lukaMessage)
        #expect(navigator.showsMessages, "List only, with the message open in place of the list")
    }
}
