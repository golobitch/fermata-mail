import Foundation
import Testing
@testable import SpikeShared

/// After the owner's second live run (2026-12-01): IDLE showed nothing, and stopping it early
/// would have lost the whole report.
struct ReportTests {
    @Test func reportIsSavedAfterEveryLine() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "spike-report-\(UUID())")
        defer { try? FileManager.default.removeItem(at: directory) }
        let report = Report(candidate: "T", directory: directory)
        await report.add("Connected.")
        let text = try String(contentsOf: directory.appending(path: "T.md"), encoding: .utf8)
        #expect(text.contains("- Connected."))
    }

    @Test func idleEventsAreDescribedForThePerson() {
        #expect(Marks.describe(.exists(4243)) == "new message arrived (mailbox now holds 4243)")
        #expect(Marks.describe(.expunge(7)) == "message 7 removed")
    }
}
