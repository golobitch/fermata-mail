import Foundation

/// The live part of the spike (plan, task 1.3, step 5). The owner runs it; it signs in to
/// iCloud with the password from the Keychain and writes a redacted report to
/// `build/spike/<candidate>.md`. The report holds capabilities, counts and timings only.
public enum LiveRun {
    public typealias Connect = @Sendable (_ host: String, _ port: Int) async throws -> any SpikeSession

    static let host = "imap.mail.me.com"
    static let port = 993
    static let headerBatch = 200
    static let newestCount = 1_000
    static let idleDuration: Duration = .seconds(31 * 60)

    /// Returns the process exit code.
    public static func main(candidate: String, connect: @escaping Connect) async -> Int32 {
        let arguments = CommandLine.arguments
        guard let index = arguments.firstIndex(of: "--address"), index + 1 < arguments.count else {
            print("Usage: imap-spike-\(candidate.lowercased()) --address <your iCloud address>")
            return 2
        }
        let address = arguments[index + 1]
        let password: String
        do {
            password = try SpikeKeychain.password(for: address)
        } catch {
            print("""
                No password found. Store your app-specific password first:
                  security add-generic-password -s \(SpikeKeychain.service) -a <your iCloud address> -w
                """)
            return 1
        }

        let report = Report(candidate: candidate, directory: URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appending(path: "build/spike"))
        if !looksLikeAppSpecificPassword(password) {
            print("""

                The stored password does not look like an app-specific password (four groups of four
                lower-case letters, such as abcd-efgh-ijkl-mnop). iCloud refuses your normal Apple Account
                password over IMAP, and each refusal counts as a failed sign-in.
                Press Return to try anyway, or Ctrl-C to stop.
                """)
            _ = await Task.detached { readLine() }.value
            await report.add("The stored password does not have the shape of an app-specific password.")
        }
        do {
            try await run(address: address, password: password, connect: connect, report: report)
        } catch {
            await report.add("**Stopped:** \(Redact.error(error))")
        }
        let path = await report.path
        print("\nReport written to \(path). It contains no address, subject, body or password.")
        return 0
    }

