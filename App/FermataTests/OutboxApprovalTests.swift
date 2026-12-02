import FermataCore
import Testing
@testable import Fermata
@testable import FermataScreens

/// Task 2.1 (backlog): "awaiting approval" is one rule, `OutboxAction.isAwaitingApproval`.
struct OutboxApprovalTests {
    @Test func awaitingApprovalIsOneRule() throws {
        let model = try fixtureModel()
        let awaiting = model.outbox.filter(\.isAwaitingApproval).count
        #expect(awaiting > 0)
        #expect(SidebarCounts(model: model).needsApproval == awaiting)
        #expect(ApprovalsModel(model: model).pendingCount == awaiting)
    }
}
