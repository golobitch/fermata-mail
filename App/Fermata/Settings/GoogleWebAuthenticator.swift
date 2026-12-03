import AppKit
import AuthenticationServices
import FermataSync
import Synchronization

/// Google's sign-in page in a web authentication session (task 3.5). It shares Safari's session,
/// so Google offers the accounts already signed in on this Mac and "Sign in again" can name the
/// right one (plan question 3). FermataSync builds the page's URL and makes the token calls.
final class GoogleWebAuthenticator: NSObject, ASWebAuthenticationPresentationContextProviding {
    /// The Settings window, which the page presents from.
    weak var window: NSWindow?
    /// Held while Google's page is open, so the session isn't released before it answers.
    private var session: ASWebAuthenticationSession?

    /// `AddGoogleAccountModel.Authorize`: opens `url` and returns Google's redirect to
    /// `callbackScheme`. Closing the page throws `GoogleSignInError.cancelled`.
    func authorize(_ url: URL, callbackScheme: String) async throws -> URL {
        defer { session = nil }
        return try await withCheckedThrowingContinuation { continuation in
            let pending = Pending(continuation)
            let session = ASWebAuthenticationSession(url: url, callback: .customScheme(callbackScheme)) { @Sendable callback, error in
                pending.resume(with: Self.outcome(callback, error))
            }
            session.presentationContextProvider = self
            session.prefersEphemeralWebBrowserSession = false
            self.session = session
            if !session.start() {
                pending.resume(with: .failure(ASWebAuthenticationSessionError(.presentationContextInvalid)))
            }
        }
    }

    nonisolated static func outcome(_ callback: URL?, _ error: (any Error)?) -> Result<URL, any Error> {
        if let callback { return .success(callback) }
        if let error = error as? ASWebAuthenticationSessionError, error.code == .canceledLogin {
            return .failure(GoogleSignInError.cancelled)
        }
        return .failure(error ?? GoogleSignInError.cancelled)
    }

    /// The Settings window, or the sheet on it: a window shows one sheet at a time, so the page
    /// goes over Add Google account rather than waiting behind it.
    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        let settings = window ?? NSApp.keyWindow
        return settings?.attachedSheet ?? settings ?? ASPresentationAnchor()
    }
}

/// Resumes the caller once, whether the session answers or fails to start.
private nonisolated final class Pending: Sendable {
    private let continuation: Mutex<CheckedContinuation<URL, any Error>?>

    init(_ continuation: CheckedContinuation<URL, any Error>) {
        self.continuation = Mutex(continuation)
    }

    func resume(with result: Result<URL, any Error>) {
        let waiting = continuation.withLock { waiting in
            defer { waiting = nil }
            return waiting
        }
        waiting?.resume(with: result)
    }
}
