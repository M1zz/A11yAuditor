import SwiftUI

/// Empty host required by the UI-test bundle. The tests drive the *target* app via its bundle ID,
/// so this app is never actually exercised.
@main
struct AuditHostApp: App {
    var body: some Scene {
        WindowGroup {
            Text("A11y Auditor runner host")
                .padding()
        }
    }
}
