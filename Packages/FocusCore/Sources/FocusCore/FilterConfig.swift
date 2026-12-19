import Foundation

/// 通信フィルタの設定を読み込めなかった理由です。
public enum FilterConfigError: Error, Equatable, Sendable {
    /// 設定が保存されていません。
    case missing
    /// 設定が壊れている、または不正なルールを含んでいます。
    case corrupted
    /// このバージョンでは読めない、新しい形式の設定です。
    case unsupportedVersion(Int)
}

/// アプリから通信フィルタ（System Extension）へ渡す設定です。
///
/// アプリは `NEFilterProviderConfiguration.vendorConfiguration` にこの設定を保存し、
/// 通信フィルタは設定が変わるたびにそこから読み込みます。
public struct FilterConfig: Equatable, Sendable {
    /// 保存形式のバージョンです。互換性のない変更をしたら上げてください。
    public static let currentVersion = 1
    /// vendorConfiguration の中で設定を保存するキーです。
    public static let vendorConfigurationKey = "io.github.shinyaazuma.focusmode.config"

    public var rules: [DomainRule]
    /// 集中セッションです。nil なら何もブロックしません。
    public var session: FocusSession?

    public init(rules: [DomainRule], session: FocusSession?) {
        self.rules = rules
        self.session = session
    }

    /// 通信ごとの判定に使う ``FilterPolicy`` を作ります。設定が変わったときに 1 度だけ作ってください。
    public func makePolicy() -> FilterPolicy {
        FilterPolicy(matcher: DomainMatcher(rules: rules), session: session)
    }

    // MARK: - vendorConfiguration との変換

    public func vendorConfiguration() throws -> [String: Any] {
        let stored = Stored(version: Self.currentVersion, rules: rules.map(\.pattern), session: session)
        return [Self.vendorConfigurationKey: try Self.encoder.encode(stored)]
    }

    public init(vendorConfiguration: [String: Any]?) throws(FilterConfigError) {
        guard let data = vendorConfiguration?[Self.vendorConfigurationKey] as? Data else {
            throw .missing
        }

        // 新しい形式は中身を解釈できない可能性があるため、先にバージョンだけを確かめる
        guard let header = try? Self.decoder.decode(VersionHeader.self, from: data) else {
            throw .corrupted
        }
        guard header.version == Self.currentVersion else {
            throw .unsupportedVersion(header.version)
        }

        guard let stored = try? Self.decoder.decode(Stored.self, from: data) else {
            throw .corrupted
        }
        var rules: [DomainRule] = []
        for pattern in stored.rules {
            guard let rule = try? DomainRule(pattern) else { throw .corrupted }
            rules.append(rule)
        }
        self.init(rules: rules, session: stored.session)
    }

    /// 保存形式です。ルールは正規化済みのパターン文字列で保存します。
    private struct Stored: Codable {
        var version: Int
        var rules: [String]
        var session: FocusSession?
    }

    private struct VersionHeader: Decodable {
        var version: Int
    }

    private static var encoder: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        encoder.outputFormatting = .sortedKeys
        return encoder
    }

    private static var decoder: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        return decoder
    }
}

/// 通信フィルタが通信ごとに使う判定です。
public struct FilterPolicy: Sendable {
    private let matcher: DomainMatcher
    private let session: FocusSession?

    init(matcher: DomainMatcher, session: FocusSession?) {
        self.matcher = matcher
        self.session = session
    }

    /// 集中中かを返します。集中していなければ、どの通信もブロックしません。
    public func isActive(at now: Date) -> Bool {
        session?.isActive(at: now) ?? false
    }

    /// 集中中で、かつホスト名がルールに一致すればブロックします。
    public func shouldBlock(host: String, at now: Date) -> Bool {
        isActive(at: now) && matcher.matches(host: host)
    }

    /// 集中しているかに関係なく、ホスト名がルールに一致するかを返します。
    func matchesRules(host: String) -> Bool {
        matcher.matches(host: host)
    }

    /// ルールが 1 件でもあるかを返します。
    var hasRules: Bool {
        !matcher.isEmpty
    }
}
