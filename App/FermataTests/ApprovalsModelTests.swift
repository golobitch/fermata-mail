import FermataCore
import Testing
@testable import Fermata
@testable import FermataScreens

struct ApprovalsModelTests {
    private func item(_ kind: String, _ approvals: ApprovalsModel) throws -> ApprovalItem {
        try #require(approvals.items.first { $0.kindLabel == kind })
    }

    @Test func queueInTheMocksOrder() throws {
        let approvals = ApprovalsModel(model: try fixtureModel())
        #expect(approvals.items.map(\.kindLabel) == ["Draft reply", "New event", "Archive 14 messages"])
        let draft = try item("Draft reply", approvals)
        #expect(draft.timeLabel == "3 min ago")
        #expect(draft.title == "Re: Contract draft v3")
        #expect(draft.agentName == "Desktop assistant")
        #expect(draft.accountLabel == "Work")
        let event = try item("New event", approvals)
        #expect(event.timeLabel == "9 min ago")
        #expect(event.title == "Saturday hike with Marko")
        #expect(event.detail == "Sat 5 Dec, 08:00 – 12:00, on your Home calendar.")
        let archive = try item("Archive 14 messages", approvals)
        #expect(archive.timeLabel == "Yesterday")
        #expect(archive.title == "Newsletters older than 30 days")
        #expect(archive.agentName == "Terminal agent")
        #expect(approvals.selectedID == draft.id)
        #expect(approvals.pendingCount == 3)
    }

    @Test func theDraftsReview() throws {
        let approvals = ApprovalsModel(model: try fixtureModel())
        let review = approvals.review(for: try item("Draft reply", approvals).id)
        #expect(review.statusLabel == "Waiting for you")
        #expect(review.createdLine == "Draft reply · created by Desktop assistant at 09:47")
        #expect(review.request == "Reply to Hana about the contract and point out what is still wrong.")
        guard case .draft(let from, let to, let subject, let paragraphs) = review.content else {
            Issue.record("expected a draft, got \(review.content)")
            return
        }
        #expect(from == "Work — Google Workspace")
        #expect(to == "Hana Kos")
        #expect(subject == "Re: Contract draft v3")
        #expect(paragraphs.first == "Hi Hana,")
        #expect(review.approveLabel == "Approve and send")
        #expect(review.approvedBanner == nil)
        #expect(review.trail.map(\.tool) == ["search_mail", "read_thread", "read_attachment", "create_draft"])
        #expect(review.trail.map(\.isQueueCall) == [false, false, false, true])
        #expect(review.rights.map(\.allowed) == [true, true, false])
        #expect(review.rights.first?.label == "Search and read Work mail")
    }

    /// RF0-4: approval state belongs to each item, not to the screen.
    @Test func approvalIsPerItem() throws {
        let model = try fixtureModel()
        let approvals = ApprovalsModel(model: model)
        let draft = try item("Draft reply", approvals).id
        let event = try item("New event", approvals).id
        let archive = try item("Archive 14 messages", approvals).id

        approvals.approve(draft)
        #expect(approvals.pendingCount == 2)
        #expect(SidebarCounts(model: model).needsApproval == 2)
        #expect(approvals.review(for: draft).statusLabel == "Approved")
        #expect(approvals.review(for: draft).approvedBanner == "Approved by you. Sending from Work in 10 seconds.")
        #expect(approvals.review(for: event).statusLabel == "Waiting for you")
        #expect(approvals.review(for: archive).statusLabel == "Waiting for you")
        #expect(model.outbox.first { $0.id == event }?.approvedAt == nil)

        approvals.undo(draft)
        #expect(approvals.pendingCount == 3)
        #expect(approvals.review(for: draft).statusLabel == "Waiting for you")

        approvals.approve(event)
        approvals.approve(draft)
        approvals.undo(event)
        #expect(approvals.review(for: draft).statusLabel == "Approved")
        #expect(approvals.review(for: event).statusLabel == "Waiting for you")
        #expect(approvals.pendingCount == 2)
    }
}
