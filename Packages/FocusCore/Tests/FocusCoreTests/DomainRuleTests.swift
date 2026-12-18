import Testing
@testable import FocusCore

@Suite("DomainRule")
struct DomainRuleTests {
    @Test("ドメインだけを書くと、そのドメインとサブドメインの両方が対象になる")
    func plainDomain() throws {
        let rule = try DomainRule("YouTube.com")
        #expect(rule.domain == "youtube.com")
        #expect(rule.scope == .domainAndSubdomains)
        #expect(rule.pattern == "youtube.com")

        #expect(rule.matches("youtube.com"))
        #expect(rule.matches("www.youtube.com"))
        #expect(rule.matches("m.www.youtube.com"))
    }

    @Test("*. で始めると、サブドメインだけが対象になる")
    func wildcard() throws {
        let rule = try DomainRule("*.googlevideo.com")
        #expect(rule.domain == "googlevideo.com")
        #expect(rule.scope == .subdomainsOnly)
        #expect(rule.pattern == "*.googlevideo.com")

        #expect(rule.matches("rr1---sn-abc.googlevideo.com"))
        #expect(!rule.matches("googlevideo.com"))
    }

    @Test("ラベルの境界をまたいで一致させない")
    func labelBoundary() throws {
        let rule = try DomainRule("youtube.com")
        #expect(!rule.matches("notyoutube.com"))
        #expect(!rule.matches("youtube.com.evil.example"))
        #expect(!rule.matches("com"))
    }

    @Test("URL や国際化ドメイン名を書いても正規化して扱う")
    func normalizesInput() throws {
        #expect(try DomainRule("https://www.youtube.com/watch?v=1").domain == "www.youtube.com")
        #expect(try DomainRule("*.日本語.jp").pattern == "*.xn--wgv71a119e.jp")
    }

    @Test("不正なパターンはエラーにする", arguments: [
        ("*", DomainRuleError.invalidWildcard),
        ("*.", DomainRuleError.invalidWildcard),
        ("www.*.com", DomainRuleError.invalidWildcard),
        ("*youtube.com", DomainRuleError.invalidWildcard),
        ("**.youtube.com", DomainRuleError.invalidWildcard),
        ("com", DomainRuleError.tooBroad),
        ("*.com", DomainRuleError.tooBroad),
        ("", DomainRuleError.invalidDomain(.empty)),
        ("you tube.com", DomainRuleError.invalidDomain(.invalidCharacter)),
    ])
    func invalid(input: String, expected: DomainRuleError) {
        #expect(throws: expected) {
            try DomainRule(input)
        }
    }
}
