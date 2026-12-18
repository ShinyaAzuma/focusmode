import Testing
@testable import FocusCore

@Suite("Blocklist")
struct BlocklistTests {
    @Test("ルールを追加した順に並べる")
    func add() throws {
        var list = Blocklist()
        try list.add("youtube.com")
        try list.add("*.googlevideo.com")
        #expect(list.rules.map(\.pattern) == ["youtube.com", "*.googlevideo.com"])
    }

    @Test("追加するときに正規化する")
    func addNormalizes() throws {
        var list = Blocklist()
        let rule = try list.add("https://WWW.YouTube.com/watch?v=1")
        #expect(rule.pattern == "www.youtube.com")
    }

    @Test("同じルールは二重に追加できない")
    func duplicate() throws {
        var list = Blocklist()
        try list.add("youtube.com")
        #expect(throws: BlocklistError.duplicate) {
            try list.add("YOUTUBE.COM.")
        }
        // 範囲が違えば別のルール
        try list.add("*.youtube.com")
        #expect(list.rules.count == 2)
    }

    @Test("不正なルールは理由付きでエラーにする")
    func invalid() {
        var list = Blocklist()
        #expect(throws: BlocklistError.invalid(.tooBroad)) {
            try list.add("com")
        }
        #expect(list.rules.isEmpty)
    }

    @Test("ルールを削除できる")
    func remove() throws {
        var list = Blocklist()
        let rule = try list.add("youtube.com")
        try list.add("youtu.be")
        list.remove(rule)
        #expect(list.rules.map(\.pattern) == ["youtu.be"])
    }

    @Test("プリセットは足りないルールだけを追加し、追加した数を返す")
    func applyPreset() throws {
        var list = Blocklist()
        try list.add("youtube.com")
        let added = list.apply(.youtube)

        #expect(added == BlocklistPreset.youtube.rules.count - 1)
        #expect(list.contains(.youtube))
        #expect(list.apply(.youtube) == 0)
    }

    @Test("パターン文字列の並びから復元し、不正なものは読み飛ばす")
    func restore() {
        let list = Blocklist(patterns: ["youtube.com", "you tube.com", "youtube.com", "*.ytimg.com"])
        #expect(list.patterns == ["youtube.com", "*.ytimg.com"])
    }
}

@Suite("BlocklistPreset")
struct BlocklistPresetTests {
    @Test("YouTube のプリセットは計画で決めたドメインと一致する")
    func youtube() {
        #expect(BlocklistPreset.youtube.rules.map(\.pattern) == DomainMatcherTests.youtubeRules)
    }

    @Test("用意しているプリセットの ID は重複しない")
    func uniqueIDs() {
        let ids = BlocklistPreset.all.map(\.id)
        #expect(Set(ids).count == ids.count)
        #expect(BlocklistPreset.all.contains(.youtube))
    }
}
