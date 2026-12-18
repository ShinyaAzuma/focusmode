import FocusCore
import SwiftUI

@main
struct FocusModeApp: App {
    @State private var model = AppModel()

    var body: some Scene {
        MenuBarExtra {
            MenuContentView(controller: model.controller, filter: model.filter)
        } label: {
            // 時間切れでアイコンを戻すため、定期的に描き直す
            TimelineView(.periodic(from: .now, by: 1)) { _ in
                Image(systemName: model.controller.isFocusing ? "eye.slash.fill" : "eye")
            }
        }
        .menuBarExtraStyle(.window)

        Window("ブロックリスト", id: WindowID.blocklist) {
            BlocklistView(controller: model.controller)
        }
        .windowResizability(.contentSize)
    }
}

/// アプリ全体で 1 つだけ持つ状態です。
@MainActor
final class AppModel {
    let filter = FilterManager()
    let controller: FocusController

    init() {
        controller = FocusController(store: UserDefaultsSettingsStore(), filter: filter)
        // 保存済みの設定をフィルタ側に渡してから、フィルタが有効かを確認する
        controller.syncFilter()
        filter.refreshStatus()
    }
}

enum WindowID {
    static let blocklist = "blocklist"
}
