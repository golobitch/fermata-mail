import Foundation
import Testing
@testable import Fermata

/// The Google OAuth client ID is not a secret. It lives in App/project.yml as GOOGLE_CLIENT_ID
/// and reaches Info.plist as FermataGoogleClientID (spec section 4).
struct GoogleClientIDTests {
    /// It may be empty, so a build without the ID still passes.
    @Test func infoPlistCarriesTheClientID() {
        let value = Bundle.main.object(forInfoDictionaryKey: "FermataGoogleClientID")
        #expect(value is String)
    }
}
