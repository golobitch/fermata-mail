import AppKit
import FermataCore
import FermataFixtures
import SwiftUI

@main
struct FermataApp: App {
    @State private var model: AppModel
    @State private var feed: StoreFeed?

    init() {
        let options = LaunchOptions()
        let model: AppModel
        do {
            let fixtures = try FixtureSet.load()
            model = AppModel(fixtures: fixtures, syntheticMessageCount: options.syntheticMessageCount)
        } catch {
            fatalError("The fixture set ships inside the app and failed to load: \(error)")
        }
        _model = State(initialValue: model)
        if !options.usesFixtures {
            _feed = State(initialValue: Self.openStore(for: model))
        }
        #if DEBUG
        DebugSnapshot.scheduleIfRequested()
        #endif
    }

    /// Store mode (task 1.8): Mail reads the local database; the other screens keep fixtures.
    private static func openStore(for model: AppModel) -> StoreFeed? {
        model.apply(MailSnapshot(accounts: [], mailboxes: [], threads: [], messages: [], bodies: [], attachments: [], snoozes: []))
        model.navigator.selectedMessageID = nil
        do {
            let store = MailStore(try AppDatabase.open(at: try databaseURL()))
            model.apply(try store.snapshot())
            model.searcher = { text in (try? store.search(text)) ?? [] }
            model.bodyLoader = { _ in }
            return StoreFeed(store: store, model: model)
        } catch AppDatabase.OpenError.newerSchema {
            // RF1-5: leave the file alone and say why.
            DispatchQueue.main.async {
                let alert = NSAlert()
                alert.messageText = "This copy of Fermata is older than your mail database."
                alert.informativeText = "Install the newer version to open it."
                alert.runModal()
                NSApp.terminate(nil)
            }
            return nil
        } catch {
            fatalError("The mail database could not be opened: \(error)")
        }
    }

    /// Application Support/Fermata/fermata.sqlite, inside the app's container.
    private static func databaseURL() throws -> URL {
        let support = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
        let folder = support.appending(path: "Fermata", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder.appending(path: "fermata.sqlite")
    }

    var body: some Scene {
        Window("Fermata", id: WindowID.main) {
            MainWindow()
                .environment(model)
                .preferredColorScheme(.light)
        }
        .windowStyle(.hiddenTitleBar)
        .windowBackgroundDragBehavior(.enabled)
        .windowResizability(.contentMinSize)
        .defaultSize(width: 1440, height: 940)

        WindowGroup("Compose", id: WindowID.compose) {
            ComposeWindow()
                .environment(model)
                .preferredColorScheme(.light)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 760, height: 700)

        Settings {
            SettingsView()
                .environment(model)
                .preferredColorScheme(.light)
        }
        .windowStyle(.hiddenTitleBar)
    }
}
