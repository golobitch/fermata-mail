import FermataCore
import Foundation

/// Copies each store snapshot into the app model, on the main actor (task 1.8).
final class StoreFeed {
    private var task: Task<Void, Never>?

    init(store: MailStore, model: AppModel) {
        task = Task { [weak model] in
            do {
                for try await snapshot in store.snapshots() {
                    guard let model else { return }
                    model.apply(snapshot)
                }
            } catch {
                // The stream ends only when the database fails; the screen keeps what it has.
            }
        }
    }

    func stop() {
        task?.cancel()
        task = nil
    }
}
