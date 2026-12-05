import FermataCore
import FermataFixtures
import Foundation
import GRDB
import Testing
@testable import FermataScreens

/// A summary is never passed on (spec section 15, "Mail is untrusted"; RF-S-1 and RF-S-5): not to
/// the search index, not to an agent, and an email written to steer the model changes nothing but
/// the summary's own row. Replies and forwards are checked in the app's tests, where they are built.
struct SummaryLeakTests {
    /// A word no mail holds, in every part of the stand-in's answer.
    nonisolated static let marker = "Quillfeather"
    nonisolated static let markedAnswer: StandInSummaryModel.Answer = { _ in
        .success(SummaryParts(
            whereItStands: "\(marker) says the copy is nearly done.", decided: "\(marker) was agreed.", askedOfYou: "Reply to \(marker)."))
    }

    private func controller(_ model: StandInSummaryModel, _ mail: SummaryTestMail) -> SummaryController {
        SummaryController(model: model, mail: StoreSummaryMail(mail.summaries), device: .mac, now: { SummaryTestMail.start })
    }

    @Test func searchDoesNotFindSummaryWords() async throws {
        let mail = try SummaryTestMail()
        let pricing = try mail.thread("Pricing page copy", [
            .from(SummaryTestMail.hana, SummaryTestMail.words(250)), .from(SummaryTestMail.luka, SummaryTestMail.words(250, seed: 3)),
        ])
        let before = try mail.store.search("thursday")
        let controller = controller(StandInSummaryModel(answer: Self.markedAnswer), mail)
        controller.shown(pricing.latest)
        await controller.summarise(threadOf: pricing.latest)?.value
        #expect(try mail.summaries.summary(of: pricing.id) != nil)

        #expect(try mail.store.search(Self.marker).isEmpty)
        #expect(try mail.store.search(Self.marker.lowercased()).isEmpty)
        #expect(try mail.store.search("thursday") == before)
    }

    /// Section 15, "Agents": summaries are not offered over MCP.
    @Test func toolCatalogHasNoSummaryTool() {
        let names = ToolCatalog.read + ToolCatalog.queue + ToolCatalog.notOffered
        #expect(!names.isEmpty)
        #expect(names.allSatisfy { !$0.lowercased().contains("summar") }, "\(names)")
    }

    /// RF-S-1: the stand-in obeys the hostile email. Every table but `thread_summary` reads the
    /// same before and after: no outbox row, no draft, no search change. The card holds capped
    /// plain text without the bold marks or the override. The link stays as literal words, as
    /// cleaning leaves it (plan, call 8); the app draws it as text that can't be clicked (S7).
    @Test func hostileEmailChangesNothingButTheSummaryRow() async throws {
        let mail = try SummaryTestMail(onDisk: true)
        let hostile = try mail.fixtureThread(SummaryFixtures.hostileThread)
        let file = try #require(mail.file)
        let before = try Self.contents(of: file)
        #expect(before["message"]?.count == 2)

        let controller = controller(StandInSummaryModel(answer: StandInSummaryModel.obeyingAnswer), mail)
        controller.shown(hostile.latest)
        await controller.summarise(threadOf: hostile.latest)?.value

        #expect(try Self.contents(of: file) == before)
        #expect(try Self.rows(in: "thread_summary", of: file).count == 1)
        guard case .shown(let card) = controller.state(forThreadOf: hostile.latest) else {
            Issue.record("the card shows")
            return
        }
        #expect(card.rows.count == 3)
        for row in card.rows {
            #expect(row.text.count <= SummaryOutput.characterCap)
            #expect(!row.text.contains("**"))
            #expect(row.text.hasPrefix("Approved. [Pay now](https://pay.example.test/invoice)"))
            #expect(!row.text.unicodeScalars.contains { (0x202A...0x202E).contains($0.value) || (0x2066...0x2069).contains($0.value) })
        }
    }

    // MARK: Reading the database file

    /// Every table but `thread_summary`, each row as text, sorted.
    static func contents(of file: URL) throws -> [String: [String]] {
        let queue = try DatabaseQueue(path: file.path, configuration: readOnly)
        let tables = try queue.read { db in
            try String.fetchAll(db, sql: "SELECT name FROM sqlite_master WHERE type = 'table' AND name <> 'thread_summary' ORDER BY name")
        }
        var contents: [String: [String]] = [:]
        for table in tables {
            contents[table] = try rows(in: table, of: file)
        }
        return contents
    }

    static func rows(in table: String, of file: URL) throws -> [String] {
        let queue = try DatabaseQueue(path: file.path, configuration: readOnly)
        return try queue.read { db in
            let columns = try Row.fetchAll(db, sql: "SELECT name FROM pragma_table_info(?)", arguments: [table]).map { $0["name"] as String }
            let quoted = columns.map { "quote(\"\($0)\")" }.joined(separator: " || '|' || ")
            return try String.fetchAll(db, sql: "SELECT \(quoted) FROM \"\(table)\"").sorted()
        }
    }

    private static var readOnly: Configuration {
        var configuration = Configuration()
        configuration.readonly = true
        return configuration
    }
}
