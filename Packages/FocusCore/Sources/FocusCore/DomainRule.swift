import Foundation

/// ブロックルールとして解釈できなかった理由です。
public enum DomainRuleError: Error, Equatable, Sendable {
    /// `*` の使い方が不正です。ワイルドカードは先頭の `*.` だけ使えます。
    case invalidWildcard
    /// `com` のようにトップレベルドメインだけを指定しています。
    case tooBroad
    /// ドメイン名として解釈できません。
    case invalidDomain(DomainNameError)
}

/// ブロック対象のドメインを表すルールです。
///
/// - `youtube.com`: `youtube.com` とそのサブドメイン（`www.youtube.com` など）が対象です。
/// - `*.googlevideo.com`: サブドメインだけが対象で、`googlevideo.com` 自体は対象外です。
public struct DomainRule: Hashable, Sendable {
    public enum Scope: Hashable, Sendable {
        /// ドメイン自体とサブドメインの両方が対象です。
        case domainAndSubdomains
        /// サブドメインだけが対象です。
        case subdomainsOnly
    }

    /// 正規化済みのドメイン名です（小文字の ASCII 表記）。
    public let domain: String
    public let scope: Scope

    /// ユーザーが入力したパターンからルールを作ります。URL や国際化ドメイン名も受け付けます。
    public init(_ pattern: String) throws(DomainRuleError) {
        var body = pattern.trimmingCharacters(in: .whitespacesAndNewlines)
        var scope = Scope.domainAndSubdomains

        if body.hasPrefix("*.") {
            scope = .subdomainsOnly
            body.removeFirst(2)
            guard !body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw .invalidWildcard
            }
        }
        guard !body.contains("*") else { throw .invalidWildcard }

        let domain: String
        do {
            domain = try DomainName.normalize(body)
        } catch {
            throw .invalidDomain(error)
        }
        // トップレベルドメインだけのルールは影響が大きすぎるため拒否する
        guard domain.contains(".") else { throw .tooBroad }

        self.domain = domain
        self.scope = scope
    }

    /// 画面表示や保存に使う正規化済みのパターンです。
    public var pattern: String {
        switch scope {
        case .domainAndSubdomains: domain
        case .subdomainsOnly: "*." + domain
        }
    }

    /// 正規化済みのホスト名がこのルールに一致するかを返します。
    ///
    /// 通信から得たホスト名を照合するときは、正規化まで行う ``DomainMatcher`` を使ってください。
    public func matches(_ normalizedHost: String) -> Bool {
        let isSubdomain = normalizedHost.hasSuffix("." + domain)
        switch scope {
        case .domainAndSubdomains:
            return normalizedHost == domain || isSubdomain
        case .subdomainsOnly:
            return isSubdomain
        }
    }
}
