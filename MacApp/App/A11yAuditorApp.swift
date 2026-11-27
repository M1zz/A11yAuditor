import SwiftUI

@main
struct A11yAuditorApp: App {
    @State private var model = AppModel()

    var body: some Scene {
        WindowGroup("A11y Auditor") {
            ContentView()
                .environment(model)
                .frame(minWidth: 980, minHeight: 640)
                .task { await model.bootstrap() }
        }
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("New Audit") { model.selection = .newAudit }
                    .keyboardShortcut("n")
            }
        }

        Settings {
            SettingsView()
                .environment(model)
        }
    }
}
