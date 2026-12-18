import Foundation
import Testing
@testable import FocusCore

@Suite("LockEnforcer")
struct LockEnforcerTests {
    let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    func rules(_ patterns: String...) throws -> [DomainRule] {
        try patterns.map { try DomainRule($0) }
    }

    func lockedSession(minutes: Double = 25, from start: Date? = nil) -> FocusSession {
        let start = start ?? t0
        return FocusSession(startedAt: start, endsAt: start + minutes * 60, isLocked: true)
    }

    // MARK: - ロックしていないとき

    @Test("ロックがなければ、届いた設定をそのまま使う")
    func noLock() throws {
        let incoming = FilterConfig(rules: try rules("youtube.com"), session: nil)
        let result = LockEnforcer.enforce(incoming, lock: nil, at: t0)
        #expect(result.config == incoming)
        #expect(result.lock == nil)
    }

    @Test("ロックしていないセッションでは、ロック状態を記録しない")
    func unlockedSession() throws {
        let session = FocusSession(startedAt: t0, endsAt: t0 + 1500, isLocked: false)
        let incoming = FilterConfig(rules: try rules("youtube.com"), session: session)
        let result = LockEnforcer.enforce(incoming, lock: nil, at: t0 + 1)
        #expect(result.config == incoming)
        #expect(result.lock == nil)
    }

    @Test("ロックしたセッションが届いたら、ロック状態として記録する")
    func startsLock() throws {
        let incoming = FilterConfig(rules: try rules("youtube.com", "youtu.be"), session: lockedSession())
        let result = LockEnforcer.enforce(incoming, lock: nil, at: t0 + 1)
        #expect(result.config == incoming)
        #expect(result.lock == LockState(session: lockedSession(), patterns: ["youtube.com", "youtu.be"]))
    }

    // MARK: - ロック中

    @Test("ロック中にセッションを消す設定が届いても、ロックしたセッションを使い続ける")
    func ignoresStop() throws {
        let lock = LockState(session: lockedSession(), patterns: ["youtube.com"])
        let incoming = FilterConfig(rules: try rules("youtube.com"), session: nil)

        let result = LockEnforcer.enforce(incoming, lock: lock, at: t0 + 60)
        #expect(result.config.session == lockedSession())
        #expect(result.lock == lock)
        #expect(result.config.makePolicy().shouldBlock(host: "www.youtube.com", at: t0 + 60))
    }

    @Test("ロック中にルールを減らす設定が届いても、ロックしたルールを残す")
    func keepsRules() throws {
        let lock = LockState(session: lockedSession(), patterns: ["youtube.com", "youtu.be"])
        let incoming = FilterConfig(rules: try rules("example.com"), session: lockedSession())

        let result = LockEnforcer.enforce(incoming, lock: lock, at: t0 + 60)
        // 届いた順に並べ、足りないロック中のルールを後ろに足す
        #expect(result.config.rules.map(\.pattern) == ["example.com", "youtube.com", "youtu.be"])
        #expect(result.lock?.patterns == ["example.com", "youtube.com", "youtu.be"])
    }

    @Test("ロック中に終了時刻を早める設定は無視し、遅らせる設定は受け入れる")
    func endTime() throws {
        let lock = LockState(session: lockedSession(minutes: 25), patterns: ["youtube.com"])

        let shorter = FilterConfig(rules: try rules("youtube.com"), session: lockedSession(minutes: 10))
        #expect(LockEnforcer.enforce(shorter, lock: lock, at: t0 + 60).config.session == lockedSession(minutes: 25))

        let unlocked = FilterConfig(
            rules: try rules("youtube.com"),
            session: FocusSession(startedAt: t0, endsAt: t0 + 3600, isLocked: false)
        )
        #expect(LockEnforcer.enforce(unlocked, lock: lock, at: t0 + 60).config.session == lockedSession(minutes: 25))

        let longer = FilterConfig(rules: try rules("youtube.com"), session: lockedSession(minutes: 60))
        let result = LockEnforcer.enforce(longer, lock: lock, at: t0 + 60)
        #expect(result.config.session == lockedSession(minutes: 60))
        #expect(result.lock?.session == lockedSession(minutes: 60))
    }

    @Test("記録したルールが読めなくても、読めるものだけで守る")
    func corruptedPatterns() throws {
        let lock = LockState(session: lockedSession(), patterns: ["youtube.com", "you tube"])
        let incoming = FilterConfig(rules: [], session: nil)
        let result = LockEnforcer.enforce(incoming, lock: lock, at: t0 + 60)
        #expect(result.config.rules.map(\.pattern) == ["youtube.com"])
    }

    // MARK: - ロックの終了

    @Test("終了時刻を過ぎたロックは無視し、届いた設定をそのまま使う")
    func expired() throws {
        let lock = LockState(session: lockedSession(), patterns: ["youtube.com"])
        let incoming = FilterConfig(rules: [], session: nil)

        let result = LockEnforcer.enforce(incoming, lock: lock, at: t0 + 25 * 60)
        #expect(result.config == incoming)
        #expect(result.lock == nil)
    }

    @Test("ロック状態は JSON で保存して復元できる")
    func codable() throws {
        let lock = LockState(session: lockedSession(), patterns: ["youtube.com"])
        let data = try lock.encoded()
        #expect(try LockState(encoded: data) == lock)
        #expect(throws: (any Error).self) { try LockState(encoded: Data("broken".utf8)) }
    }
}
