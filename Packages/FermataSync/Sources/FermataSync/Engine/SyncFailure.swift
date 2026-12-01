import Foundation
import Network
import Security

/// TLS refused the connection (task 2.0a). Retrying won't change a certificate, so backends
/// throw it as `BackendError.permanent`.
public struct SecureConnectionError: Error, Equatable, Sendable {
    public enum Kind: Sendable, Equatable {
        case untrustedCertificate
        case handshakeFailed
    }

    public var kind: Kind

    public init(kind: Kind) {
        self.kind = kind
    }

    /// The statuses Network.framework reports when the server's certificate fails evaluation.
    private static let trustFailures: Set<OSStatus> = [
        errSSLXCertChainInvalid, errSSLBadCert, errSSLUnknownRootCert, errSSLNoRootCert, errSSLCertExpired,
        errSSLCertNotYetValid, errSSLHostNameMismatch, errSSLPeerCertExpired, errSSLPeerCertRevoked,
        errSSLPeerCertUnknown, errSSLPeerUnknownCA, errSecNotTrusted,
    ]

    public init(status: OSStatus) {
        kind = Self.trustFailures.contains(status) ? .untrustedCertificate : .handshakeFailed
    }

    /// A TLS error from Network.framework, or nil for any other error.
    static func from(_ error: any Error) -> SecureConnectionError? {
        guard let network = error as? NWError, case .tls(let status) = network else { return nil }
        return SecureConnectionError(status: status)
    }
}

/// What the account row says when a sync fails (task 2.0a). Never the error's own text, which
/// can be technical or name a server detail.
public enum SyncFailure {
    public static func reason(for error: any Error, mailbox: String?) -> String {
        let underlying: any Error
        switch error {
        case BackendError.permanent(let inner), BackendError.transient(let inner): underlying = inner
        default: underlying = error
        }
        switch (underlying as? SecureConnectionError)?.kind {
        case .untrustedCertificate: return "The server's certificate isn't trusted."
        case .handshakeFailed: return "Couldn't set up a secure connection to the server."
        case nil: break
        }
        guard case BackendError.permanent = error else { return "Couldn't connect to the server. Fermata keeps trying." }
        if let mailbox { return "“\(mailbox)”: the server refused a request." }
        return "The server refused to list mailboxes."
    }
}
