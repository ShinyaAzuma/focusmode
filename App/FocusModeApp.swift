import FocusCore
import SwiftUI

@main
struct FocusModeApp: App {
    @State private var model = AppModel()

    var body: some Scene {
        MenuBarExtra {
            MenuContentView(controller: model.controller, filter: model.filter)
        } label: {
            // MenuBarExtra のラベルに TimelineView を入れると項目が表示されないため、
            // 1 秒ごとに進む時刻を観測して描き直す
            Image(
                systemName: model.controller.sessionState.isActive(at: model.clock.now)
                    ? "eye.slash.fill" : "eye"
            )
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
    let clock = MenuBarClock()
    let controller: FocusController

    init() {
        controller = FocusController(store: UserDefaultsSettingsStore(), filter: filter)
        // 保存済みの設定をフィルタ側に渡してから、フィルタが有効かを確認する
        controller.syncFilter()
        filter.refreshStatus()
    }
}

/// メニューバーのアイコンを時間切れで戻すため、1 秒ごとに現在時刻を進めます。
@MainActor
@Observable
final class MenuBarClock {
    private(set) var now = Date()
    @ObservationIgnored private var timer: Timer?

    init() {
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.now = Date()
            }
        }
    }
}

enum WindowID {
    static let blocklist = "blocklist"
}
