import FermataCore
import FermataSync
import Foundation

/// Opens the mail store for the app, and says what went wrong when it can't (task 2.0b).
public enum StoreLauncher {
    public struct Alert: Equatable {
        public let message: String
        public let information: String
    }

    /// `googleClientID` is Info.plist's `FermataGoogleClientID`, empty in a build without one;
    /// without it, Google accounts can't be added and don't sync.
    public static func open(at url: URL, keychain: Keychain, googleClientID: String? = nil) throws -> SyncController {
        let google = googleClient(clientID: googleClientID)
        return SyncController(database: try AppDatabase.open(at: url), keychain: keychain,
                              backend: SyncController.backends(keychain: keychain, google: google), google: google)
    }

    /// Plan call 11: the client ID is not a secret, and a build without one has no Google sign-in.
    static func googleClient(clientID: String?) -> GoogleOAuthClient? {
        guard let clientID = clientID?.trimmingCharacters(in: .whitespacesAndNewlines), !clientID.isEmpty else { return nil }
        return GoogleOAuthClient(clientID: clientID)
    }

    /// Plain words for the person, never the error's own text.
    public static func alert(for error: any Error) -> Alert {
        if case AppDatabase.OpenError.newerSchema = error {
            // RF1-5: the file is left alone.
            return Alert(message: "This copy of Fermata is older than your mail database.",
                         information: "Install the newer version to open it.")
        }
        return Alert(message: "Fermata couldn't open your mail database.",
                     information: "The file may be damaged, or the disk may be full. Your mail is still on the server. Fermata will quit now.")
    }
}
