import Foundation

/// 拡張が記録しておく、ロック中のセッションとルールです。
///
/// 拡張は再起動しても読めるようにこれを保存し、ロックが終わるまでは
/// アプリから届いた設定より優先して守ります。
public struct LockState: Codable, Equatable, Sendable {
    public var session: FocusSession
    /// ロック中に守るルールのパターン文字列です（正規化済み）。
    public var patterns: [String]

    public init(session: FocusSession, patterns: [String]) {
        self.session = session
        self.patterns = patterns
    }

    public func encoded() throws -> Data {
        try Self.encoder.encode(self)
    }

    public init(encoded data: Data) throws {
        self = try Self.decoder.decode(Self.self, from: data)
    }

    private static var encoder: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        return encoder
    }

    private static var decoder: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        return decoder
    }
}

/// ロック中に、ブロックをゆるめる設定変更を拡張側で無視します。
///
/// アプリはロック中の停止やルールの削除を禁止していますが、アプリの保存データを書き換えれば
/// ゆるめた設定を拡張に送れてしまいます。拡張はロック状態を自分で記録し、終了時刻までは
/// 次のように扱います。
///
/// - セッション: 届いたものがロック付きで、終了時刻が同じか遅い場合だけ受け入れる（延長は可、短縮・停止は不可）
/// - ルール: 届いたルールに、ロック中のルールで足りないものを足す（追加は可、削除は不可）
public enum LockEnforcer {
    public struct Result: Equatable, Sendable {
        /// 実際に使う設定です。
        public var config: FilterConfig
        /// 次に記録しておくロック状態です。ロックしていなければ nil です。
        public var lock: LockState?
    }

    public static func enforce(_ incoming: FilterConfig, lock: LockState?, at now: Date) -> Result {
        guard let lock, isEnforceable(lock.session, at: now) else {
            return Result(config: incoming, lock: makeLock(from: incoming, at: now))
        }

        let session: FocusSession
        if let candidate = incoming.session,
           isEnforceable(candidate, at: now),
           let candidateEnd = candidate.endsAt,
           let lockEnd = lock.session.endsAt,
           candidateEnd >= lockEnd {
            session = candidate
        } else {
            session = lock.session
        }

        var rules = incoming.rules
        for pattern in lock.patterns {
            guard let rule = try? DomainRule(pattern), !rules.contains(rule) else { continue }
            rules.append(rule)
        }

        let config = FilterConfig(rules: rules, session: session)
        return Result(config: config, lock: LockState(session: session, patterns: rules.map(\.pattern)))
    }

    /// ロック付きで、まだ終了時刻を過ぎていないセッションかを返します。
    private static func isEnforceable(_ session: FocusSession, at now: Date) -> Bool {
        session.isLocked && session.isActive(at: now)
    }

    private static func makeLock(from config: FilterConfig, at now: Date) -> LockState? {
        guard let session = config.session, isEnforceable(session, at: now) else { return nil }
        return LockState(session: session, patterns: config.rules.map(\.pattern))
    }
}
