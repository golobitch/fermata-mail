import FermataCore
import FermataSync
import Foundation

/// Opens the mail store for the app, and says what went wrong when it can't (task 2.0b).
public enum StoreLauncher {
    public struct Alert: Equatable {
        public let message: String
        public let information: String
    }

    public static func open(at url: URL, keychain: Keychain) throws -> SyncController {
        SyncController(database: try AppDatabase.open(at: url), keychain: keychain,
                       backend: SyncController.backends(keychain: keychain))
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
