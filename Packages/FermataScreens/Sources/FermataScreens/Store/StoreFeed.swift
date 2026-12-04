import FermataCore
import Foundation

/// Copies each store snapshot into the app model, on the main actor (task 1.8), and its sends
/// into the send desk.
public final class StoreFeed {
    private var task: Task<Void, Never>?
    /// Task 2.4: moves `model.now` on when the next snooze falls due, so the list brings the
    /// message back without waiting for another change.
    private var snoozeAlarm: Task<Void, Never>?

    public init(store: MailStore, model: AppModel) {
        task = Task { [weak model, weak self] in
            do {
                for try await snapshot in store.snapshots() {
                    guard let model else { return }
                    model.apply(snapshot)
                    model.sendDesk.show(WaitingSend.list(snapshot, at: Date()) { try? store.draft($0) })
                    self?.setSnoozeAlarm(for: model)
                }
            } catch {
                // The stream ends only when the database fails; the screen keeps what it has.
            }
        }
    }

    func stop() {
        task?.cancel()
        task = nil
        snoozeAlarm?.cancel()
    }

    private func setSnoozeAlarm(for model: AppModel) {
        snoozeAlarm?.cancel()
        let now = Date()
        guard let next = model.snoozes.map(\.until).filter({ $0 > now }).min() else { return }
        snoozeAlarm = Task { [weak model] in
            guard (try? await Task.sleep(for: .seconds(next.timeIntervalSince(now)))) != nil else { return }
            model?.now = Date()
        }
    }
}
