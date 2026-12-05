import AppKit
import FermataCore
import FermataFixtures
import FermataScreens
import FermataSync
import SwiftUI

@main
struct FermataApp: App {
    @State private var model: AppModel
    @State private var feed: StoreFeed?
    /// Store mode: keeps `model.now` on the right day (task 2.0c).
    @State private var dayClock: DayClock?
    /// Check for Updates (spec section 9); Sparkle starts only when first asked.
    @State private var updates = Updates()
    /// The theme (spec section 13), and quitting with a message waiting, logout, sleep and wake
    /// (spec section 14).
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    init() {
        #if DEBUG
        // Before anything opens the store, which would migrate it.
        DebugBodyReport.runIfRequested { try Self.databaseURL(creatingFolder: false) }
        DebugSummaryProof.runIfRequested { try Self.databaseURL(creatingFolder: false) }
        #endif
        let options = LaunchOptions()
        let model: AppModel
        do {
            let fixtures = try FixtureSet.load()
            // The Mail layout and the theme are preferences in UserDefaults, not in the store (spec
            // sections 9 and 13); `-mailLayout` and `-theme` show one for this run without saving it.
            let preferences = AppPreferences(store: UserDefaultsPreferenceStore(.standard), forcedMailLayout: options.mailLayout,
                                             forcedTheme: options.theme)
            // Store mode shows real mail, so dates count from the real time.
            model = AppModel(fixtures: fixtures, syntheticMessageCount: options.syntheticMessageCount,
                             now: options.usesFixtures ? nil : Date(), preferences: preferences)
        } catch {
            fatalError("The fixture set ships inside the app and failed to load: \(error)")
        }
        _model = State(initialValue: model)
        // The delegate puts the theme on as the app finishes launching, before any window opens.
        // Not here: SwiftUI hasn't made its application yet, and asking for one would make a plain
        // NSApplication in place of SwiftUI's own.
        AppDelegate.preferences = model.preferences
        // Before the store's first list, which says which sends fell due while Fermata was closed.
        // `now` is the fixture instant, or in store mode the launch time.
        model.sendDesk.didLaunch(at: model.now)
        if !options.usesFixtures {
            _feed = State(initialValue: Self.openStore(for: model))
            _dayClock = State(initialValue: DayClock { [weak model] date in model?.now = date })
        } else {
            // Summaries (spec section 15): the stand-in model, as `-summaryState` scripts it.
            model.startFixtureSummaries(options.summaryState)
        }
        appDelegate.connect(model)
        #if DEBUG
        DebugSnapshot.scheduleIfRequested()
        #endif
    }

    /// Store mode (tasks 1.8 and 1.9): Mail reads the local database and the accounts in it
    /// sync; the other screens keep fixtures.
    private static func openStore(for model: AppModel) -> StoreFeed? {
        model.apply(MailSnapshot(accounts: [], mailboxes: [], threads: [], messages: [], bodiedMessageIDs: [], attachments: [], snoozes: []))
        model.navigator.selectedMessageID = nil
        do {
            // Plan call 11: the Google client ID is a build setting, carried in Info.plist.
            let googleClientID = Bundle.main.object(forInfoDictionaryKey: "FermataGoogleClientID") as? String
            let controller = try StoreLauncher.open(at: try databaseURL(), keychain: Keychain(store: .dataProtection),
                                                    googleClientID: googleClientID)
            let store = controller.store
            model.apply(try store.snapshot())
            model.searcher = { text in (try? store.search(text)) ?? [] }
            model.bodyLoader = { id in Task { await controller.loadBody(of: id) } }
            model.bodyReader = { id in try? store.body(of: id) }
            model.inlinePartsLoader = { id in await controller.inlineParts(of: id) }
            model.syncController = controller
            // Summaries (spec section 15): Apple's on-device model, run when asked, or when a long
            // thread opens if Settings › Summaries says so.
            model.startSummaries(device: .mac)
            Task { await controller.start() }
            return StoreFeed(store: store, model: model)
        } catch {
            // Task 2.0b: say what happened and quit, rather than crash on every launch.
            let content = StoreLauncher.alert(for: error)
            DispatchQueue.main.async {
                let alert = NSAlert()
                alert.messageText = content.message
                alert.informativeText = content.information
                alert.addButton(withTitle: "Quit")
                alert.runModal()
                NSApp.terminate(nil)
            }
            return nil
        }
    }

    /// Application Support/Fermata/fermata.sqlite, inside the app's container. The body report
    /// and the summary proof only read it, so they create no folder.
    private static func databaseURL(creatingFolder: Bool = true) throws -> URL {
        let support = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil,
                                                  create: creatingFolder)
        let folder = support.appending(path: "Fermata", directoryHint: .isDirectory)
        if creatingFolder { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) }
        return folder.appending(path: "fermata.sqlite")
    }

    var body: some Scene {
        Window("Fermata", id: WindowID.main) {
            MainWindow()
                .environment(model)
        }
        .windowStyle(.hiddenTitleBar)
        .windowBackgroundDragBehavior(.enabled)
        .windowResizability(.contentMinSize)
        .defaultSize(width: 1440, height: 940)
        .commands {
            CommandGroup(replacing: .appInfo) { AppInfoCommands(updates: updates) }
            // Task 2.5a: Bold, Italic and Underline, plus lists and links, for the compose editor.
            TextFormattingCommands()
            EditorFormatCommands()
            MessageCommands(model: model)
            CommandMenu("Mailbox") {
                Button("Resync This Mailbox") { Task { await model.resyncCurrentMailbox() } }
                    .disabled(model.mailboxesToResync.isEmpty)
            }
        }

        // Task 2.5b: one window per draft; without a draft ID it shows the fixture draft.
        WindowGroup("Compose", id: WindowID.compose, for: UUID.self) { $draftID in
            ComposeWindow(draftID: draftID)
                .environment(model)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 760, height: 700)

        Window("About Fermata", id: WindowID.about) {
            AboutView()
                .environment(updates)
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentSize)
        .restorationBehavior(.disabled)

        Settings {
            SettingsView()
                .environment(model)
        }
        .windowStyle(.hiddenTitleBar)
    }
}
