import Foundation
import Testing
@testable import FocusCore

/// テスト用の、メモリ上に保存する設定ストアです。
@MainActor
final class InMemorySettingsStore: SettingsStore {
    var stored: FocusSettings?
    private(set) var saveCount = 0

    init(_ stored: FocusSettings? = nil) {
        self.stored = stored
    }

    func load() -> FocusSettings? { stored }

    func save(_ settings: FocusSettings) {
        stored = settings
        saveCount += 1
    }
}

/// テスト用の、受け取った設定を記録する通信フィルタです。
@MainActor
final class RecordingFilterSink: FilterConfigSink {
    private(set) var applied: [FilterConfig] = []

    func apply(_ config: FilterConfig) {
        applied.append(config)
    }
}

/// テスト用の、手で進める時計です。
@MainActor
final class ManualClock {
    var now: Date
    init(_ now: Date) { self.now = now }
}

@MainActor
@Suite("FocusController")
struct FocusControllerTests {
    let t0 = Date(timeIntervalSince1970: 1_800_000_000)
    let store: InMemorySettingsStore
    let clock: ManualClock

    init() {
        store = InMemorySettingsStore()
        clock = ManualClock(t0)
    }

    func makeController() -> FocusController {
        let clock = clock
        return FocusController(store: store, now: { clock.now })
    }

    // MARK: - 起動

    @Test("保存された設定がなければ、空のブロックリストで集中していない状態から始まる")
    func freshStart() {
        let controller = makeController()
        #expect(controller.blocklist.rules.isEmpty)
        #expect(!controller.isFocusing)
    }

    @Test("保存された設定から復元する")
    func restore() {
        store.stored = FocusSettings(
            patterns: ["youtube.com"],
            session: FocusSession(startedAt: t0, endsAt: t0 + 600, isLocked: false)
        )
        let controller = makeController()
        #expect(controller.blocklist.patterns == ["youtube.com"])
        #expect(controller.isFocusing)
    }

    // MARK: - ブロックリストの編集

    @Test("ブロックリストを編集するたびに保存する")
    func editingSaves() throws {
        let controller = makeController()
        try controller.addRule("youtube.com")
        #expect(store.stored?.patterns == ["youtube.com"])

        controller.applyPreset(.youtube)
        #expect(store.stored?.patterns == BlocklistPreset.youtube.rules.map(\.pattern))

        try controller.removeRule(try DomainRule("youtu.be"))
        #expect(store.stored?.patterns.contains("youtu.be") == false)
    }

    @Test("追加に失敗したときは保存しない")
    func failedAddDoesNotSave() {
        let controller = makeController()
        #expect(throws: BlocklistError.invalid(.tooBroad)) {
            try controller.addRule("com")
        }
        #expect(store.saveCount == 0)
    }

    @Test("ロック中はルールを削除できないが、追加はできる")
    func lockedSessionProtectsRules() throws {
        let controller = makeController()
        try controller.addRule("youtube.com")
        store.stored = FocusSettings(
            patterns: ["youtube.com"],
            session: FocusSession(startedAt: t0, endsAt: t0 + 600, isLocked: true)
        )
        let locked = makeController()

        #expect(throws: FocusSessionError.locked) {
            try locked.removeRule(try DomainRule("youtube.com"))
        }
        try locked.addRule("youtu.be")
        #expect(locked.blocklist.patterns == ["youtube.com", "youtu.be"])

        // 時間切れの後は削除できる
        clock.now = t0 + 600
        try locked.removeRule(try DomainRule("youtube.com"))
        #expect(locked.blocklist.patterns == ["youtu.be"])
    }

    // MARK: - 集中セッション

    @Test("集中を始めて止めると、そのたびに保存する")
    func startAndStop() throws {
        let controller = makeController()
        try controller.startFocus(duration: 1500)
        #expect(controller.isFocusing)
        #expect(controller.remaining == 1500)
        #expect(store.stored?.session?.endsAt == t0 + 1500)

        clock.now = t0 + 60
        #expect(controller.remaining == 1440)

        try controller.stopFocus()
        #expect(!controller.isFocusing)
        #expect(store.stored?.session == nil)
    }

    @Test("ロックして始めると、終了時刻まで止められず、時間切れで解ける")
    func lockedFocus() throws {
        let controller = makeController()
        try controller.addRule("youtube.com")
        try controller.startFocus(duration: 1500, locked: true)

        #expect(controller.isLocked)
        #expect(!controller.canStopFocus)
        #expect(throws: FocusSessionError.locked) { try controller.stopFocus() }
        #expect(store.stored?.session?.isLocked == true)
        #expect(controller.filterConfig.session?.isLocked == true)

        clock.now = t0 + 1500
        #expect(!controller.isLocked)
        try controller.removeRule(try DomainRule("youtube.com"))
    }

    @Test("時間が過ぎると集中していない状態になる")
    func expires() throws {
        let controller = makeController()
        try controller.startFocus(duration: 1500)
        clock.now = t0 + 1500
        #expect(!controller.isFocusing)
        #expect(controller.remaining == nil)
    }

    @Test("設定を変えるたびに、通信フィルタへ最新の設定を渡す")
    func pushesToFilter() throws {
        let sink = RecordingFilterSink()
        let clock = clock
        let controller = FocusController(store: store, filter: sink, now: { clock.now })

        try controller.addRule("youtube.com")
        try controller.startFocus(duration: 1500)
        try controller.stopFocus()
        #expect(sink.applied.count == 3)
        #expect(sink.applied[1].session != nil)
        #expect(sink.applied[2].session == nil)

        // 失敗した操作では渡さない
        #expect(throws: BlocklistError.self) { try controller.addRule("com") }
        #expect(sink.applied.count == 3)

        // 明示的に同期できる（拡張を有効にした直後など）
        controller.syncFilter()
        #expect(sink.applied.last == controller.filterConfig)
    }

    @Test("通信フィルタに渡す設定に、ブロックリストとセッションが入る")
    func filterConfig() throws {
        let controller = makeController()
        try controller.addRule("youtube.com")
        try controller.startFocus(duration: 1500)

        let config = controller.filterConfig
        #expect(config.rules.map(\.pattern) == ["youtube.com"])
        #expect(config.session?.endsAt == t0 + 1500)
        #expect(config.makePolicy().shouldBlock(host: "www.youtube.com", at: t0 + 1))
    }
}