    private static func run(address: String, password: String, connect: @escaping Connect, report: Report) async throws {
        let clock = ContinuousClock()

        // 1. Connect, capabilities before login.
        var start = clock.now
        var session = try await connect(host, port)
        await report.add("Connected over TLS to \(host):\(port) in \(ms(clock.now - start)).")
        let before = try await session.capabilities()
        await report.add("Capabilities before login: `\(before.joined(separator: " "))`")

        // 2. Sign in with the full address, then the local part.
        let local = String(address.split(separator: "@").first ?? Substring(address))
        let signedInAs = try await signIn(session, address: address, local: local, password: password,
                                          capabilities: before, log: { await report.add($0) })
        await report.add("Capabilities after login: `\(try await session.capabilities().joined(separator: " "))`")

        // 3. ENABLE QRESYNC.
        do {
            let enabled = try await session.enableQResync()
            await report.add("ENABLE QRESYNC: " + (enabled.isEmpty ? "tagged OK with no untagged ENABLED (the 2021 quirk)" : "enabled `\(enabled.joined(separator: " "))`"))
        } catch {
            await report.add("ENABLE QRESYNC failed: \(Redact.error(error))")
        }

        // 4. LIST.
        start = clock.now
        let names = try await session.listMailboxes()
        let standard = ["INBOX", "Sent Messages", "Drafts", "Deleted Messages", "Junk", "Archive", "Notes"]
        let nonASCII = names.filter { $0.unicodeScalars.contains { !$0.isASCII } }.count
        await report.add("LIST: \(names.count) mailboxes in \(ms(clock.now - start)); standard names present: "
            + standard.filter(names.contains).joined(separator: ", ")
            + "; \(nonASCII) with non-ASCII names, decoded"
            + (names.contains { $0.contains("&") && $0.contains("-") } ? " (one or more still look modified-UTF-7: check)" : "") + ".")

        // 5. SELECT INBOX (CONDSTORE).
        start = clock.now
        let status = try await session.select("INBOX")
        await report.add("SELECT INBOX (CONDSTORE) in \(ms(clock.now - start)): \(status)")

        // 6. Headers and BODYSTRUCTURE for the newest 1,000, in batches.
        let exists = status.exists ?? 0
        let first = max(1, exists - newestCount + 1)
        var fetched = 0, withID = 0, withStructure = 0, failures: [String] = []
        start = clock.now
        var lower = first
        while lower <= exists {
            let upper = min(exists, lower + headerBatch - 1)
            do {
                let batch = try await session.fetchHeaders(sequence: lower...upper)
                fetched += batch.count
                withID += batch.filter { $0.messageID != nil }.count
                withStructure += batch.filter(\.hasBodyStructure).count
            } catch {
                failures.append("\(lower)–\(upper): \(Redact.error(error))")
                if case SpikeError.connectionClosed = error { break }
                if case SpikeError.serverClosed = error { break }
            }
            lower = upper + 1
        }
        await report.add("FETCH newest \(exists - first + 1): \(fetched) returned, \(withID) with a Message-ID, "
            + "\(withStructure) with a parsed BODYSTRUCTURE, \(failures.count) failed batches, in \(ms(clock.now - start)).")
        for failure in failures { await report.add("  - Failed batch \(failure)") }

        // 7. CHANGEDSINCE after a flag change on the phone.
        if let modSeq = status.highestModSeq {
            await prompt("On your phone, flag or unflag any message in the iCloud inbox. Wait ten seconds, then press Return.")
            do {
                let changed = try await session.fetchChanged(since: modSeq)
                await report.add("CHANGEDSINCE \(modSeq): \(changed.count) message(s) reported changed (expected at least 1).")
            } catch {
                await report.add("CHANGEDSINCE failed: \(Redact.error(error))")
            }
        } else {
            await report.add("CHANGEDSINCE skipped: SELECT gave no HIGHESTMODSEQ.")
        }

        // 8. IDLE for up to 31 minutes; a new mail should arrive; note any drop and reconnect.
        let idleStart = clock.now
        let marks = Marks(start: idleStart)
        print("\nIDLE has started (it runs up to 31 minutes). Send yourself a mail now, and press Return the moment you send it.")
        print("New mail shows here as it arrives. The report is saved after every line, so Ctrl-C loses nothing.")
        Task.detached { _ = readLine(); await marks.sent(clock.now) }
        let heartbeat = Task {
            for minute in stride(from: 5, through: 30, by: 5) {
                try await Task.sleep(until: idleStart + .seconds(minute * 60))
                print("Still idling: \(minute) of 31 minutes.")
            }
        }
        defer { heartbeat.cancel() }
        do {
            try await session.idle(for: idleDuration) { event in
                Task { await marks.event(event, clock.now) }
            }
            await report.add("IDLE held for 31 minutes and ended with DONE.")
        } catch {
            await report.add("IDLE ended after \(minutes(clock.now - idleStart)): \(Redact.error(error))")
            start = clock.now
            do {
                session = try await connect(host, port)
                try await signInQuietly(session, user: signedInAs, password: password)
                _ = try await session.select("INBOX")
                await report.add("Reconnected, signed in and selected INBOX in \(ms(clock.now - start)).")
            } catch {
                await report.add("Reconnect failed: \(Redact.error(error))")
            }
        }
        await report.add(await marks.summary(since: idleStart))

        try? await session.logout()
        await report.add("Logged out.")
    }

    /// Signs in with the full address, then the local part: AUTHENTICATE PLAIN when the server
    /// offers it, LOGIN otherwise. Two attempts at most, since each refusal counts at Apple.
    public static func signIn(
        _ session: any SpikeSession, address: String, local: String, password: String,
        capabilities: [String], log: @Sendable (String) async -> Void
    ) async throws -> String {
        let plain = capabilities.contains("AUTH=PLAIN")
        let method = plain ? "AUTHENTICATE PLAIN" : "LOGIN"
        var lastError: any Error = SpikeError.unexpected("no sign-in attempted")
        for user in [address, local] {
            let form = user == address ? "full address" : "local part"
            do {
                if plain {
                    try await session.authenticatePlain(user: user, password: password)
                } else {
                    try await session.login(user: user, password: password)
                }
                await log("Signed in with \(method) using the \(form).")
                return user
            } catch {
                await log("\(method) with the \(form) failed: \(Redact.error(error))")
                lastError = error
            }
        }
        throw lastError
    }

