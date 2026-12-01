import Foundation
import NIOIMAPCore
import SpikeShared
import SwiftMail

/// Candidate B: SwiftMail's `IMAPServer`, adapted to the spike's protocol.
public actor IMAPSessionB: SpikeSession {
    let server: SwiftMail.IMAPServer

    public init(server: SwiftMail.IMAPServer) {
        self.server = server
    }

    /// Implicit TLS, TLS 1.2 or later, full certificate verification (SwiftMail's defaults).
    public static func connect(host: String, port: Int) async throws -> IMAPSessionB {
        let server = SwiftMail.IMAPServer(host: host, port: port, transportSecurity: .implicitTLS)
        try await server.connect()
        return IMAPSessionB(server: server)
    }

    public func capabilities() async throws -> [String] {
        try await server.fetchCapabilities().map(Self.name)
    }

    public func authenticatePlain(user: String, password: String) async throws {
        try await server.authenticatePlain(username: user, password: password)
    }

    public func login(user: String, password: String) async throws {
        try await server.login(username: user, password: password)
    }

    public func enableQResync() async throws -> [String] {
        try await server.enable([.qresync]).map(Self.name)
    }

    public func listMailboxes() async throws -> [String] {
        try await server.listMailboxes().map(\.name)
    }

    public func select(_ mailbox: String) async throws -> SpikeShared.MailboxStatus {
        let selection = try await server.selectMailbox(mailbox, enablingCondStore: true)
        return SpikeShared.MailboxStatus(
            uidValidity: selection.uidValidity.value,
            uidNext: selection.uidNext.value,
            highestModSeq: selection.highestModificationSequenceValue,
            exists: selection.messageCount)
    }

    public func fetchHeaders(sequence: ClosedRange<Int>) async throws -> [FetchedMessage] {
        let infos = try await server.fetchMessageInfosBulk(
            using: MessageIdentifierSet<SwiftMail.SequenceNumber>(sequence),
            options: [.flags, .bodyStructure],
            headerFields: ["Message-ID"])
        return infos.map { info in
            FetchedMessage(
                uid: info.uid?.value,
                messageID: info.messageId.map { String(describing: $0) } ?? info.additionalFields?.first { $0.key.lowercased() == "message-id" }?.value,
                flags: info.flags.map { String(describing: $0) },
                modSeq: nil,
                hasBodyStructure: !info.parts.isEmpty)
        }
    }

    public func fetchChanged(since modSeq: UInt64) async throws -> [FetchedMessage] {
        try await server.fetchFlagsChangedSince(UIDSet(1...), modificationSequence: modSeq).map { change in
            FetchedMessage(uid: change.uid.value, messageID: nil, flags: change.flags.map { String(describing: $0) },
                           modSeq: change.modificationSequence, hasBodyStructure: false)
        }
    }

    public func idle(for duration: Duration, onEvent: @escaping @Sendable (IdleEvent) -> Void) async throws {
        let events = try await server.idle()
        let server = self.server
        let timer = Task {
            try await Task.sleep(for: duration)
            try await server.done()
        }
        defer { timer.cancel() }
        for await event in events {
            switch event {
            case .exists(let count): onEvent(.exists(count))
            case .expunge(let number): onEvent(.expunge(Int(number.value)))
            case .fetch, .fetchUID, .flags: onEvent(.flagsChanged)
            case .bye(let text): throw SpikeError.serverClosed(text ?? "")
            default: onEvent(.other(String(describing: event).prefix(80).description))
            }
        }
        if timer.isCancelled == false, (try? await timer.value) != nil { return }
        throw SpikeError.connectionClosed
    }

    public func logout() async throws {
        try await server.logout()
    }

    private static func name(_ capability: NIOIMAPCore.Capability) -> String {
        (capability.name + (capability.value.map { "=\($0)" } ?? "")).uppercased()
    }
}
