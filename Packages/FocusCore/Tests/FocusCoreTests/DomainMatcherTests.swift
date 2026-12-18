import Testing
@testable import FocusCore

@Suite("DomainMatcher")
struct DomainMatcherTests {
    /// 計画で決めた YouTube のプリセットと同じ内容です。
    static let youtubeRules = [
        "youtube.com",
        "youtu.be",
        "youtube-nocookie.com",
        "*.googlevideo.com",
        "*.ytimg.com",
        "youtubei.googleapis.com",
        "yt3.ggpht.com",
    ]

    let matcher: DomainMatcher

    init() throws {
        matcher = DomainMatcher(rules: try Self.youtubeRules.map { try DomainRule($0) })
    }

    @Test("YouTube 関連のホストをブロック対象と判定する", arguments: [
        "youtube.com",
        "www.youtube.com",
        "m.youtube.com",
        "music.youtube.com",
        "youtu.be",
        "www.youtube-nocookie.com",
        "rr3---sn-oguelnzz.googlevideo.com",
        "i.ytimg.com",
        "youtubei.googleapis.com",
        "yt3.ggpht.com",
    ])
    func blocksYouTube(host: String) {
        #expect(matcher.matches(host: host))
    }

    @Test("Google 検索など YouTube 以外のホストは通す", arguments: [
        "google.com",
        "www.google.com",
        "googleapis.com",
        "www.googleapis.com",
        "fonts.googleapis.com",
        "ggpht.com",
        "lh3.ggpht.com",
        "googlevideo.com",
        "notyoutube.com",
        "example.com",
    ])
    func allowsOthers(host: String) {
        #expect(!matcher.matches(host: host))
    }

    @Test("通信から得たホスト名の表記ゆれを吸収する", arguments: [
        "WWW.YOUTUBE.COM",
        "www.youtube.com.",
    ])
    func normalizesHost(host: String) {
        #expect(matcher.matches(host: host))
    }

    @Test("ホスト名として解釈できない値は通す", arguments: [
        "",
        "2001:db8::1",
        "not a host",
    ])
    func invalidHost(host: String) {
        #expect(!matcher.matches(host: host))
    }

    @Test("ルールが空なら何もブロックしない")
    func empty() {
        #expect(!DomainMatcher(rules: []).matches(host: "youtube.com"))
    }

    @Test("同じドメインに両方の範囲があれば、広いほうが効く")
    func overlappingScopes() throws {
        let matcher = DomainMatcher(rules: [
            try DomainRule("*.example.com"),
            try DomainRule("example.com"),
        ])
        #expect(matcher.matches(host: "example.com"))
        #expect(matcher.matches(host: "a.example.com"))
    }
}
