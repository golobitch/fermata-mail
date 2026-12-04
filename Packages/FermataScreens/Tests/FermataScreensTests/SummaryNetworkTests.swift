import FermataCore
import FermataFixtures
import Foundation
import Synchronization
import Testing
@testable import FermataScreens

/// RF-S-7: making a summary needs no network (spec section 15, "Where the model runs"). Every
/// URL request this test process makes while the summary runs is recorded, and there must be
/// none. Its limit: it sees Fermata's own code, not inside the system's framework; the static
/// check in `scripts/check.sh` and the owner's check with Wi-Fi off cover that.
@Suite(.serialized) struct SummaryNetworkTests {
    @Test func summaryMakesNoNetworkRequest() async throws {
        URLProtocol.registerClass(RecordedRequests.self)
        defer { URLProtocol.unregisterClass(RecordedRequests.self) }

        // The recorder sees a request made in this process; it answers without the network.
        RecordedRequests.clear()
        _ = try? await URLSession.shared.data(from: try #require(URL(string: "https://recorder.example.test/check")))
        #expect(RecordedRequests.urls.contains { $0.host() == "recorder.example.test" })

        RecordedRequests.clear()
        let mail = try SummaryTestMail()
        let pricing = try mail.thread("Pricing page copy", [
            .from(SummaryTestMail.hana, SummaryTestMail.words(250)), .from(SummaryTestMail.luka, SummaryTestMail.words(250, seed: 3)),
            .from(SummaryTestMail.hana, nil),
        ])
        let controller = SummaryController(
            model: StandInSummaryModel(), mail: StoreSummaryMail(mail.summaries, bodyWait: .milliseconds(50)), device: .mac,
            now: { SummaryTestMail.start })
        controller.shown(pricing.latest)
        await controller.summarise(threadOf: pricing.latest)?.value
        controller.hide(threadOf: pricing.latest)
        controller.summarise(threadOf: pricing.latest)

        guard case .shown = controller.state(forThreadOf: pricing.latest) else {
            Issue.record("the summary was made")
            return
        }
        #expect(RecordedRequests.urls.isEmpty, "\(RecordedRequests.urls)")
    }
}

/// Records every request URLSession hands it, and fails each without touching the network.
nonisolated final class RecordedRequests: URLProtocol, @unchecked Sendable {
    private static let seen = Mutex<[URL]>([])

    static var urls: [URL] { seen.withLock { $0 } }
    static func clear() { seen.withLock { $0.removeAll() } }

    override class func canInit(with request: URLRequest) -> Bool {
        if let url = request.url { seen.withLock { $0.append(url) } }
        return true
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet))
    }

    override func stopLoading() {}
}