    /// Four groups of four lower-case letters, with or without the dashes Apple shows.
    public static func looksLikeAppSpecificPassword(_ password: String) -> Bool {
        password.wholeMatch(of: /[a-z]{4}-?[a-z]{4}-?[a-z]{4}-?[a-z]{4}/) != nil
    }

    private static func signInQuietly(_ session: any SpikeSession, user: String, password: String) async throws {
        do { try await session.authenticatePlain(user: user, password: password) } catch { try await session.login(user: user, password: password) }
    }

    private static func prompt(_ text: String) async {
        print("\n" + text)
        _ = await Task.detached { readLine() }.value
    }

    static func ms(_ duration: Duration) -> String {
        let ms = duration.components.seconds * 1000 + duration.components.attoseconds / 1_000_000_000_000_000
        return "\(ms) ms"
    }

    static func minutes(_ duration: Duration) -> String {
        let seconds = duration.components.seconds
        return "\(seconds / 60) min \(seconds % 60) s"
    }
}

/// What happened during IDLE, with times.
actor Marks {
    private let start: ContinuousClock.Instant
    private var sentAt: ContinuousClock.Instant?
    private var events: [(IdleEvent, ContinuousClock.Instant)] = []

    init(start: ContinuousClock.Instant) {
        self.start = start
    }

    func sent(_ at: ContinuousClock.Instant) {
        sentAt = at
        print("Noted: you sent the mail \(LiveRun.minutes(at - start)) after IDLE started. Waiting for iCloud to report it…")
    }

    func event(_ event: IdleEvent, _ at: ContinuousClock.Instant) {
        events.append((event, at))
        let sinceSent = sentAt.map { ", \(LiveRun.ms(at - $0)) after you pressed Return" } ?? ""
        print("IDLE: \(Self.describe(event)), \(LiveRun.minutes(at - start)) after IDLE started\(sinceSent).")
    }

    static func describe(_ event: IdleEvent) -> String {
        switch event {
        case .exists(let count): "new message arrived (mailbox now holds \(count))"
        case .expunge(let number): "message \(number) removed"
        case .flagsChanged: "a message's flags changed"
        case .other(let text): "other response: \(Redact.text(text, limit: 60))"
        }
    }

    func summary(since start: ContinuousClock.Instant) -> String {
        let exists = events.first { if case .exists = $0.0 { true } else { false } }
        var lines = ["IDLE events: \(events.count) (\(events.map { "\($0.0)" }.joined(separator: ", ")))."]
        if let exists {
            lines.append("First EXISTS \(LiveRun.minutes(exists.1 - start)) after IDLE started"
                + (sentAt.map { ", \(LiveRun.ms(exists.1 - $0)) after you pressed Return" } ?? "") + ".")
        } else {
            lines.append("No EXISTS arrived during IDLE.")
        }
        return lines.joined(separator: " ")
    }
}

/// The report, saved after every line, so stopping the run early keeps what it found.
actor Report {
    private let candidate: String
    private let file: URL
    private let started = Date()
    private var lines: [String] = []

    init(candidate: String, directory: URL) {
        self.candidate = candidate
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        file = directory.appending(path: "\(candidate).md")
    }

    var path: String { file.path }

    func add(_ line: String) {
        lines.append(line.hasPrefix("  ") ? line : "- " + line)
        print(line)
        let text = "# IMAP spike, candidate \(candidate)\n\nRun \(started.formatted(.iso8601)).\n\n" + lines.joined(separator: "\n") + "\n"
        try? text.write(to: file, atomically: true, encoding: .utf8)
    }
}
