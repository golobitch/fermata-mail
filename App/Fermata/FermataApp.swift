import FermataFixtures
import SwiftUI

@main
struct FermataApp: App {
    @State private var model: AppModel

    init() {
        do {
            let fixtures = try FixtureSet.load()
            _model = State(initialValue: AppModel(fixtures: fixtures, syntheticMessageCount: LaunchOptions().syntheticMessageCount))
        } catch {
            fatalError("The fixture set ships inside the app and failed to load: \(error)")
        }
        #if DEBUG
        DebugSnapshot.scheduleIfRequested()
        #endif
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
