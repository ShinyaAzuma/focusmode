import Foundation

/// 1 回分の集中セッションです。アプリと通信フィルタの両方で同じ値を参照します。
public struct FocusSession: Codable, Equatable, Sendable {
    public let startedAt: Date
    /// 終了時刻です。nil なら、止めるまで続きます。
    public let endsAt: Date?
    /// true なら、終了時刻までアプリから止められません。
    public let isLocked: Bool

    public init(startedAt: Date, endsAt: Date?, isLocked: Bool) {
        self.startedAt = startedAt
        self.endsAt = endsAt
        self.isLocked = isLocked
    }

    /// 指定した時刻に集中中かを返します。開始時刻ちょうどは集中中、終了時刻ちょうどは終了済みです。
    public func isActive(at now: Date) -> Bool {
        guard now >= startedAt else { return false }
        guard let endsAt else { return true }
        return now < endsAt
    }
}

/// 集中セッションを始められない、または止められない理由です。
public enum FocusSessionError: Error, Equatable, Sendable {
    /// すでに集中中です。
    case alreadyActive
    /// 集中していません。
    case notActive
    /// 時間が 0 秒以下です。
    case invalidDuration
    /// ロックするには時間を決める必要があります。
    case lockRequiresDuration
    /// ロックできる時間（``FocusSessionState/maxLockedDuration``）を超えています。
    case lockTooLong
    /// ロック中のため、終了時刻まで止められません。
    case locked
}

/// 集中セッションの開始・停止を管理します。
///
/// 現在時刻は引数で受け取り、内部で時計を読みません。テストでは任意の時刻を渡して状態遷移を検証できます。
public struct FocusSessionState: Equatable, Sendable {
    /// ロックできる時間の上限です。入力ミスで長時間ロックしてしまうのを防ぎます。
    public static let maxLockedDuration: TimeInterval = 24 * 60 * 60

    /// 最後に始めたセッションです。時間切れの後も、次に始めるか止めるまで残ります。
    public private(set) var session: FocusSession?

    public init(session: FocusSession? = nil) {
        self.session = session
    }

    public func isActive(at now: Date) -> Bool {
        session?.isActive(at: now) ?? false
    }

    /// 終了までの残り時間です。集中していない、または終了時刻がない場合は nil です。
    public func remaining(at now: Date) -> TimeInterval? {
        guard let session, session.isActive(at: now), let endsAt = session.endsAt else { return nil }
        return endsAt.timeIntervalSince(now)
    }

    /// アプリから止められるかを返します。
    public func canStop(at now: Date) -> Bool {
        guard let session, session.isActive(at: now) else { return false }
        return !session.isLocked
    }

    /// 集中セッションを始めます。
    /// - Parameters:
    ///   - duration: 集中する時間です。nil なら止めるまで続きます。
    ///   - locked: true なら、終了時刻までアプリから止められなくします。
    public mutating func start(duration: TimeInterval?, locked: Bool, now: Date) throws(FocusSessionError) {
        guard !isActive(at: now) else { throw .alreadyActive }
        if let duration {
            guard duration > 0 else { throw .invalidDuration }
        }
        if locked {
            guard let duration else { throw .lockRequiresDuration }
            guard duration <= Self.maxLockedDuration else { throw .lockTooLong }
        }

        session = FocusSession(
            startedAt: now,
            endsAt: duration.map { now + $0 },
            isLocked: locked
        )
    }

    /// 集中セッションを止めます。ロック中は終了時刻まで止められません。
    public mutating func stop(now: Date) throws(FocusSessionError) {
        guard let session, session.isActive(at: now) else { throw .notActive }
        guard !session.isLocked else { throw .locked }
        self.session = nil
    }
}
