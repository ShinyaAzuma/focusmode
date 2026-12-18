import Foundation
import Observation

/// 設定の変更を受け取る通信フィルタ側の窓口です。アプリでは NEFilterManager に保存する実装を渡します。
@MainActor
public protocol FilterConfigSink: AnyObject {
    func apply(_ config: FilterConfig)
}

/// メニューバーアプリの状態と操作をまとめたものです。
///
/// 画面（SwiftUI）はこのクラスを表示・操作するだけにして、判断はすべてここで行います。
/// 変更のたびに ``SettingsStore`` へ保存します。
@MainActor
@Observable
public final class FocusController {
    public private(set) var blocklist: Blocklist
    public private(set) var sessionState: FocusSessionState

    @ObservationIgnored private let store: SettingsStore
    @ObservationIgnored private let filter: FilterConfigSink?
    @ObservationIgnored private let now: () -> Date

    /// - Parameters:
    ///   - filter: 設定が変わるたびに最新の設定を渡す先です。
    ///   - now: 現在時刻を返す関数です。テストでは任意の時刻を返すものに差し替えます。
    public init(store: SettingsStore, filter: FilterConfigSink? = nil, now: @escaping () -> Date = Date.init) {
        self.store = store
        self.filter = filter
        self.now = now
        let settings = store.load()
        blocklist = Blocklist(patterns: settings?.patterns ?? [])
        sessionState = FocusSessionState(session: settings?.session)
    }

    // MARK: - 状態

    public var isFocusing: Bool {
        sessionState.isActive(at: now())
    }

    /// 終了までの残り時間です。集中していない、または終了時刻がない場合は nil です。
    public var remaining: TimeInterval? {
        sessionState.remaining(at: now())
    }

    public var canStopFocus: Bool {
        sessionState.canStop(at: now())
    }

    /// ロック中で、ルールの削除などの「ゆるめる」操作ができない状態かを返します。
    public var isLocked: Bool {
        isFocusing && sessionState.session?.isLocked == true
    }

    /// 通信フィルタに渡す設定です。
    public var filterConfig: FilterConfig {
        FilterConfig(rules: blocklist.rules, session: sessionState.session)
    }

    // MARK: - ブロックリストの編集

    @discardableResult
    public func addRule(_ pattern: String) throws(BlocklistError) -> DomainRule {
        let rule = try blocklist.add(pattern)
        save()
        return rule
    }

    /// ルールを削除します。ロック中はブロックをゆるめられないため削除できません。
    public func removeRule(_ rule: DomainRule) throws(FocusSessionError) {
        guard !isLocked else { throw .locked }
        blocklist.remove(rule)
        save()
    }

    @discardableResult
    public func applyPreset(_ preset: BlocklistPreset) -> Int {
        let added = blocklist.apply(preset)
        save()
        return added
    }

    // MARK: - 集中セッション

    public func startFocus(duration: TimeInterval?, locked: Bool = false) throws(FocusSessionError) {
        try sessionState.start(duration: duration, locked: locked, now: now())
        save()
    }

    public func stopFocus() throws(FocusSessionError) {
        try sessionState.stop(now: now())
        save()
    }

    // MARK: - 保存

    /// 現在の設定を通信フィルタに渡します。拡張を有効にした直後などに呼びます。
    public func syncFilter() {
        filter?.apply(filterConfig)
    }

    private func save() {
        store.save(FocusSettings(patterns: blocklist.patterns, session: sessionState.session))
        syncFilter()
    }
}
