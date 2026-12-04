#if DEBUG
import AppKit
import FermataCore
import FermataFixtures
import FermataScreens
import Synchronization

/// `-summarise …` (Debug builds only; spec section 15, "First thing to prove"; plan, call 13):
/// lists threads to choose from, or summarises one with this Mac's on-device model and prints the
/// requests, how long each took and the answer, then quits, before the app opens the store.
/// macOS keeps a shell out of the app's container, so `scripts/summarise.sh` builds the app and
/// runs it with this option.
/// - The store is opened read-only and never migrated (`AppDatabase.openReadOnly(at:)`).
/// - `--fixtures` (or `-fixtures`) reads the invented fixture threads instead of the store.
/// - The model runs on this Mac, and the text goes to standard output: nothing leaves the Mac.
enum DebugSummaryProof {
    static func runIfRequested(arguments: [String] = CommandLine.arguments, store: () throws -> URL) {
        guard let flag = arguments.firstIndex(of: "-summarise") else { return }
        switch SummaryProof.Options.parse(Array(arguments[(flag + 1)...])) {
        case .success(let options):
            exit(run(options, store: store))
        case .failure(let error):
            FileHandle.standardError.write(Data("summarise: \(error)\n\(SummaryProof.Options.usage)\n".utf8))
            exit(2)
        }
    }

    /// The read-only copy of the store goes with the last hold on its database: the proof made
    /// here, which the task lets go before it hands back the text. It is gone when this returns,
    /// before `exit`, which would skip its clean-up.
    private static func run(_ options: SummaryProof.Options, store: () throws -> URL) -> Int32 {
        do {
            let exchange: Exchange
            if options.fixtures {
                let fixtures = try FixtureSet.load()
                exchange = Exchange(SummaryProof(model: OnDeviceSummaryModel(), source: .fixtures(fixtures),
                                                 budgetCeiling: options.budget, timeZone: fixtures.timeZone))
            } else {
                let url = try store()
                guard FileManager.default.fileExists(atPath: url.path) else { throw ProofError.noStore(url.path) }
                exchange = Exchange(SummaryProof(model: OnDeviceSummaryModel(), source: .store(try AppDatabase.openReadOnly(at: url)),
                                                 budgetCeiling: options.budget))
            }
            let text = try wait(for: exchange) { proof in
                switch options.command {
                case .list(let words): try await proof.list(matching: words)
                case .report(let id): try await proof.report(thread: id, showInput: options.showInput, writingIn: options.language)
                }
            }
            FileHandle.standardOutput.write(Data((text + "\n").utf8))
            return 0
        } catch {
            FileHandle.standardError.write(Data("summarise: \(error)\n".utf8))
            return 1
        }
    }

    /// Runs `work` off the main thread and keeps the main run loop turning until it ends: this
    /// runs inside the app's initialiser, before SwiftUI starts the app.
    private static func wait(
        for exchange: Exchange, _ work: @escaping @Sendable (SummaryProof) async throws -> String
    ) throws -> String {
        Task.detached {
            var result: Result<String, any Error> = .failure(CancellationError())
            do {
                if let proof = exchange.takeProof() {
                    result = .success(try await work(proof))
                }
            } catch {
                result = .failure(error)
            }
            // The proof, and with it the store's copy, was let go above, before the text is handed back.
            exchange.finish(result)
        }
        while true {
            if let result = exchange.result { return try result.get() }
            _ = RunLoop.main.run(mode: .default, before: Date(timeIntervalSinceNow: 0.05))
        }
    }

    /// Hands the proof to the task once, and its text back.
    private nonisolated final class Exchange: Sendable {
        private let proof: Mutex<SummaryProof?>
        private let text = Mutex<Result<String, any Error>?>(nil)

        init(_ proof: SummaryProof) {
            self.proof = Mutex(proof)
        }

        func takeProof() -> SummaryProof? {
            proof.withLock { proof in
                let taken = proof
                proof = nil
                return taken
            }
        }

        func finish(_ result: Result<String, any Error>) {
            text.withLock { $0 = result }
        }

        var result: Result<String, any Error>? {
            text.withLock { $0 }
        }
    }

    enum ProofError: Error, CustomStringConvertible {
        case noStore(String)

        var description: String {
            switch self {
            case .noStore(let path): "there is no mail store at \(path)"
            }
        }
    }
}
#endif
