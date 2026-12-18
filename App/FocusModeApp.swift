import FocusCore
import SwiftUI

@main
struct FocusModeApp: App {
    var body: some Scene {
        MenuBarExtra("focusmode", systemImage: "eye.slash") {
            Text("focusmode")
            Divider()
            Button("終了") {
                NSApplication.shared.terminate(nil)
            }
            .keyboardShortcut("q")
        }
    }
}
