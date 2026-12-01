import FermataCore
import Foundation

/// Checks an iCloud address and app-specific password before anything is saved (task 1.9).
public enum ICloudSignIn {
    /// Connects, signs in and logs out. Throws `BackendError.needsSignIn` when iCloud refuses the
    /// password, and `.transient` when it can't be reached.
    public static func verify(address: String, password: String, connector: IMAPConnector = .network) async throws {
        let server = IMAPServerSettings.iCloud(address: address)
        let session: IMAPSession
        do {
            session = try await connector.connect(to: server, clock: ContinuousClock())
        } catch {
            throw IMAPErrors.map(error)
        }
        do {
            try await session.authenticatePlain(user: server.user, password: password)
        } catch {
            await session.close()
            throw IMAPErrors.map(error)
        }
        await session.logout()
    }
}
