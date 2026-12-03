import AuthenticationServices
import FermataSync
import Foundation
import Testing
@testable import Fermata

/// Task 3.5: the web session's answers, as the Add Google account model reads them.
struct GoogleWebAuthenticatorTests {
    @Test func closingThePageIsACancel() {
        let outcome = GoogleWebAuthenticator.outcome(nil, ASWebAuthenticationSessionError(.canceledLogin))
        #expect(throws: GoogleSignInError.cancelled) { try outcome.get() }
    }

    @Test func redirectIsTheAnswer() throws {
        let callback = try #require(URL(string: "com.googleusercontent.apps.test-client:/oauth2redirect?code=test-code&state=s"))
        #expect(try GoogleWebAuthenticator.outcome(callback, nil).get() == callback)
    }
}
