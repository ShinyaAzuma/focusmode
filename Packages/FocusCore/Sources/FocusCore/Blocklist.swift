/// ブロックリストにルールを追加できなかった理由です。
public enum BlocklistError: Error, Equatable, Sendable {
    /// ルールとして解釈できません。
    case invalid(DomainRuleError)
    /// 同じルールがすでにあります。
    case duplicate
}

/// ユーザーが編集するブロックリストです。追加した順を保ちます。
public struct Blocklist: Equatable, Sendable {
    public private(set) var rules: [DomainRule] = []

    public init() {}

    /// 保存しておいたパターン文字列から復元します。不正なものや重複は読み飛ばします。
    public init(patterns: [String]) {
        for pattern in patterns {
            _ = try? add(pattern)
        }
    }

    /// 保存用のパターン文字列です。
    public var patterns: [String] {
        rules.map(\.pattern)
    }

    /// ユーザーが入力したパターンを正規化して追加し、追加したルールを返します。
    @discardableResult
    public mutating func add(_ pattern: String) throws(BlocklistError) -> DomainRule {
        let rule: DomainRule
        do {
            rule = try DomainRule(pattern)
        } catch {
            throw .invalid(error)
        }
        guard !rules.contains(rule) else { throw .duplicate }
        rules.append(rule)
        return rule
    }

    public mutating func remove(_ rule: DomainRule) {
        rules.removeAll { $0 == rule }
    }

    /// プリセットのうち、まだないルールだけを追加し、追加した数を返します。
    @discardableResult
    public mutating func apply(_ preset: BlocklistPreset) -> Int {
        let missing = preset.rules.filter { !rules.contains($0) }
        rules += missing
        return missing.count
    }

    /// プリセットのルールがすべて含まれているかを返します。
    public func contains(_ preset: BlocklistPreset) -> Bool {
        preset.rules.allSatisfy(rules.contains)
    }
}

/// よく使うサイトをまとめて追加するためのプリセットです。
public struct BlocklistPreset: Identifiable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let rules: [DomainRule]

    init(id: String, name: String, patterns: [String]) {
        self.id = id
        self.name = name
        // プリセットのパターンはテストで検証しているため、ここでは失敗しない
        rules = patterns.map { try! DomainRule($0) }
    }

    /// YouTube の閲覧に使われるドメインです。動画の配信（googlevideo.com）やサムネイル（ytimg.com）も含みます。
    /// Google 検索などを巻き込まないよう、googleapis.com や ggpht.com はサブドメインを個別に指定しています。
    public static let youtube = BlocklistPreset(
        id: "youtube",
        name: "YouTube",
        patterns: [
            "youtube.com",
            "youtu.be",
            "youtube-nocookie.com",
            "*.googlevideo.com",
            "*.ytimg.com",
            "youtubei.googleapis.com",
            "yt3.ggpht.com",
        ]
    )

    public static let all: [BlocklistPreset] = [.youtube]
}
