import FermataCore
import Testing
@testable import FermataScreens

struct SidebarCountsTests {
    @Test func countsComeFromTheFixtureModels() throws {
        let counts = SidebarCounts(model: try fixtureModel())
        #expect(counts.allInboxesUnread == 12)
        #expect(counts.today == 4)
        #expect(counts.flagged == 3)
        #expect(counts.drafts == 2)
        #expect(counts.unreadByAccount[FixtureIDs.work] == 7)
        #expect(counts.unreadByAccount[FixtureIDs.personal] == 4)
        #expect(counts.unreadByAccount[FixtureIDs.sideProject] == 1)
        #expect(counts.subscriptions == 10)
        #expect(counts.needsApproval == 3)
        #expect(counts.syncFooter == "3 accounts synced 2 min ago")
    }
}
