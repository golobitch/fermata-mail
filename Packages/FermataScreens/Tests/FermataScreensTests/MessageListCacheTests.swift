import FermataCore
import Foundation
import Testing
@testable import FermataScreens

/// Final review #1: list rows are rebuilt when the mailbox, filter or messages change,
/// never when the selection changes, and 100,000 rows build quickly.
struct MessageListCacheTests {
    @Test func rowsAreBuiltOncePerInputChange() throws {
        let model = try fixtureModel()
        let cache = MessageListCache()
        let first = cache.rows(.allInboxes, filter: .all, model: model)
        _ = cache.rows(.allInboxes, filter: .all, model: model)
        #expect(cache.buildCount == 1)

        model.navigator.selectedMessageID = FixtureIDs.lukaMessage
        let afterSelection = cache.rows(.allInboxes, filter: .all, model: model)
        #expect(cache.buildCount == 1)
        #expect(afterSelection.version == first.version)

        _ = cache.rows(.allInboxes, filter: .unread, model: model)
        #expect(cache.buildCount == 2)
        _ = cache.rows(.allInboxes, filter: .all, model: model)
        #expect(cache.buildCount == 2)

        model.messages[0].isRead.toggle()
        let rebuilt = cache.rows(.allInboxes, filter: .all, model: model)
        #expect(cache.buildCount == 3)
        #expect(rebuilt.version != first.version)
    }

    @Test func aHundredThousandRowsBuildInUnderASecond() throws {
        let model = try fixtureModel(syntheticMessageCount: 100_000)
        let clock = ContinuousClock()
        let elapsed = clock.measure {
            _ = MessageListModel.rows(.allInboxes, filter: .all, model: model)
        }
        #expect(elapsed < .seconds(1), "\(elapsed)")
    }
}
