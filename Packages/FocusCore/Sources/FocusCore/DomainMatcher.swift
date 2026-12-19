/// 複数の ``DomainRule`` をまとめて、ホスト名がブロック対象かを判定します。
///
/// 通信フィルタはすべての通信でこの判定を行うため、ルールの数によらず
/// ホスト名のラベル数に比例する手間で判定できるよう、集合で引きます。
public struct DomainMatcher: Sendable {
    /// ドメイン自体とサブドメインの両方が対象のドメインです。
    private let domainsAndSubdomains: Set<String>
    /// サブドメインだけが対象のドメインです。
    private let subdomainsOnly: Set<String>

    public init(rules: some Sequence<DomainRule>) {
        var domainsAndSubdomains = Set<String>()
        var subdomainsOnly = Set<String>()
        for rule in rules {
            switch rule.scope {
            case .domainAndSubdomains: domainsAndSubdomains.insert(rule.domain)
            case .subdomainsOnly: subdomainsOnly.insert(rule.domain)
            }
        }
        self.domainsAndSubdomains = domainsAndSubdomains
        self.subdomainsOnly = subdomainsOnly
    }

    /// 通信から得たホスト名がブロック対象かを返します。
    ///
    /// ホスト名として解釈できない値（IP アドレスの IPv6 表記など）は対象外として扱います。
    /// ルールが 1 件もないかを返します。
    public var isEmpty: Bool {
        domainsAndSubdomains.isEmpty && subdomainsOnly.isEmpty
    }

    public func matches(host: String) -> Bool {
        guard let host = try? DomainName.normalize(host) else { return false }

        if domainsAndSubdomains.contains(host) {
            return true
        }
        // 親ドメインを順にたどる: a.b.example.com → b.example.com → example.com → com
        var parent = Substring(host)
        while let dot = parent.firstIndex(of: ".") {
            parent = parent[parent.index(after: dot)...]
            let candidate = String(parent)
            if domainsAndSubdomains.contains(candidate) || subdomainsOnly.contains(candidate) {
                return true
            }
        }
        return false
    }
}
