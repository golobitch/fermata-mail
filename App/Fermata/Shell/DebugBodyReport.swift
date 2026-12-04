#if DEBUG
import AppKit
import FermataCore
import FermataFixtures
import FermataScreens

/// `-bodyReport` (Debug builds only; dark mode, DM1): prints how every stored message body would
/// show in dark, then quits, before the app opens the store. macOS keeps a shell out of the
/// app's container, so `scripts/body-report.sh` builds the app and runs it with this option.
/// - The store is opened read-only and never migrated (`AppDatabase.openReadOnly(at:)`): a Debug
///   build shares the release app's container, and builds of other branches must still accept it.
/// - `-fixtures` reads the fixture messages instead of the store, to check the report's form.
/// - `-allSenders` lists every sender, not only the most frequent of each look.
enum DebugBodyReport {
    static let sendersPerGroup = 50

    static func runIfRequested(arguments: [String] = CommandLine.arguments, store: () throws -> URL) {
        guard arguments.contains("-bodyReport") else { return }
        do {
            let report = try arguments.contains("-fixtures") ? fixtureReport() : storeReport(at: store())
            let text = report.text(sendersPerGroup: arguments.contains("-allSenders") ? nil : sendersPerGroup)
            FileHandle.standardOutput.write(Data((text + "\n").utf8))
            exit(0)
        } catch {
            FileHandle.standardError.write(Data("body report: \(error)\n".utf8))
            exit(1)
        }
    }

    private static func fixtureReport() throws -> BodyReport {
        let fixtures = try FixtureSet.load()
        let bodies = Dictionary(fixtures.bodies.map { ($0.messageID, $0) }, uniquingKeysWith: { first, _ in first })
        return BodyReport(rows: fixtures.messages.map { BodyReportRow(from: $0.from, stored: bodies[$0.id]) })
    }

    /// The read-only copy of the store goes with `database`, which this function alone holds: it
    /// is gone when this returns or throws, before `exit`, which would skip its clean-up.
    private static func storeReport(at url: URL) throws -> BodyReport {
        guard FileManager.default.fileExists(atPath: url.path) else { throw ReportError.noStore(url.path) }
        let database = try AppDatabase.openReadOnly(at: url)
        return try BodyReportQueries(database).withRows { BodyReport(rows: $0) }
    }

    enum ReportError: Error, CustomStringConvertible {
        case noStore(String)

        var description: String {
            switch self {
            case .noStore(let path): "there is no mail store at \(path)"
            }
        }
    }
}
#endif
