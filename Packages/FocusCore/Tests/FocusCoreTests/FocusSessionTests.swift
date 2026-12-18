import Foundation
import Testing
@testable import FocusCore

@Suite("FocusSessionState")
struct FocusSessionTests {
    let t0 = Date(timeIntervalSince1970: 1_800_000_000)
    let minutes25: TimeInterval = 25 * 60

    // MARK: - 開始

    @Test("最初は集中していない")
    func initiallyIdle() {
        let state = FocusSessionState()
        #expect(state.session == nil)
        #expect(!state.isActive(at: t0))
        #expect(state.remaining(at: t0) == nil)
    }

    @Test("時間を決めて始めると、終了時刻まで集中中になる")
    func timedSession() throws {
        var state = FocusSessionState()
        try state.start(duration: minutes25, locked: false, now: t0)

        #expect(state.session == FocusSession(startedAt: t0, endsAt: t0 + minutes25, isLocked: false))
        #expect(state.isActive(at: t0))
        #expect(state.isActive(at: t0 + minutes25 - 1))
        #expect(!state.isActive(at: t0 + minutes25))
        #expect(state.remaining(at: t0 + 60) == minutes25 - 60)
        #expect(state.remaining(at: t0 + minutes25 + 10) == nil)
    }

    @Test("時間を決めずに始めると、止めるまで集中中が続く")
    func openEndedSession() throws {
        var state = FocusSessionState()
        try state.start(duration: nil, locked: false, now: t0)

        #expect(state.isActive(at: t0 + 60 * 60 * 24 * 365))
        #expect(state.remaining(at: t0) == nil)
    }

    @Test("集中中にもう一度始めることはできない")
    func cannotStartTwice() throws {
        var state = FocusSessionState()
        try state.start(duration: minutes25, locked: false, now: t0)
        #expect(throws: FocusSessionError.alreadyActive) {
            try state.start(duration: minutes25, locked: false, now: t0 + 60)
        }
    }

    @Test("時間切れの後は、新しく始められる")
    func restartAfterExpiry() throws {
        var state = FocusSessionState()
        try state.start(duration: minutes25, locked: true, now: t0)
        let later = t0 + minutes25 + 1
        try state.start(duration: 60, locked: false, now: later)
        #expect(state.session?.startedAt == later)
    }

    @Test("0 秒以下の時間では始められない", arguments: [0.0, -1.0])
    func invalidDuration(duration: TimeInterval) {
        var state = FocusSessionState()
        #expect(throws: FocusSessionError.invalidDuration) {
            try state.start(duration: duration, locked: false, now: t0)
        }
    }

    // MARK: - ロック

    @Test("ロックするには終了時刻が必要")
    func lockRequiresDuration() {
        var state = FocusSessionState()
        #expect(throws: FocusSessionError.lockRequiresDuration) {
            try state.start(duration: nil, locked: true, now: t0)
        }
    }

    @Test("ロックできる時間は 24 時間まで")
    func lockDurationLimit() throws {
        var state = FocusSessionState()
        #expect(throws: FocusSessionError.lockTooLong) {
            try state.start(duration: FocusSessionState.maxLockedDuration + 1, locked: true, now: t0)
        }
        try state.start(duration: FocusSessionState.maxLockedDuration, locked: true, now: t0)
        #expect(state.isActive(at: t0))
    }

    @Test("ロックしていなければ 24 時間を超えても始められる")
    func unlockedHasNoLimit() throws {
        var state = FocusSessionState()
        try state.start(duration: FocusSessionState.maxLockedDuration * 2, locked: false, now: t0)
        #expect(state.isActive(at: t0))
    }

    // MARK: - 停止

    @Test("ロックしていなければ、いつでも止められる")
    func stopUnlocked() throws {
        var state = FocusSessionState()
        try state.start(duration: minutes25, locked: false, now: t0)
        #expect(state.canStop(at: t0 + 60))
        try state.stop(now: t0 + 60)
        #expect(state.session == nil)
        #expect(!state.isActive(at: t0 + 60))
    }

    @Test("ロック中は終了時刻まで止められない")
    func stopLocked() throws {
        var state = FocusSessionState()
        try state.start(duration: minutes25, locked: true, now: t0)

        #expect(!state.canStop(at: t0 + minutes25 - 1))
        #expect(throws: FocusSessionError.locked) {
            try state.stop(now: t0 + minutes25 - 1)
        }
        #expect(state.isActive(at: t0 + minutes25 - 1))
    }

    @Test("集中していないときに止めようとするとエラーになる")
    func stopWhenIdle() throws {
        var state = FocusSessionState()
        #expect(throws: FocusSessionError.notActive) {
            try state.stop(now: t0)
        }

        // 時間切れのセッションも、集中していない扱い
        try state.start(duration: minutes25, locked: true, now: t0)
        #expect(throws: FocusSessionError.notActive) {
            try state.stop(now: t0 + minutes25)
        }
    }

    @Test("保存しておいたセッションから状態を復元できる")
    func restore() {
        let session = FocusSession(startedAt: t0, endsAt: t0 + minutes25, isLocked: true)
        let state = FocusSessionState(session: session)
        #expect(state.isActive(at: t0 + 1))
        #expect(!state.canStop(at: t0 + 1))
    }
}
