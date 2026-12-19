import Foundation
import Testing
@testable import FocusCore

@Suite("見張っている通信の一覧")
struct WatchedFlowsTests {
    let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    func policy(focusing: Bool) -> FilterPolicy {
        FilterConfig(
            rules: BlocklistPreset.youtube.rules,
            session: focusing ? FocusSession(startedAt: t0, endsAt: t0 + 1500, isLocked: false) : nil
        ).makePolicy()
    }

    @Test("集中が始まったら、ブロック対象になった通信を取り出して一覧から外す")
    func flowsToCut() {
        var watched = WatchedFlows<String>()
        let a = UUID(), b = UUID()
        watched.watch(a, flow: "動画", host: "rr1---sn-x.googlevideo.com")
        watched.watch(b, flow: "ページ", host: "www.youtube.com")

        #expect(watched.removeFlowsToCut(policy: policy(focusing: false), at: t0 + 60).isEmpty)
        #expect(watched.count == 2)

        let cut = watched.removeFlowsToCut(policy: policy(focusing: true), at: t0 + 60)
        #expect(Set(cut) == ["動画", "ページ"])
        #expect(watched.count == 0)
    }

    @Test("ルールから外れたホストの通信は切らずに残す")
    func keepsUnblockedHosts() {
        var watched = WatchedFlows<String>()
        watched.watch(UUID(), flow: "その他", host: "www.google.com")
        #expect(watched.removeFlowsToCut(policy: policy(focusing: true), at: t0 + 60).isEmpty)
        #expect(watched.count == 1)
    }

    @Test("ホスト名のわからない通信は、集中が始まったら切る")
    func unknownHost() {
        var watched = WatchedFlows<String>()
        let id = UUID()
        watched.watch(id, flow: "QUIC", host: nil)
        #expect(watched.shouldCut(id, policy: policy(focusing: false), at: t0 + 60) == false)
        #expect(watched.shouldCut(id, policy: policy(focusing: true), at: t0 + 60) == true)
        #expect(watched.removeFlowsToCut(policy: policy(focusing: true), at: t0 + 60) == ["QUIC"])
    }

    @Test("見張っていない通信は判定しない")
    func notWatched() {
        let watched = WatchedFlows<String>()
        #expect(watched.shouldCut(UUID(), policy: policy(focusing: true), at: t0 + 60) == nil)
    }

    @Test("終わった通信は一覧から外す")
    func remove() {
        var watched = WatchedFlows<String>()
        let id = UUID()
        watched.watch(id, flow: "動画", host: "www.youtube.com")
        #expect(watched.shouldCut(id, policy: policy(focusing: true), at: t0 + 60) == true)
        watched.remove(id)
        #expect(watched.shouldCut(id, policy: policy(focusing: true), at: t0 + 60) == nil)
        #expect(watched.removeFlowsToCut(policy: policy(focusing: true), at: t0 + 60).isEmpty)
    }
}
