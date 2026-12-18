import Foundation
import Testing
@testable import FocusCore

@MainActor
@Suite("UserDefaultsSettingsStore")
struct UserDefaultsSettingsStoreTests {
    let suiteName = "focusmode-tests-\(UUID().uuidString)"
    let defaults: UserDefaults

    init() throws {
        defaults = try #require(UserDefaults(suiteName: suiteName))
    }

    @Test("保存した設定を読み込める")
    func roundTrip() {
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let store = UserDefaultsSettingsStore(defaults: defaults)
        let settings = FocusSettings(
            patterns: ["youtube.com", "*.ytimg.com"],
            session: FocusSession(
                startedAt: Date(timeIntervalSince1970: 1_800_000_000),
                endsAt: Date(timeIntervalSince1970: 1_800_001_500),
                isLocked: true
            )
        )
        store.save(settings)
        #expect(UserDefaultsSettingsStore(defaults: defaults).load() == settings)
    }

    @Test("何も保存されていなければ nil を返す")
    func empty() {
        defer { defaults.removePersistentDomain(forName: suiteName) }
        #expect(UserDefaultsSettingsStore(defaults: defaults).load() == nil)
    }

    @Test("壊れたデータは nil として扱う")
    func corrupted() {
        defer { defaults.removePersistentDomain(forName: suiteName) }
        defaults.set(Data("broken".utf8), forKey: UserDefaultsSettingsStore.key)
        #expect(UserDefaultsSettingsStore(defaults: defaults).load() == nil)
    }
}
