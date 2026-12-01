import AppKit
import Foundation

/// Moves `AppModel.now` on in store mode (task 2.0c): when the calendar day changes, and when
/// the Mac wakes, which may be a day later. Not every minute: the list would redraw 100,000
/// rows for a relative time.
final class DayClock {
    private var observers: [(center: NotificationCenter, token: any NSObjectProtocol)] = []

    init(center: NotificationCenter = .default, workspaceCenter: NotificationCenter = NSWorkspace.shared.notificationCenter,
         currentDate: @escaping @MainActor () -> Date = Date.init, tick: @escaping @MainActor (Date) -> Void) {
        for (observed, name) in [(center, Notification.Name.NSCalendarDayChanged), (workspaceCenter, NSWorkspace.didWakeNotification)] {
            let token = observed.addObserver(forName: name, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { tick(currentDate()) }
            }
            observers.append((observed, token))
        }
    }

    isolated deinit {
        for observer in observers { observer.center.removeObserver(observer.token) }
    }
}
