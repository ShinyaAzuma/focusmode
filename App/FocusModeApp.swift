import FocusCore
import SwiftUI

@main
struct FocusModeApp: App {
    @State private var controller = FocusController(store: UserDefaultsSettingsStore())

    var body: some Scene {
        MenuBarExtra {
            MenuContentView(controller: controller)
        } label: {
            // 時間切れでアイコンを戻すため、定期的に描き直す
            TimelineView(.periodic(from: .now, by: 1)) { _ in
                Image(systemName: controller.isFocusing ? "eye.slash.fill" : "eye")
            }
        }
        .menuBarExtraStyle(.window)

        Window("ブロックリスト", id: WindowID.blocklist) {
            BlocklistView(controller: controller)
        }
        .windowResizability(.contentSize)
    }
}

enum WindowID {
    static let blocklist = "blocklist"
}
