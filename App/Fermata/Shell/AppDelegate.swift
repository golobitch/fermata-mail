import AppKit
import FermataScreens

/// The app's delegate, through SwiftUI's `NSApplicationDelegateAdaptor`. It does two jobs.
///
/// - The theme (spec section 13). As the app finishes launching, before any window opens, it puts
///   the theme on the app, so no window shows in the wrong appearance first, and keeps it on as the
///   theme changes. The app's `init` can't: SwiftUI hasn't made its application yet, and asking for
///   `NSApplication.shared` there makes a plain NSApplication in place of SwiftUI's own.
/// - Quitting with a message waiting, logout, sleep and wake (spec section 14). FermataApp
///   connects it to the model at launch.
final class AppDelegate: NSObject, NSApplicationDelegate {
    /// The preferences the theme comes from, given by `FermataApp.init`, which runs first.
    static var preferences: AppPreferences?
    /// How many windows the app had when the theme was first put on it: none (tests read it).
    private(set) static var windowsWhenThemeWasFirstApplied: Int?
    private var themeApplier: ThemeApplier?
    private var quitFlow: QuitFlow?
    private var sleepWatch: SleepWatch?

    /// The desk's clock is the fixture instant in fixture mode and the real time in store mode.
    func connect(_ model: AppModel) {
        let desk = model.sendDesk
        quitFlow = QuitFlow(desk: desk, now: { desk.now() })
        sleepWatch = SleepWatch(desk: desk) { [weak model] in model?.syncController?.wakeOutboxes() }
    }

    func applicationWillFinishLaunching(_ notification: Notification) {
        guard let preferences = Self.preferences else { return }
        Self.windowsWhenThemeWasFirstApplied = NSApp.windows.count
        themeApplier = ThemeApplier(preferences: preferences)
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        let reason = QuitReason(appleEvent: NSAppleEventManager.shared().currentAppleEvent)
        return quitFlow?.shouldTerminate(reason: reason) ?? .terminateNow
    }
}

/// What Quit does while a message waits (spec section 14, SendQuit.dc.html): it asks, then stays,
/// quits, or sends and quits once the sends have gone, 10 s later at most. The clock, the
/// question, the timer and the reply are passed in, so tests drive it without NSApp or the clock.
final class QuitFlow {
    /// How often Send Now and Quit looks whether it can quit.
    static let checkEvery: TimeInterval = 0.25

    private let desk: SendDesk
    private let asking: any QuitAsking
    private let now: () -> Date
    /// `reply(toApplicationShouldTerminate:)`, after `.terminateLater`.
    private let reply: (Bool) -> Void
    /// Calls its argument every `checkEvery` seconds, until the timer it returns is invalidated.
    private let startChecking: (@escaping @MainActor () -> Void) -> Timer?
    private var timer: Timer?
    /// Send Now and Quit is waiting for its sends.
    private var waiting = false

    init(desk: SendDesk, asking: any QuitAsking = SendQuitAlert(), now: @escaping () -> Date,
         reply: @escaping (Bool) -> Void = { NSApp.reply(toApplicationShouldTerminate: $0) },
         startChecking: @escaping (@escaping @MainActor () -> Void) -> Timer? = { QuitFlow.repeatingTimer($0) }) {
        self.desk = desk
        self.asking = asking
        self.now = now
        self.reply = reply
        self.startChecking = startChecking
    }

    /// `applicationShouldTerminate`'s reply.
    func shouldTerminate(reason: QuitReason) -> NSApplication.TerminateReply {
        // Already quitting: the reply comes once the sends have gone.
        guard !waiting else { return .terminateLater }
        guard case .ask(let question) = desk.quitDecision(at: now(), reason: reason) else { return .terminateNow }
        switch desk.answer(asking.ask(question), at: now()) {
        case .stay:
            return .terminateCancel
        case .quitNow:
            return .terminateNow
        case .waitThenQuit:
            // With nothing left to wait for (the fixture outbox sends at once), it quits now.
            guard !desk.readyToQuit(at: now()) else { return .terminateNow }
            waiting = true
            if let text = desk.sendingBeforeQuit { asking.showSending(text) }
            timer = startChecking { [weak self] in self?.check() }
            return .terminateLater
        }
    }

    /// Quits once each send waited for has gone or failed, or at the deadline.
    private func check() {
        guard waiting, desk.readyToQuit(at: now()) else { return }
        waiting = false
        timer?.invalidate()
        timer = nil
        reply(true)
    }

    /// In the common run loop modes: Fermata waits for the reply in the modal panel mode.
    static func repeatingTimer(_ check: @escaping @MainActor () -> Void) -> Timer? {
        let timer = Timer(timeInterval: checkEvery, repeats: true) { _ in MainActor.assumeIsolated(check) }
        RunLoop.main.add(timer, forMode: .common)
        return timer
    }
}

extension QuitReason {
    /// A quit Apple event's `kAEQuitReason`. ⌘Q sends no event, and the Dock's Quit gives no reason.
    init(appleEvent: NSAppleEventDescriptor?) {
        let reason = appleEvent?.attributeDescriptor(forKeyword: kAEQuitReason)
            ?? appleEvent?.paramDescriptor(forKeyword: kAEQuitReason)
        self.init(quitReasonCode: reason?.typeCodeValue)
    }

    /// A logout, restart or shutdown, asked for or confirmed, never asks: it counts as Quit
    /// (spec section 14). Anything else is the person quitting.
    init(quitReasonCode code: OSType?) {
        let logoutOrShutdown = [kAELogOut, kAEReallyLogOut, kAEShowRestartDialog, kAERestart, kAEShowShutdownDialog, kAEShutDown]
        if let code, logoutOrShutdown.contains(code) {
            self = .logoutOrShutdown
        } else {
            self = .person
        }
    }
}

/// Sleep and wake (spec section 14, plan call 12). The desk notes when the Mac slept and woke, so
/// a send that fell due in between is overdue and the wake notice counts it. On wake every
/// account's runner looks again at once, so the send goes. Built like DayClock.
final class SleepWatch {
    private let center: NotificationCenter
    private var observers: [any NSObjectProtocol] = []

    init(workspaceCenter: NotificationCenter = NSWorkspace.shared.notificationCenter, desk: SendDesk,
         wakeOutboxes: @escaping @MainActor () -> Void) {
        center = workspaceCenter
        observers.append(center.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { desk.willSleep(at: desk.now()) }
        })
        observers.append(center.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated {
                // At once, before the runners send and a new list comes: a list made after the
                // wake shows the sends that fell due as due, and `didWake` would miss them (task 6).
                desk.didWake(at: desk.now())
                wakeOutboxes()
            }
        })
    }

    isolated deinit {
        for observer in observers { center.removeObserver(observer) }
    }
}
